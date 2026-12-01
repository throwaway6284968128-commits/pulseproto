import 'rssi_tracker.dart';
import 'stats.dart';

class PulseSettings {
  /// Readings at or above this (dBm, median over the window) count as "in range".
  final int thresholdDbm;

  /// How long a Pulse listens.
  final int windowMs;

  /// Time from tapping Pulse until it can be tapped again (game rule: 5 s).
  final int cooldownMs;

  /// A player needs at least this many readings in the window to be tagged,
  /// so one lucky reading cannot tag someone.
  final int minSamples;

  /// Skip players already tagged in this session.
  final bool skipTagged;

  const PulseSettings({
    this.thresholdDbm = -75,
    this.windowMs = 2000,
    this.cooldownMs = 5000,
    this.minSamples = 2,
    this.skipTagged = true,
  });

  PulseSettings copyWith({int? thresholdDbm, int? windowMs, int? cooldownMs, int? minSamples, bool? skipTagged}) =>
      PulseSettings(
        thresholdDbm: thresholdDbm ?? this.thresholdDbm,
        windowMs: windowMs ?? this.windowMs,
        cooldownMs: cooldownMs ?? this.cooldownMs,
        minSamples: minSamples ?? this.minSamples,
        skipTagged: skipTagged ?? this.skipTagged,
      );
}

class PulseCandidate {
  final int player;
  final double medianRssi;
  final int samples;
  final bool aboveThreshold;
  final bool enoughSamples;
  final bool alreadyTagged;

  const PulseCandidate({
    required this.player,
    required this.medianRssi,
    required this.samples,
    required this.aboveThreshold,
    required this.enoughSamples,
    required this.alreadyTagged,
  });

  bool get eligible => aboveThreshold && enoughSamples && !alreadyTagged;
}

class PulseResult {
  final int startMs;
  final int endMs;
  final int thresholdDbm;

  /// The tagged player, or null for a miss.
  final int? tagged;

  /// Everyone heard during the window, strongest first.
  final List<PulseCandidate> candidates;

  const PulseResult({
    required this.startMs,
    required this.endMs,
    required this.thresholdDbm,
    required this.tagged,
    required this.candidates,
  });

  bool get isMiss => tagged == null;

  PulseCandidate? get winner => tagged == null ? null : candidates.firstWhere((c) => c.player == tagged);

  /// The strongest other eligible player (used to flag close calls).
  PulseCandidate? get runnerUp {
    for (final c in candidates) {
      if (c.player != tagged && c.eligible) return c;
    }
    return null;
  }

  /// True when two eligible players were within [db] of each other, i.e. the
  /// choice between them is shaky.
  bool closeCall([double db = 3]) {
    final w = winner;
    final r = runnerUp;
    return w != null && r != null && (w.medianRssi - r.medianRssi) < db;
  }

  /// The strongest player heard at all (useful when explaining a miss).
  PulseCandidate? get strongestHeard => candidates.isEmpty ? null : candidates.first;
}

/// Picks the strongest eligible player from readings between [startMs] and
/// [endMs]. Pure function: the caller owns timing.
PulseResult evaluatePulse({
  required RssiTracker tracker,
  required int startMs,
  required int endMs,
  required PulseSettings settings,
  Set<int> tagged = const {},
}) {
  final cands = <PulseCandidate>[];
  for (final t in tracker.tracks.values) {
    final rs = t.between(startMs, endMs).map((s) => s.rssi).toList();
    if (rs.isEmpty) continue;
    final m = median(rs)!;
    cands.add(
      PulseCandidate(
        player: t.player,
        medianRssi: m,
        samples: rs.length,
        aboveThreshold: m >= settings.thresholdDbm,
        enoughSamples: rs.length >= settings.minSamples,
        alreadyTagged: settings.skipTagged && tagged.contains(t.player),
      ),
    );
  }
  cands.sort((a, b) {
    final c = b.medianRssi.compareTo(a.medianRssi);
    if (c != 0) return c;
    final s = b.samples.compareTo(a.samples);
    return s != 0 ? s : a.player.compareTo(b.player);
  });
  int? pick;
  for (final c in cands) {
    if (c.eligible) {
      pick = c.player;
      break;
    }
  }
  return PulseResult(
    startMs: startMs,
    endMs: endMs,
    thresholdDbm: settings.thresholdDbm,
    tagged: pick,
    candidates: cands,
  );
}
