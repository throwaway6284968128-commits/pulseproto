import 'stats.dart';

const List<double> calDistances = [1, 3, 5, 8, 10];
const List<String> calHoldings = ['hand', 'pocket'];
const List<String> calPlaces = ['indoor', 'outdoor'];

/// What the Hider's phone was doing. "on screen" is the normal case; the
/// other two exist for the iPhone background test.
const List<String> calHiderStates = ['on screen', 'background', 'locked'];

/// The conditions a calibration run was recorded under.
class CalRun {
  final String runId;
  final int startMs;
  int endMs;
  final int seekerPlayer;
  final String seekerModel;
  final String seekerOs;
  final int targetPlayer;
  String hiderModel;
  final double distanceM;
  final String holding;
  final String place;
  final String hiderState;
  final String note;

  CalRun({
    required this.runId,
    required this.startMs,
    required this.endMs,
    required this.seekerPlayer,
    required this.seekerModel,
    required this.seekerOs,
    required this.targetPlayer,
    required this.hiderModel,
    required this.distanceM,
    required this.holding,
    required this.place,
    required this.hiderState,
    this.note = '',
  });

  String get conditionLabel => '$holding · $place · hider $hiderState';

  Map<String, dynamic> toJson() => {
    'runId': runId,
    'startMs': startMs,
    'endMs': endMs,
    'seekerPlayer': seekerPlayer,
    'seekerModel': seekerModel,
    'seekerOs': seekerOs,
    'targetPlayer': targetPlayer,
    'hiderModel': hiderModel,
    'distanceM': distanceM,
    'holding': holding,
    'place': place,
    'hiderState': hiderState,
    'note': note,
  };

  static CalRun fromJson(Map<String, dynamic> j) => CalRun(
    runId: j['runId'] as String,
    startMs: j['startMs'] as int,
    endMs: j['endMs'] as int,
    seekerPlayer: j['seekerPlayer'] as int,
    seekerModel: j['seekerModel'] as String? ?? '',
    seekerOs: j['seekerOs'] as String? ?? '',
    targetPlayer: j['targetPlayer'] as int,
    hiderModel: j['hiderModel'] as String? ?? '',
    distanceM: (j['distanceM'] as num).toDouble(),
    holding: j['holding'] as String? ?? '',
    place: j['place'] as String? ?? '',
    hiderState: j['hiderState'] as String? ?? '',
    note: j['note'] as String? ?? '',
  );
}

class CalReading {
  final String runId;
  final int atMs;
  final int rssi;
  final String deviceId;
  final String source;

  const CalReading(this.runId, this.atMs, this.rssi, this.deviceId, this.source);

  Map<String, dynamic> toJson() => {'r': runId, 't': atMs, 'v': rssi, 'd': deviceId, 's': source};

  static CalReading fromJson(Map<String, dynamic> j) =>
      CalReading(j['r'] as String, j['t'] as int, j['v'] as int, j['d'] as String? ?? '', j['s'] as String? ?? '');
}

class RunSummary {
  final CalRun run;
  final int count;
  final double? median;
  final double? p10;
  final double? p90;
  final double perSecond;
  const RunSummary(this.run, this.count, this.median, this.p10, this.p90, this.perSecond);
}

/// Hit/false-tag rates for one threshold, judged the way a Pulse would be:
/// each run is cut into Pulse-length windows and a window "tags" when its
/// median is at or above the threshold with enough readings.
class ThresholdRow {
  final int threshold;
  final double hitRate; // share of near windows that would tag
  final double falseRate; // share of far windows that would tag
  final int nearWindows;
  final int farWindows;
  const ThresholdRow(this.threshold, this.hitRate, this.falseRate, this.nearWindows, this.farWindows);
  double get score => hitRate - falseRate;
}

class ThresholdAnalysis {
  final List<ThresholdRow> rows;
  final ThresholdRow? best;
  final double nearMaxM;
  final double farMinM;
  const ThresholdAnalysis(this.rows, this.best, this.nearMaxM, this.farMinM);
}

class CalibrationLog {
  final List<CalRun> runs = [];
  final List<CalReading> readings = [];

  bool get isEmpty => runs.isEmpty;

  void addRun(CalRun run, Iterable<CalReading> rs) {
    runs.add(run);
    readings.addAll(rs);
  }

  void removeRun(String runId) {
    runs.removeWhere((r) => r.runId == runId);
    readings.removeWhere((r) => r.runId == runId);
  }

  void clear() {
    runs.clear();
    readings.clear();
  }

  List<CalReading> readingsFor(String runId) => readings.where((r) => r.runId == runId).toList();

  RunSummary summarise(CalRun run) {
    final rs = readingsFor(run.runId).map((r) => r.rssi).toList();
    final secs = (run.endMs - run.startMs) / 1000;
    return RunSummary(
      run,
      rs.length,
      median(rs),
      percentile(rs, 10),
      percentile(rs, 90),
      secs > 0 ? rs.length / secs : 0,
    );
  }

  /// Runs matching optional condition filters (null = any).
  List<CalRun> filtered({String? holding, String? place, String? hiderState}) => runs
      .where(
        (r) =>
            (holding == null || r.holding == holding) &&
            (place == null || r.place == place) &&
            (hiderState == null || r.hiderState == hiderState),
      )
      .toList();

  ThresholdAnalysis analyse({
    List<CalRun>? subset,
    double nearMaxM = 5,
    double farMinM = 8,
    int windowMs = 2000,
    int minSamples = 2,
    int from = -100,
    int to = -40,
  }) {
    final rs = subset ?? runs;
    // Pre-compute every window's median (null = would not tag at any threshold).
    final near = <double?>[];
    final far = <double?>[];
    for (final run in rs) {
      final isNear = run.distanceM <= nearMaxM;
      final isFar = run.distanceM >= farMinM;
      if (!isNear && !isFar) continue;
      final vals = readingsFor(run.runId);
      for (var w = run.startMs; w + windowMs <= run.endMs; w += windowMs) {
        final inWin = vals.where((r) => r.atMs >= w && r.atMs < w + windowMs).map((r) => r.rssi).toList();
        final m = inWin.length >= minSamples ? median(inWin) : null;
        (isNear ? near : far).add(m);
      }
    }
    final rows = <ThresholdRow>[];
    if (near.isEmpty && far.isEmpty) return ThresholdAnalysis(rows, null, nearMaxM, farMinM);
    for (var t = from; t <= to; t++) {
      int hits(List<double?> ws) => ws.where((m) => m != null && m >= t).length;
      rows.add(
        ThresholdRow(
          t,
          near.isEmpty ? 0 : hits(near) / near.length,
          far.isEmpty ? 0 : hits(far) / far.length,
          near.length,
          far.length,
        ),
      );
    }
    ThresholdRow? best;
    if (near.isNotEmpty && far.isNotEmpty) {
      // Highest score (hit rate minus false-tag rate). Often a whole band of
      // thresholds scores the same; take the middle of the longest such band,
      // which leaves the most margin on both sides for phones and days that
      // read a few dB differently. Round toward the stricter end.
      final top = rows.map((r) => r.score).reduce((a, b) => a > b ? a : b);
      var bestStart = -1, bestLen = 0, curStart = -1, curLen = 0;
      for (var i = 0; i < rows.length; i++) {
        if ((rows[i].score - top).abs() < 1e-9) {
          if (curLen == 0) curStart = i;
          curLen++;
          if (curLen > bestLen) {
            bestLen = curLen;
            bestStart = curStart;
          }
        } else {
          curLen = 0;
        }
      }
      best = rows[bestStart + bestLen ~/ 2];
    }
    return ThresholdAnalysis(rows, best, nearMaxM, farMinM);
  }

  static const csvHeader = [
    'run_id',
    'timestamp_utc',
    'ms_since_run_start',
    'seeker_player',
    'seeker_model',
    'seeker_os',
    'target_player',
    'hider_model',
    'distance_m',
    'holding',
    'place',
    'hider_state',
    'note',
    'rssi_dbm',
    'device_id',
    'id_source',
  ];

  /// Raw readings, one row each. Runs with no readings get one row with an
  /// empty RSSI so that "not detected at all" is visible in the data.
  String toCsv() {
    final b = StringBuffer()..writeln(csvHeader.join(','));
    for (final run in runs) {
      final rs = readingsFor(run.runId);
      List<String> base(int? atMs) => [
        run.runId,
        atMs == null ? '' : DateTime.fromMillisecondsSinceEpoch(atMs, isUtc: true).toIso8601String(),
        atMs == null ? '' : '${atMs - run.startMs}',
        '${run.seekerPlayer}'.padLeft(2, '0'),
        run.seekerModel,
        run.seekerOs,
        '${run.targetPlayer}'.padLeft(2, '0'),
        run.hiderModel,
        _num(run.distanceM),
        run.holding,
        run.place,
        run.hiderState,
        run.note,
      ];
      if (rs.isEmpty) {
        b.writeln([...base(null), '', '', 'not detected'].map(csvField).join(','));
      }
      for (final r in rs) {
        b.writeln([...base(r.atMs), '${r.rssi}', r.deviceId, r.source].map(csvField).join(','));
      }
    }
    return b.toString();
  }

  /// One row per run with summary numbers (a second, smaller CSV).
  String summaryCsv() {
    final b = StringBuffer()
      ..writeln(
        'run_id,start_utc,seconds,target_player,hider_model,seeker_model,distance_m,holding,place,hider_state,readings,readings_per_s,median_dbm,p10_dbm,p90_dbm',
      );
    for (final run in runs) {
      final s = summarise(run);
      String f(double? v) => v == null ? '' : v.toStringAsFixed(1);
      b.writeln(
        [
          run.runId,
          DateTime.fromMillisecondsSinceEpoch(run.startMs, isUtc: true).toIso8601String(),
          ((run.endMs - run.startMs) / 1000).toStringAsFixed(1),
          '${run.targetPlayer}'.padLeft(2, '0'),
          run.hiderModel,
          run.seekerModel,
          _num(run.distanceM),
          run.holding,
          run.place,
          run.hiderState,
          '${s.count}',
          s.perSecond.toStringAsFixed(1),
          f(s.median),
          f(s.p10),
          f(s.p90),
        ].map(csvField).join(','),
      );
    }
    return b.toString();
  }
}

String _num(double d) => d == d.roundToDouble() ? d.toInt().toString() : d.toString();

/// RFC 4180 quoting. Also defuses spreadsheet formula injection for text
/// cells that start with = + - @ (numbers are left alone).
String csvField(String v) {
  var s = v;
  if (s.isNotEmpty && '=+-@'.contains(s[0]) && double.tryParse(s) == null) {
    s = "'$s";
  }
  if (s.contains(RegExp(r'[",\r\n]'))) {
    return '"${s.replaceAll('"', '""')}"';
  }
  return s;
}
