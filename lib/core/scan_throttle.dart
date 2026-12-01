/// Android blocks an app that starts Bluetooth scans more than 5 times in
/// 30 seconds: the scan "starts" but reports nothing, with no error. This
/// keeps a record of recent starts and says how long to wait before the next
/// one so the limit is never reached (it allows 4, leaving a margin).
class ScanThrottle {
  final int maxStarts;
  final int windowMs;
  final List<int> _starts = [];

  ScanThrottle({this.maxStarts = 4, this.windowMs = 30000});

  /// Milliseconds to wait before starting a scan at [nowMs] (0 = go now).
  int delayBeforeStart(int nowMs) {
    _starts.removeWhere((t) => nowMs - t >= windowMs);
    if (_starts.length < maxStarts) return 0;
    return _starts.first + windowMs - nowMs + 250;
  }

  void recordStart(int nowMs) => _starts.add(nowMs);
}
