/// Small statistics helpers (no dependencies, easy to unit-test).
library;

double? median(Iterable<num> values) => percentile(values, 50);

/// Linear-interpolated percentile, [p] in 0..100. Null for no values.
double? percentile(Iterable<num> values, double p) {
  final v = values.map((e) => e.toDouble()).toList()..sort();
  if (v.isEmpty) return null;
  if (v.length == 1) return v.first;
  final rank = (p.clamp(0, 100) / 100) * (v.length - 1);
  final lo = rank.floor();
  final hi = rank.ceil();
  return v[lo] + (v[hi] - v[lo]) * (rank - lo);
}

double? mean(Iterable<num> values) {
  if (values.isEmpty) return null;
  var s = 0.0;
  var n = 0;
  for (final x in values) {
    s += x;
    n++;
  }
  return s / n;
}
