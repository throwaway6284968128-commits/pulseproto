import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app/seeker_controller.dart';
import '../core/calibration.dart';
import '../core/player_id.dart';
import '../services/app_services.dart';
import 'theme.dart';
import 'widgets.dart';

class CalibrationScreen extends StatefulWidget {
  final AppServices services;
  final int player;
  const CalibrationScreen({super.key, required this.services, required this.player});

  @override
  State<CalibrationScreen> createState() => _CalibrationScreenState();
}

class _CalibrationScreenState extends State<CalibrationScreen> {
  late final SeekerController ctl;
  final _target = TextEditingController();
  final _model = TextEditingController();
  final _note = TextEditingController();
  final _scroll = ScrollController();
  final _exportKey = GlobalKey();
  double _distance = 5;
  String _holding = 'hand';
  String _place = 'outdoor';
  String _hiderState = 'on screen';
  int _seconds = 30;
  String? _targetError;
  String? _filter; // analysis filter: null = all, or a holding/place value

  @override
  void initState() {
    super.initState();
    ctl = SeekerController(widget.services, widget.player)..start();
    final ch = widget.services.settings.calChoices;
    _distance = (ch['distance'] as num?)?.toDouble() ?? 5;
    _holding = ch['holding'] as String? ?? 'hand';
    _place = ch['place'] as String? ?? 'outdoor';
    _hiderState = ch['hiderState'] as String? ?? 'on screen';
    _seconds = ch['seconds'] as int? ?? 30;
    final t = ch['target'] as int?;
    if (t != null) {
      _target.text = playerLabel(t);
      _model.text = widget.services.settings.hiderModels[t] ?? '';
    }
    widget.services.setWakelock(true);
  }

  @override
  void dispose() {
    widget.services.setWakelock(false);
    ctl.dispose();
    _target.dispose();
    _model.dispose();
    _note.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _saveChoices() {
    widget.services.settings.calChoices = {
      'distance': _distance,
      'holding': _holding,
      'place': _place,
      'hiderState': _hiderState,
      'seconds': _seconds,
      if (parsePlayerInput(_target.text) != null) 'target': parsePlayerInput(_target.text),
    };
  }

  void _pickTarget(int p) {
    setState(() {
      _target.text = playerLabel(p);
      _targetError = null;
      final known = widget.services.settings.hiderModels[p] ?? ctl.tracker.tracks[p]?.model;
      if (known != null) _model.text = known;
    });
  }

  void _record() {
    FocusScope.of(context).unfocus();
    final t = parsePlayerInput(_target.text);
    if (t == null) {
      setState(() => _targetError = 'Enter the Hider’s player number (1–99).');
      return;
    }
    setState(() => _targetError = null);
    final model = _model.text.trim().isNotEmpty ? _model.text.trim() : (ctl.tracker.tracks[t]?.model ?? '');
    if (model.isNotEmpty) widget.services.settings.setHiderModel(t, model);
    _saveChoices();
    ctl.startRecording(
      targetPlayer: t,
      distanceM: _distance,
      holding: _holding,
      place: _place,
      hiderState: _hiderState,
      hiderModel: model,
      seconds: _seconds,
      note: _note.text,
    );
    HapticFeedback.mediumImpact();
    // The short recording card replaces the long form; show it.
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _finish({bool discard = false}) async {
    await ctl.finishRecording(discard: discard);
  }

  Future<void> _export() async {
    final log = ctl.calLog;
    if (log.isEmpty) return;
    final stamp = AppServices.stamp();
    // iPads need a point for the share sheet's arrow; use the Export button.
    Rect? origin;
    final box = _exportKey.currentContext?.findRenderObject();
    if (box is RenderBox && box.hasSize) origin = box.localToGlobal(Offset.zero) & box.size;
    final msg = await widget.services.exporter.exportCsv(
      {'pulse_calibration_$stamp.csv': log.toCsv(), 'pulse_calibration_summary_$stamp.csv': log.summaryCsv()},
      subject: 'Pulse Hunt calibration $stamp',
      origin: origin,
    );
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _confirmClear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete all runs?'),
        content: Text('This removes ${ctl.calLog.runs.length} runs from this phone. Export first if you need them.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(
            key: const Key('confirm-clear'),
            onPressed: () => Navigator.pop(context, true),
            child: Text('Delete all', style: TextStyle(color: PgColors.of(context).danger)),
          ),
        ],
      ),
    );
    if (ok == true) await ctl.clearLog();
  }

  @override
  Widget build(BuildContext context) {
    // The form rebuilds only on real changes; the live readouts inside it
    // have their own builders that refresh 4 times a second.
    return ListenableBuilder(
      listenable: ctl.structure,
      builder: (context, _) {
        final c = PgColors.of(context);
        final rec = ctl.recording;
        return Scaffold(
          appBar: AppBar(title: const Text('Calibration')),
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: ListView(
                  controller: _scroll,
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
                  children: [
                    Text(
                      'This phone (${widget.services.device.model}) measures one Hider. '
                      'Mark the distance on the ground, stand still, then record.',
                      style: TextStyle(color: c.ink2),
                    ),
                    const SizedBox(height: 12),
                    if (ctl.problem != null) ...[
                      ProblemCard(
                        problem: ctl.problem!,
                        onRetry: ctl.start,
                        onSettings: widget.services.backend.openAppSettings,
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (rec != null)
                      ListenableBuilder(listenable: ctl, builder: (context, _) => _recordingCard(context, rec))
                    else
                      _setupCard(context),
                    const SizedBox(height: 16),
                    _analysisCard(context),
                    const SizedBox(height: 16),
                    _runsCard(context),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// Players currently heard, as chips to pick from (refreshes live).
  Widget _seenChips(BuildContext context) {
    return ListenableBuilder(
      listenable: ctl,
      builder: (context, _) {
        final now = ctl.nowMs;
        final seen = ctl.tracker.ranked(now, SeekerController.smoothWindowMs);
        final target = parsePlayerInput(_target.text);
        if (seen.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final t in seen.take(8))
                ChoiceChip(
                  key: Key('seen-${t.player}'),
                  label: Text('${playerLabel(t.player)}  ${fmtDbm(t.smoothed(now, SeekerController.smoothWindowMs))}'),
                  selected: target == t.player,
                  labelStyle: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: target == t.player
                        ? Theme.of(context).scaffoldBackgroundColor
                        : Theme.of(context).colorScheme.onSurface,
                  ),
                  onSelected: (_) => _pickTarget(t.player),
                ),
            ],
          ),
        );
      },
    );
  }

  /// "Now: -63 dBm" for the chosen target (refreshes live).
  Widget _liveTarget(BuildContext context, int target) {
    final c = PgColors.of(context);
    return ListenableBuilder(
      listenable: ctl,
      builder: (context, _) {
        final live = ctl.tracker.tracks[target]?.smoothed(ctl.nowMs, SeekerController.smoothWindowMs);
        return Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            live == null ? 'Not hearing ${playerLabel(target)} right now.' : 'Now: ${fmtDbm(live)}',
            style: TextStyle(fontSize: 13, color: c.ink2),
          ),
        );
      },
    );
  }

  /// Confirms the run just saved, with its headline numbers.
  Widget _savedBanner(BuildContext context, CalRun run) {
    final sum = ctl.calLog.summarise(run);
    final what = sum.count == 0 ? 'not detected' : '${sum.count} readings, median ${fmtDbm(sum.median)}';
    return Container(
      key: const Key('saved-note'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: Pg.lime, borderRadius: BorderRadius.circular(12)),
      child: Text(
        'Saved: ${playerLabel(run.targetPlayer)} at ${run.distanceM.toStringAsFixed(0)} m, $what. '
        'Set up the next distance or condition.',
        style: const TextStyle(color: Pg.ink, fontWeight: FontWeight.w600),
      ),
    );
  }

  Widget _setupCard(BuildContext context) {
    final c = PgColors.of(context);
    final target = parsePlayerInput(_target.text);
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (ctl.lastSaved != null) ...[_savedBanner(context, ctl.lastSaved!), const SizedBox(height: 14)],
          const Label('Hider being measured'),
          const SizedBox(height: 6),
          _seenChips(context),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 110,
                child: TextField(
                  key: const Key('target-input'),
                  controller: _target,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(2)],
                  decoration: const InputDecoration(labelText: 'Player'),
                  // iPhone number pads have no Done key.
                  onTapOutside: (_) => FocusScope.of(context).unfocus(),
                  onChanged: (v) {
                    if (v.length == 2) FocusScope.of(context).unfocus();
                    final p = parsePlayerInput(v);
                    if (p != null) {
                      final m = widget.services.settings.hiderModels[p];
                      if (m != null) _model.text = m;
                    }
                    setState(() {});
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  key: const Key('model-input'),
                  controller: _model,
                  decoration: const InputDecoration(labelText: 'Phone model', hintText: 'e.g. iPhone 13'),
                  textInputAction: TextInputAction.done,
                  onTapOutside: (_) => FocusScope.of(context).unfocus(),
                ),
              ),
            ],
          ),
          if (_targetError != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                _targetError!,
                key: const Key('target-error'),
                style: TextStyle(color: c.danger),
              ),
            ),
          if (target != null) _liveTarget(context, target),
          const SizedBox(height: 16),
          const Label('Distance'),
          const SizedBox(height: 6),
          ChoiceRow<double>(
            keyPrefix: 'dist',
            values: calDistances,
            selected: _distance,
            label: (v) => '${v.toStringAsFixed(0)} m',
            onSelected: (v) => setState(() => _distance = v),
          ),
          const SizedBox(height: 14),
          const Label('Hider’s phone is'),
          const SizedBox(height: 6),
          ChoiceRow<String>(
            keyPrefix: 'hold',
            values: calHoldings,
            selected: _holding,
            label: (v) => v == 'hand' ? 'In hand' : 'In pocket',
            onSelected: (v) => setState(() => _holding = v),
          ),
          const SizedBox(height: 14),
          const Label('Where'),
          const SizedBox(height: 6),
          ChoiceRow<String>(
            keyPrefix: 'place',
            values: calPlaces,
            selected: _place,
            label: (v) => v == 'indoor' ? 'Indoor' : 'Outdoor',
            onSelected: (v) => setState(() => _place = v),
          ),
          const SizedBox(height: 14),
          const Label('Hider app'),
          const SizedBox(height: 6),
          ChoiceRow<String>(
            keyPrefix: 'state',
            values: calHiderStates,
            selected: _hiderState,
            label: (v) => switch (v) {
              'on screen' => 'On screen',
              'background' => 'In background',
              _ => 'Phone locked',
            },
            onSelected: (v) => setState(() => _hiderState = v),
          ),
          const SizedBox(height: 14),
          const Label('Record for'),
          const SizedBox(height: 6),
          ChoiceRow<int>(
            keyPrefix: 'secs',
            values: const [10, 20, 30, 60],
            selected: _seconds,
            label: (v) => '$v s',
            onSelected: (v) => setState(() => _seconds = v),
          ),
          const SizedBox(height: 14),
          TextField(
            key: const Key('note-input'),
            controller: _note,
            decoration: const InputDecoration(labelText: 'Note (optional)', hintText: 'e.g. crowd between phones'),
            textInputAction: TextInputAction.done,
            onTapOutside: (_) => FocusScope.of(context).unfocus(),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: const Key('record'),
              onPressed: ctl.scanState == ScanState.scanning ? _record : null,
              child: Text('Record ${_distance.toStringAsFixed(0)} m for $_seconds s'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _recordingCard(BuildContext context, Recording rec) {
    final c = PgColors.of(context);
    final now = ctl.nowMs;
    final total = rec.endsAtMs - rec.run.startMs;
    final left = ((rec.endsAtMs - now) / 1000).clamp(0, 9999);
    final vals = rec.readings.map((r) => r.rssi).toList()..sort();
    final med = vals.isEmpty ? null : vals[vals.length ~/ 2];
    return SectionCard(
      border: Pg.lime,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Recording ${playerLabel(rec.run.targetPlayer)} at ${rec.run.distanceM.toStringAsFixed(0)} m',
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
          Text(rec.run.conditionLabel, style: TextStyle(color: c.ink2)),
          const SizedBox(height: 12),
          LinearProgressIndicator(
            value: total <= 0 ? 1 : ((now - rec.run.startMs) / total).clamp(0, 1),
            minHeight: 10,
            borderRadius: BorderRadius.circular(5),
            color: Pg.lime,
            backgroundColor: c.surface2,
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: _stat(context, 'Time left', '${left.toStringAsFixed(0)} s')),
              const SizedBox(width: 8),
              Expanded(child: _stat(context, 'Readings', '${rec.readings.length}', key: const Key('rec-count'))),
              const SizedBox(width: 8),
              Expanded(child: _stat(context, 'Median', fmtDbm(med))),
            ],
          ),
          if (rec.readings.isEmpty && now - rec.run.startMs > 3000) ...[
            const SizedBox(height: 10),
            Text(
              'Nothing heard from ${playerLabel(rec.run.targetPlayer)} yet. That is a valid result too: keep going, '
              'it will be logged as “not detected”.',
              style: TextStyle(color: c.danger),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  key: const Key('finish-early'),
                  onPressed: () => _finish(),
                  child: const Text('Stop and save'),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                key: const Key('discard'),
                onPressed: () => _finish(discard: true),
                child: const Text('Discard'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _stat(BuildContext context, String label, String value, {Key? key}) {
    final c = PgColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: c.surface2, borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 12, color: c.ink2, fontWeight: FontWeight.w600),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              key: key,
              maxLines: 1,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }

  Widget _analysisCard(BuildContext context) {
    final c = PgColors.of(context);
    final log = ctl.calLog;
    final subset = switch (_filter) {
      null => log.runs,
      'hand' || 'pocket' => log.filtered(holding: _filter),
      _ => log.filtered(place: _filter),
    };
    final a = log.analyse(subset: subset, windowMs: ctl.settings.windowMs, minSamples: ctl.settings.minSamples);
    final best = a.best;
    final current = a.rows.where((r) => r.threshold == ctl.settings.thresholdDbm).firstOrNull;
    String pct(double v) => '${(v * 100).round()}%';
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Which threshold?', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(
            'Each run is cut into ${(ctl.settings.windowMs / 1000).toStringAsFixed(1)} s Pulses. '
            'A good threshold tags at 5 m or closer and doesn’t tag at 8 m or further.',
            style: TextStyle(fontSize: 13, color: c.ink2),
          ),
          const SizedBox(height: 10),
          ChoiceRow<String?>(
            keyPrefix: 'filter',
            values: const [null, 'hand', 'pocket', 'indoor', 'outdoor'],
            selected: _filter,
            label: (v) => v == null ? 'All runs' : (v[0].toUpperCase() + v.substring(1)),
            onSelected: (v) => setState(() => _filter = v),
          ),
          const SizedBox(height: 12),
          if (best == null)
            Text(
              a.rows.isEmpty
                  ? 'Record at least one run at 1–5 m and one at 8–10 m.'
                  : (a.rows.first.nearWindows == 0
                        ? 'Now record a run at 1, 3 or 5 m.'
                        : 'Now record a run at 8 or 10 m.'),
              key: const Key('analysis-empty'),
              style: TextStyle(color: c.ink2),
            )
          else ...[
            Text(
              'Best: ${best.threshold} dBm',
              key: const Key('best-threshold'),
              style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
            ),
            Text(
              'Tags ${pct(best.hitRate)} of Pulses at ≤5 m and ${pct(best.falseRate)} at ≥8 m '
              '(${best.nearWindows} near / ${best.farWindows} far Pulses).',
            ),
            if (current != null && current.threshold != best.threshold)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Current ${current.threshold} dBm: ${pct(current.hitRate)} near, ${pct(current.falseRate)} far.',
                  style: TextStyle(fontSize: 13, color: c.ink2),
                ),
              ),
            if (best.score < 0.6)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Near and far overlap a lot under these conditions: no threshold separates them cleanly.',
                  style: TextStyle(color: c.danger, fontWeight: FontWeight.w600),
                ),
              ),
            const SizedBox(height: 10),
            if (best.threshold != ctl.settings.thresholdDbm)
              OutlinedButton(
                key: const Key('use-best'),
                onPressed: () {
                  ctl.updateSettings(ctl.settings.copyWith(thresholdDbm: best.threshold));
                  ScaffoldMessenger.of(context)
                      .showSnackBar(SnackBar(content: Text('Pulse threshold set to ${best.threshold} dBm')));
                },
                child: Text('Use ${best.threshold} dBm for Pulse'),
              )
            else
              Text('This is the current Pulse threshold.', style: TextStyle(color: c.accentText)),
          ],
        ],
      ),
    );
  }

  Widget _runsCard(BuildContext context) {
    final c = PgColors.of(context);
    final log = ctl.calLog;
    final runs = log.runs.reversed.toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Label('Runs on this phone (${log.runs.length})')),
            if (!log.isEmpty)
              TextButton(key: const Key('clear-log'), onPressed: _confirmClear, child: const Text('Delete all')),
          ],
        ),
        const SizedBox(height: 6),
        if (runs.isEmpty)
          SectionCard(
            child: Text('No runs yet.', style: TextStyle(color: c.ink2)),
          )
        else
          SectionCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: Column(
              children: [
                for (var i = 0; i < runs.length; i++) ...[
                  if (i > 0) const Divider(),
                  _runRow(context, log.summarise(runs[i])),
                ],
              ],
            ),
          ),
        const SizedBox(height: 12),
        SizedBox(
          key: _exportKey,
          width: double.infinity,
          child: FilledButton.icon(
            key: const Key('export'),
            onPressed: log.isEmpty || ctl.isRecording ? null : _export,
            icon: const Icon(Icons.ios_share),
            label: const Text('Export CSV'),
          ),
        ),
        const SizedBox(height: 6),
        Text('Two files: every reading, and one summary line per run.', style: TextStyle(fontSize: 12, color: c.ink2)),
      ],
    );
  }

  Widget _runRow(BuildContext context, RunSummary s) {
    final c = PgColors.of(context);
    final r = s.run;
    String f(double? v) => v == null ? '—' : v.round().toString();
    return Padding(
      key: Key('run-${r.runId}'),
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          SizedBox(
            width: 52,
            child: Text(
              '${r.distanceM.toStringAsFixed(0)} m',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.count == 0
                      ? 'Player ${playerLabel(r.targetPlayer)}: not detected'
                      : 'Player ${playerLabel(r.targetPlayer)}: median ${f(s.median)} dBm (${f(s.p10)} to ${f(s.p90)})',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                Text(
                  '${r.conditionLabel} · ${s.count} readings, ${s.perSecond.toStringAsFixed(1)}/s'
                  '${r.hiderModel.isNotEmpty ? ' · ${r.hiderModel}' : ''}',
                  style: TextStyle(fontSize: 12, color: c.ink2),
                ),
              ],
            ),
          ),
          IconButton(
            key: Key('delete-${r.runId}'),
            tooltip: 'Delete run',
            onPressed: () => ctl.deleteRun(r.runId),
            icon: Icon(Icons.delete_outline, color: c.ink2),
          ),
        ],
      ),
    );
  }
}
