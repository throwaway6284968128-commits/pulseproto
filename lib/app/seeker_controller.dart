import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';

import '../ble/ble_backend.dart';
import '../ble/sim_backend.dart';
import '../core/advert.dart';
import '../core/calibration.dart';
import '../core/pulse.dart';
import '../core/rssi_tracker.dart';
import '../services/app_services.dart';

enum PulsePhase { ready, listening, cooling }

/// A listenable that can be pinged from outside.
class Signal extends ChangeNotifier {
  void ping() => notifyListeners();
}

enum ScanState { off, starting, scanning, problem }

/// An active calibration recording.
class Recording {
  final CalRun run;
  final int endsAtMs;
  final List<CalReading> readings = [];
  Recording(this.run, this.endsAtMs);
}

/// Seeker side: continuous scan, smoothed signal per player, the Pulse, and
/// calibration recording. One scan feeds everything, because Android blocks
/// apps that start more than 5 scans in 30 seconds; a Pulse therefore reads
/// the last 2 s of the running scan instead of starting a new one.
class SeekerController extends ChangeNotifier {
  final AppServices services;
  final int seekerPlayer;
  final RssiTracker tracker = RssiTracker();
  late final OverflowLearner learner;
  late final AdvertDecoder decoder;

  PulseSettings settings;
  ScanState scanState = ScanState.off;
  BleProblem? problem;

  PulsePhase phase = PulsePhase.ready;
  int pulseStartMs = 0;
  int cooldownUntilMs = 0;
  PulseResult? lastResult;
  final List<PulseResult> history = [];
  final Set<int> tagged = {};

  /// Apple overflow adverts that matched nobody, by device (diagnostics).
  final Map<String, UnknownOverflow> unknownOverflow = {};

  CalibrationLog calLog = CalibrationLog();
  bool calLoaded = false;
  Recording? recording;

  /// The run saved most recently (cleared when a new recording starts), so
  /// the screen can confirm it whether it ended on time or was stopped early.
  CalRun? lastSaved;

  /// Notifies on changes other than the 4-per-second refresh (scan state,
  /// recordings, log, settings). Screens with text fields rebuild their form
  /// on this only; rebuilding a focused text field every 250 ms makes Flutter
  /// keep scrolling it back into view.
  final Signal structure = Signal();

  /// Called when a Pulse resolves, for haptics.
  void Function(PulseResult result)? onPulseResult;

  StreamSubscription<RawAdvert>? _sub;
  Timer? _ui;
  Timer? _pulseTimer;
  Timer? _cooldownTimer;
  bool _disposed = false;
  int _patternsSavedCount = 0;

  /// Readings used for the on-screen smoothed value.
  static const int smoothWindowMs = 2000;

  /// A player not heard for this long is shown as "lost".
  static const int staleMs = 4000;

  SeekerController(this.services, this.seekerPlayer) : settings = services.settings.pulse {
    learner = OverflowLearner(initial: services.settings.overflowPatterns);
    decoder = AdvertDecoder(learner, trustUnlabeledKnownDevices: services.device.isIos);
  }

  int get nowMs => clock.now().millisecondsSinceEpoch;
  BleBackend get backend => services.backend;

  Future<void> start() async {
    if (scanState == ScanState.starting || scanState == ScanState.scanning) return;
    scanState = ScanState.starting;
    problem = null;
    _notify();
    if (!calLoaded) {
      calLog = await services.calStore.load();
      calLoaded = true;
    }
    BleProblem? p;
    try {
      p = await backend.prepare(scan: true, advertise: false);
      // The tester may have left the screen while a permission dialog was up.
      if (_disposed || scanState != ScanState.starting) return;
      if (p == null) await backend.startScan();
    } catch (e) {
      p = BleProblem('Could not start scanning: $e');
    }
    if (_disposed) return;
    if (p != null) {
      scanState = ScanState.problem;
      problem = p;
      _notify();
      return;
    }
    _sub ??= backend.adverts.listen(_onAdvert);
    scanState = ScanState.scanning;
    _ui ??= Timer.periodic(const Duration(milliseconds: 250), (_) => _tick());
    _notify();
  }

  Future<void> stop() async {
    scanState = ScanState.off;
    _ui?.cancel();
    _ui = null;
    // Not awaited: nothing depends on it, and the returned future can
    // complete outside fake-time test zones.
    unawaited(_sub?.cancel());
    _sub = null;
    if (recording != null) await finishRecording();
    await backend.stopScan();
    scanState = ScanState.off;
    _notify();
  }

  void _onAdvert(RawAdvert ad) {
    final r = decoder.decode(ad);
    if (r is Sighting) {
      tracker.add(r);
      unknownOverflow.remove(r.deviceId);
      final rec = recording;
      if (rec != null && r.player == rec.run.targetPlayer && r.atMs <= rec.endsAtMs) {
        rec.readings.add(CalReading(rec.run.runId, r.atMs, r.rssi, r.deviceId, r.source.label));
        if (r.model != null && rec.run.hiderModel.isEmpty) rec.run.hiderModel = r.model!;
      }
      if (learner.patterns.length != _patternsSavedCount) {
        _patternsSavedCount = learner.patterns.length;
        services.settings.overflowPatterns = learner.patterns;
      }
    } else if (r is UnknownOverflow) {
      unknownOverflow[r.deviceId] = r;
    }
  }

  void _tick() {
    final now = nowMs;
    tracker.prune(now);
    unknownOverflow.removeWhere((_, u) => now - u.atMs > 10000);
    final rec = recording;
    if (rec != null && now >= rec.endsAtMs) {
      finishRecording();
    }
    _notify(tick: true);
  }

  void _notify({bool tick = false}) {
    if (_disposed) return;
    notifyListeners();
    if (!tick) structure.ping();
  }

  // ---------------------------------------------------------------- Pulse

  bool get canPulse => scanState == ScanState.scanning && phase == PulsePhase.ready;

  /// Seconds left before the next Pulse, 0 when ready.
  double cooldownLeft([int? now]) => ((cooldownUntilMs - (now ?? nowMs)) / 1000).clamp(0, double.infinity).toDouble();

  /// Starts a Pulse. Returns false if cooling down or not scanning.
  bool pulse() {
    final now = nowMs;
    if (!canPulse || now < cooldownUntilMs) return false;
    pulseStartMs = now;
    cooldownUntilMs = now + settings.cooldownMs;
    phase = PulsePhase.listening;
    _pulseTimer = Timer(Duration(milliseconds: settings.windowMs), _resolvePulse);
    _cooldownTimer = Timer(Duration(milliseconds: settings.cooldownMs), () {
      phase = PulsePhase.ready;
      _notify();
    });
    _notify();
    return true;
  }

  void _resolvePulse() {
    final res = evaluatePulse(
      tracker: tracker,
      startMs: pulseStartMs,
      endMs: pulseStartMs + settings.windowMs,
      settings: settings,
      tagged: tagged,
    );
    lastResult = res;
    history.insert(0, res);
    if (history.length > 50) history.removeLast();
    if (res.tagged != null) tagged.add(res.tagged!);
    if (phase == PulsePhase.listening) phase = PulsePhase.cooling;
    onPulseResult?.call(res);
    _notify();
  }

  void resetTagged() {
    tagged.clear();
    history.clear();
    lastResult = null;
    _notify();
  }

  void updateSettings(PulseSettings s) {
    settings = s;
    services.settings.pulse = s;
    _notify();
  }

  void forgetPatterns() {
    learner.patterns.clear();
    _patternsSavedCount = 0;
    services.settings.overflowPatterns = {};
    decoder.reset();
    _notify();
  }

  // ---------------------------------------------------------- Calibration

  bool get isRecording => recording != null;

  void startRecording({
    required int targetPlayer,
    required double distanceM,
    required String holding,
    required String place,
    required String hiderState,
    required String hiderModel,
    required int seconds,
    String note = '',
  }) {
    if (recording != null) return;
    final now = nowMs;
    final run = CalRun(
      runId: 'r${now.toRadixString(36)}',
      startMs: now,
      endMs: now + seconds * 1000,
      seekerPlayer: seekerPlayer,
      seekerModel: services.device.model,
      seekerOs: services.device.os,
      targetPlayer: targetPlayer,
      hiderModel: hiderModel.trim(),
      distanceM: distanceM,
      holding: holding,
      place: place,
      hiderState: hiderState,
      note: note.trim(),
    );
    recording = Recording(run, run.endMs);
    lastSaved = null;
    final b = backend;
    if (b is SimBackend) b.pinned[targetPlayer] = distanceM;
    _notify();
  }

  /// Ends the current recording early (keeping what was recorded) or on time.
  Future<CalRun?> finishRecording({bool discard = false}) async {
    final rec = recording;
    if (rec == null) return null;
    recording = null;
    final b = backend;
    if (b is SimBackend) b.pinned.remove(rec.run.targetPlayer);
    if (discard) {
      _notify();
      return null;
    }
    rec.run.endMs = nowMs < rec.endsAtMs ? nowMs : rec.endsAtMs;
    calLog.addRun(rec.run, rec.readings);
    lastSaved = rec.run;
    _notify();
    await services.calStore.save(calLog);
    return rec.run;
  }

  Future<void> deleteRun(String runId) async {
    calLog.removeRun(runId);
    if (lastSaved?.runId == runId) lastSaved = null;
    _notify();
    await services.calStore.save(calLog);
  }

  Future<void> clearLog() async {
    calLog.clear();
    lastSaved = null;
    _notify();
    await services.calStore.save(calLog);
  }

  @override
  void dispose() {
    _disposed = true;
    _ui?.cancel();
    _pulseTimer?.cancel();
    _cooldownTimer?.cancel();
    _sub?.cancel();
    backend.stopScan();
    structure.dispose();
    super.dispose();
  }
}
