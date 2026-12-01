import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/widgets.dart';

import '../ble/ble_backend.dart';
import '../services/app_services.dart';

class HiderEvent {
  final DateTime at;
  final String text;
  HiderEvent(this.at, this.text);
}

/// Hider side: broadcast the player number and keep a timestamped log of what
/// the app was doing, so the background test can be matched up with what the
/// Seeker saw.
class HiderController extends ChangeNotifier with WidgetsBindingObserver {
  final AppServices services;
  final int player;

  AdvertisingStatus status = AdvertisingStatus.idle;
  BleProblem? problem;
  bool starting = false;
  DateTime? broadcastingSince;
  final List<HiderEvent> events = [];
  bool keepScreenOn;

  StreamSubscription<AdvertisingStatus>? _sub;
  Timer? _ui;
  bool _disposed = false;
  bool _stopped = false;

  /// True once advertising has been started after a successful prepare();
  /// only then does returning to the app restart a dropped advert.
  bool _started = false;

  HiderController(this.services, this.player) : keepScreenOn = services.settings.keepScreenOn;

  void _log(String t) {
    events.insert(0, HiderEvent(clock.now(), t));
    if (events.length > 100) events.removeLast();
  }

  Future<void> start() async {
    if (starting) return;
    starting = true;
    _stopped = false;
    problem = null;
    _notify();
    WidgetsBinding.instance.removeObserver(this);
    WidgetsBinding.instance.addObserver(this);
    _sub ??= services.backend.advertisingStatus.listen(_onStatus);
    BleProblem? p;
    try {
      p = await services.backend.prepare(scan: false, advertise: true);
    } catch (e) {
      p = BleProblem('Could not start Bluetooth: $e');
    }
    if (_disposed) return;
    if (p != null) {
      problem = p;
      starting = false;
      _notify();
      return;
    }
    if (_stopped) {
      starting = false;
      return;
    }
    await services.backend.startAdvertising(player, model: services.device.model);
    _started = true;
    if (_disposed) return;
    starting = false;
    _onStatus(services.backend.currentAdvertisingStatus);
    await services.setWakelock(keepScreenOn);
    _ui ??= Timer.periodic(const Duration(seconds: 1), (_) => _notify());
  }

  void _onStatus(AdvertisingStatus s) {
    if (s == status) return;
    status = s;
    switch (s) {
      case AdvertisingStatus.advertising:
        broadcastingSince ??= clock.now();
        _log('Broadcasting started');
      case AdvertisingStatus.error:
        broadcastingSince = null;
        _log('Broadcast error: ${services.backend.lastAdvertisingError ?? 'unknown'}');
      case AdvertisingStatus.idle:
        if (broadcastingSince != null) _log('Broadcasting stopped');
        broadcastingSince = null;
      case AdvertisingStatus.starting:
        break;
    }
    _notify();
  }

  Future<void> setKeepScreenOn(bool v) async {
    keepScreenOn = v;
    services.settings.keepScreenOn = v;
    _log(v ? 'Keep screen on: on' : 'Keep screen on: off');
    await services.setWakelock(v);
    _notify();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused:
        _log('App went to background (or screen locked)');
      case AppLifecycleState.resumed:
        _log('App back on screen');
        // Some phones stop advertising while in the background; restart if so.
        if (_started &&
            !_stopped &&
            !starting &&
            status != AdvertisingStatus.advertising &&
            status != AdvertisingStatus.starting) {
          services.backend.startAdvertising(player, model: services.device.model);
        }
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        break;
    }
    _notify();
  }

  Future<void> stop() async {
    _stopped = true;
    _ui?.cancel();
    _ui = null;
    await services.backend.stopAdvertising();
    await services.setWakelock(false);
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _stopped = true;
    WidgetsBinding.instance.removeObserver(this);
    _ui?.cancel();
    _sub?.cancel();
    services.backend.stopAdvertising();
    services.setWakelock(false);
    super.dispose();
  }
}
