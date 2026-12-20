import 'package:material_ui/material_ui.dart';

import '../ble/ble_backend.dart';
import 'theme.dart';

class Brand extends StatelessWidget {
  const Brand({super.key});

  @override
  Widget build(BuildContext context) {
    final c = PgColors.of(context);
    final ink = Theme.of(context).colorScheme.onSurface;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Mass Games Club',
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.ink2),
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                decoration: BoxDecoration(color: Pg.lime, borderRadius: BorderRadius.circular(6)),
                child: const Text(
                  'PULSE',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: 1, color: Pg.ink),
                ),
              ),
              Text(
                'PROTO',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: 1, color: ink),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// A pill-shaped label.
class Pill extends StatelessWidget {
  final String text;
  final Color? bg;
  final Color? fg;
  const Pill(this.text, {super.key, this.bg, this.fg});

  @override
  Widget build(BuildContext context) {
    final c = PgColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: bg ?? c.surface2, borderRadius: BorderRadius.circular(12)),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: fg ?? Theme.of(context).colorScheme.onSurface,
        ),
      ),
    );
  }
}

class SectionCard extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final Color? color;
  final Color? border;
  const SectionCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.color, this.border});

  @override
  Widget build(BuildContext context) {
    final c = PgColors.of(context);
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: border ?? c.line, width: border == null ? 1 : 2),
      ),
      child: child,
    );
  }
}

class Label extends StatelessWidget {
  final String text;
  const Label(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: PgColors.of(context).ink2),
  );
}

/// Horizontal bar for a signal strength between -100 and -40 dBm, with a
/// tick at the threshold.
class SignalBar extends StatelessWidget {
  final double? rssi;
  final int threshold;
  final bool stale;
  const SignalBar({super.key, required this.rssi, required this.threshold, this.stale = false});

  static double frac(num v) => ((v + 100) / 60).clamp(0.0, 1.0).toDouble();

  @override
  Widget build(BuildContext context) {
    final c = PgColors.of(context);
    final v = rssi;
    final inRange = v != null && v >= threshold;
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth;
        return SizedBox(
          height: 12,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                decoration: BoxDecoration(color: c.surface2, borderRadius: BorderRadius.circular(6)),
              ),
              if (v != null)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: w * frac(v),
                  decoration: BoxDecoration(
                    color: stale ? c.line : (inRange ? Pg.lime : Pg.orange),
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
              Positioned(
                left: (w * frac(threshold) - 1).clamp(0, w - 2),
                top: -3,
                bottom: -3,
                child: Container(width: 2, color: Theme.of(context).colorScheme.onSurface),
              ),
            ],
          ),
        );
      },
    );
  }
}

class ProblemCard extends StatelessWidget {
  final BleProblem problem;
  final VoidCallback onRetry;
  final VoidCallback onSettings;
  const ProblemCard({super.key, required this.problem, required this.onRetry, required this.onSettings});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Pg.redSoft, borderRadius: BorderRadius.circular(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Bluetooth isn’t ready',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17, color: Pg.ink),
          ),
          const SizedBox(height: 4),
          Text(problem.message, style: const TextStyle(color: Pg.ink)),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: Pg.ink, foregroundColor: Colors.white),
                onPressed: onRetry,
                child: const Text('Try again'),
              ),
              if (problem.openSettings)
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Pg.ink,
                    side: const BorderSide(color: Pg.ink),
                  ),
                  onPressed: onSettings,
                  child: const Text('Open Settings'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A row of single-choice chips.
class ChoiceRow<T> extends StatelessWidget {
  final List<T> values;
  final T? selected;
  final String Function(T) label;
  final ValueChanged<T>? onSelected;
  final String? keyPrefix;
  const ChoiceRow({
    super.key,
    required this.values,
    required this.selected,
    required this.label,
    required this.onSelected,
    this.keyPrefix,
  });

  @override
  Widget build(BuildContext context) {
    final bg = Theme.of(context).scaffoldBackgroundColor;
    final ink = Theme.of(context).colorScheme.onSurface;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final v in values)
          ChoiceChip(
            key: keyPrefix == null ? null : Key('$keyPrefix-${label(v)}'),
            label: Text(label(v)),
            selected: v == selected,
            labelStyle: TextStyle(fontWeight: FontWeight.w600, color: v == selected ? bg : ink),
            onSelected: onSelected == null ? null : (_) => onSelected!(v),
          ),
      ],
    );
  }
}

String fmtDbm(num? v) => v == null ? '—' : '${v.round()} dBm';

String fmtClock(DateTime t) {
  String p(int v) => v.toString().padLeft(2, '0');
  return '${p(t.hour)}:${p(t.minute)}:${p(t.second)}';
}

String fmtDuration(Duration d) {
  final s = d.inSeconds;
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}
