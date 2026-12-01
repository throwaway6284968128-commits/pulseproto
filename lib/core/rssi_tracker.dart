import 'dart:collection';

import 'advert.dart';
import 'stats.dart';

class RssiSample {
  final int atMs;
  final int rssi;
  final IdSource source;
  const RssiSample(this.atMs, this.rssi, this.source);
}

/// Recent signal readings for one player.
class PlayerTrack {
  final int player;
  final Queue<RssiSample> samples = Queue();
  String? deviceId;
  String? model;
  IdSource lastSource = IdSource.uuid;

  PlayerTrack(this.player);

  int? get lastRssi => samples.isEmpty ? null : samples.last.rssi;
  int? get lastSeenMs => samples.isEmpty ? null : samples.last.atMs;

  Iterable<RssiSample> between(int fromMs, int toMs) => samples.where((s) => s.atMs >= fromMs && s.atMs <= toMs);

  /// Median of readings in the last [windowMs]. Medians ignore the odd
  /// reflected spike or body-blocked dip better than averages do.
  double? smoothed(int nowMs, int windowMs) => median(between(nowMs - windowMs, nowMs).map((s) => s.rssi));

  /// Readings per second over the last [windowMs].
  double rate(int nowMs, int windowMs) => between(nowMs - windowMs, nowMs).length * 1000 / windowMs;
}

/// Keeps a short history of readings for every player seen.
class RssiTracker {
  /// How much history to keep. Must cover the Pulse listening window.
  final int keepMs;
  final Map<int, PlayerTrack> tracks = {};

  RssiTracker({this.keepMs = 15000});

  void add(Sighting s) {
    final t = tracks.putIfAbsent(s.player, () => PlayerTrack(s.player));
    // Out-of-order timestamps would break windowing; clamp to keep order.
    final at = t.samples.isNotEmpty && s.atMs < t.samples.last.atMs ? t.samples.last.atMs : s.atMs;
    t.samples.add(RssiSample(at, s.rssi, s.source));
    t.deviceId = s.deviceId;
    t.lastSource = s.source;
    if (s.model != null) t.model = s.model;
    while (t.samples.isNotEmpty && at - t.samples.first.atMs > keepMs) {
      t.samples.removeFirst();
    }
  }

  /// Drops players not seen for [keepMs] and old readings.
  void prune(int nowMs) {
    tracks.removeWhere((_, t) {
      while (t.samples.isNotEmpty && nowMs - t.samples.first.atMs > keepMs) {
        t.samples.removeFirst();
      }
      return t.samples.isEmpty;
    });
  }

  void clear() => tracks.clear();

  /// Players ordered strongest first by smoothed signal.
  List<PlayerTrack> ranked(int nowMs, int windowMs) {
    final list = tracks.values.toList();
    double key(PlayerTrack t) => t.smoothed(nowMs, windowMs) ?? t.lastRssi?.toDouble() ?? -999;
    list.sort((a, b) {
      final c = key(b).compareTo(key(a));
      return c != 0 ? c : a.player.compareTo(b.player);
    });
    return list;
  }
}
