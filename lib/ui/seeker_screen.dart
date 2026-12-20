import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app/seeker_controller.dart';
import '../core/advert.dart';
import '../core/player_id.dart';
import '../core/pulse.dart';
import '../core/rssi_tracker.dart';
import '../services/app_services.dart';
import 'calibration_screen.dart';
import 'theme.dart';
import 'widgets.dart';

class SeekerScreen extends StatefulWidget {
  final AppServices services;
  final int player;
  const SeekerScreen({super.key, required this.services, required this.player});

  @override
  State<SeekerScreen> createState() => _SeekerScreenState();
}

class _SeekerScreenState extends State<SeekerScreen> {
  late final SeekerController ctl;

  @override
  void initState() {
    super.initState();
    ctl = SeekerController(widget.services, widget.player);
    ctl.onPulseResult = (r) {
      if (r.isMiss) {
        HapticFeedback.lightImpact();
      } else {
        HapticFeedback.heavyImpact();
      }
    };
    ctl.start();
    widget.services.setWakelock(true);
  }

  @override
  void dispose() {
    widget.services.setWakelock(false);
    ctl.dispose();
    super.dispose();
  }

  Future<void> _stop() async {
    await ctl.stop();
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _openCalibration() async {
    await ctl.stop();
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CalibrationScreen(services: widget.services, player: widget.player),
      ),
    );
    ctl.settings = widget.services.settings.pulse; // calibration may have changed the threshold
    if (mounted) await ctl.start();
  }

  void _openSettings() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => ListenableBuilder(
        listenable: ctl,
        builder: (context, _) => _SettingsSheet(ctl: ctl),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = PgColors.of(context);
    return ListenableBuilder(
      listenable: ctl,
      builder: (context, _) {
        final now = ctl.nowMs;
        final ranked = ctl.tracker.ranked(now, SeekerController.smoothWindowMs);
        return Scaffold(
          appBar: AppBar(
            title: Text('Seeker ${playerLabel(widget.player)}'),
            actions: [
              IconButton(
                key: const Key('open-calibration'),
                tooltip: 'Calibration',
                onPressed: _openCalibration,
                icon: const Icon(Icons.straighten),
              ),
              IconButton(
                key: const Key('open-settings'),
                tooltip: 'Pulse settings',
                onPressed: _openSettings,
                icon: const Icon(Icons.tune),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 12, left: 4),
                child: OutlinedButton(
                  key: const Key('stop'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: c.danger,
                    side: BorderSide(color: c.danger, width: 2),
                    minimumSize: const Size(48, 40),
                  ),
                  onPressed: _stop,
                  child: const Text('Stop'),
                ),
              ),
            ],
          ),
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
                  children: [
                    if (ctl.problem != null) ...[
                      ProblemCard(
                        problem: ctl.problem!,
                        onRetry: ctl.start,
                        onSettings: widget.services.backend.openAppSettings,
                      ),
                      const SizedBox(height: 12),
                    ],
                    _PulsePanel(ctl: ctl, now: now),
                    const SizedBox(height: 12),
                    _ThresholdCard(ctl: ctl),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        const Expanded(child: Label('Nearby players, strongest first')),
                        Text(
                          switch (ctl.scanState) {
                            ScanState.scanning => 'Scanning',
                            ScanState.starting => 'Starting…',
                            ScanState.problem => 'Stopped',
                            ScanState.off => 'Off',
                          },
                          key: const Key('scan-state'),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: ctl.scanState == ScanState.scanning ? c.accentText : c.ink2,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    if (ranked.isEmpty)
                      SectionCard(
                        child: Text(
                          ctl.scanState == ScanState.scanning
                              ? 'No Hiders heard yet. Start Hider mode on another phone nearby.'
                              : 'Not scanning.',
                          style: TextStyle(color: c.ink2),
                        ),
                      )
                    else
                      SectionCard(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                        child: Column(
                          children: [
                            for (var i = 0; i < ranked.length; i++) ...[
                              if (i > 0) const Divider(),
                              _PlayerRow(ctl: ctl, track: ranked[i], now: now),
                            ],
                          ],
                        ),
                      ),
                    if (ctl.unknownOverflow.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      _UnknownOverflowCard(ctl: ctl, now: now),
                    ],
                    if (ctl.history.length > 1) ...[
                      const SizedBox(height: 16),
                      const Label('Earlier Pulses'),
                      const SizedBox(height: 6),
                      for (final r in ctl.history.skip(1).take(8))
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Text(
                            '${fmtClock(DateTime.fromMillisecondsSinceEpoch(r.startMs))}  ${_resultLine(r)}',
                            style: TextStyle(color: c.ink2, fontSize: 13),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Why a Pulse missed, naming the strongest player that could have been tagged.
String _missReason(PulseResult r) {
  if (r.candidates.isEmpty) return 'Nobody heard during the Pulse';
  final open = r.candidates.where((c) => !c.alreadyTagged).toList();
  if (open.isEmpty) return 'Only already-tagged players heard';
  final st = open.first;
  return 'Strongest: ${playerLabel(st.player)} at ${fmtDbm(st.medianRssi)}'
      '${st.aboveThreshold && !st.enoughSamples ? ' (too few readings)' : ''}';
}

String _resultLine(PulseResult r) {
  final w = r.winner;
  if (w != null) return 'Tagged ${playerLabel(w.player)} at ${fmtDbm(w.medianRssi)}';
  return 'Miss: ${_missReason(r)}';
}

class _PulsePanel extends StatelessWidget {
  final SeekerController ctl;
  final int now;
  const _PulsePanel({required this.ctl, required this.now});

  @override
  Widget build(BuildContext context) {
    final c = PgColors.of(context);
    final s = ctl.settings;
    final left = ctl.cooldownLeft(now);
    final listening = ctl.phase == PulsePhase.listening;
    final cooling = left > 0;
    final off = ctl.scanState != ScanState.scanning;
    final done = cooling ? 1 - left * 1000 / s.cooldownMs : 1.0;

    String title;
    String sub;
    Color? titleColor;
    final r = ctl.lastResult;
    if (listening) {
      title = 'Listening…';
      sub = 'Hold still for ${(s.windowMs / 1000).toStringAsFixed(1)} s';
    } else if (r == null) {
      title = 'Ready to hunt';
      sub = 'Get within about 5 m of a Hider, then Pulse';
    } else if (r.isMiss) {
      title = 'Miss';
      sub = _missReason(r);
      titleColor = c.ink2;
    } else {
      final w = r.winner!;
      title = 'Tagged ${playerLabel(w.player)}!';
      sub = '${fmtDbm(w.medianRssi)}, ${w.samples} readings';
      if (r.closeCall()) {
        final ru = r.runnerUp!;
        sub += ' · close call: ${playerLabel(ru.player)} at ${fmtDbm(ru.medianRssi)}';
      }
      titleColor = c.accentText;
    }

    return SectionCard(
      child: Column(
        children: [
          Semantics(
            container: true,
            liveRegion: true,
            child: Column(
              children: [
                Text(
                  title,
                  key: const Key('pulse-title'),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: titleColor),
                ),
                const SizedBox(height: 2),
                Text(
                  sub,
                  key: const Key('pulse-sub'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: c.ink2),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: 210,
            height: 210,
            child: CustomPaint(
              painter: _RingPainter(progress: done, track: c.surface2, fill: off ? c.surface2 : Pg.lime),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Semantics(
                  container: true,
                  button: true,
                  enabled: ctl.canPulse && !cooling,
                  label: off
                      ? 'Pulse, off: not scanning'
                      : (cooling ? 'Pulse, cooling down ${left.toStringAsFixed(0)} seconds' : 'Pulse'),
                  onTap: ctl.canPulse && !cooling ? () => ctl.pulse() : null,
                  excludeSemantics: true,
                  child: Material(
                    shape: const CircleBorder(),
                    color: (cooling || off) ? c.surface2 : Pg.orange,
                    child: InkWell(
                      key: const Key('pulse'),
                      customBorder: const CircleBorder(),
                      onTap: ctl.canPulse && !cooling ? () => ctl.pulse() : null,
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              off ? 'OFF' : (cooling ? '${left.toStringAsFixed(1)} s' : 'PULSE'),
                              key: const Key('pulse-label'),
                              style: TextStyle(
                                fontSize: 34,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 2,
                                color: (cooling || off) ? c.ink2 : Pg.ink,
                              ),
                            ),
                            Text(
                              off
                                  ? 'Not scanning'
                                  : (listening ? 'Listening' : (cooling ? 'Cooling down' : 'Tap to tag')),
                              style: TextStyle(fontWeight: FontWeight.w600, color: (cooling || off) ? c.ink2 : Pg.ink),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                ctl.tagged.isEmpty
                    ? 'One Hider per Pulse · ${s.cooldownMs ~/ 1000} s cooldown'
                    : 'Tagged so far: ${(ctl.tagged.toList()..sort()).map(playerLabel).join(', ')}',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: c.ink2),
              ),
              if (ctl.tagged.isNotEmpty)
                TextButton(key: const Key('reset-tags'), onPressed: ctl.resetTagged, child: const Text('Reset')),
            ],
          ),
        ],
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double progress;
  final Color track;
  final Color fill;
  _RingPainter({required this.progress, required this.track, required this.fill});

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    canvas.drawCircle(center, r, Paint()..color = track);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: r),
      -math.pi / 2,
      2 * math.pi * progress.clamp(0, 1),
      true,
      Paint()..color = fill,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.progress != progress || old.track != track || old.fill != fill;
}

class _ThresholdCard extends StatelessWidget {
  final SeekerController ctl;
  const _ThresholdCard({required this.ctl});

  @override
  Widget build(BuildContext context) {
    final c = PgColors.of(context);
    final t = ctl.settings.thresholdDbm;
    // Read the live value on each tap (not the value captured at build time)
    // so quick repeated taps all count.
    void set(int v) => ctl.updateSettings(ctl.settings.copyWith(thresholdDbm: v.clamp(-100, -40)));
    void step(int d) => set(ctl.settings.thresholdDbm + d);
    return SectionCard(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text('Tag threshold', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
              ),
              IconButton(
                key: const Key('thr-minus'),
                tooltip: 'Lower threshold',
                onPressed: () => step(-1),
                icon: const Icon(Icons.remove),
              ),
              Text(
                '$t dBm',
                key: const Key('threshold-value'),
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
              ),
              IconButton(
                key: const Key('thr-plus'),
                tooltip: 'Raise threshold',
                onPressed: () => step(1),
                icon: const Icon(Icons.add),
              ),
            ],
          ),
          Slider(
            key: const Key('threshold-slider'),
            min: -100,
            max: -40,
            divisions: 60,
            value: t.toDouble(),
            label: '$t dBm',
            onChanged: (v) => set(v.round()),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8, bottom: 6),
            child: Text(
              'Higher (closer to 0) = must be nearer to tag. Use calibration to choose.',
              style: TextStyle(fontSize: 12, color: c.ink2),
            ),
          ),
        ],
      ),
    );
  }
}

class _PlayerRow extends StatelessWidget {
  final SeekerController ctl;
  final PlayerTrack track;
  final int now;
  const _PlayerRow({required this.ctl, required this.track, required this.now});

  @override
  Widget build(BuildContext context) {
    final c = PgColors.of(context);
    final sm = track.smoothed(now, SeekerController.smoothWindowMs);
    final age = (now - (track.lastSeenMs ?? now)) / 1000;
    final stale = age * 1000 > SeekerController.staleMs || sm == null;
    final inRange = !stale && sm >= ctl.settings.thresholdDbm;
    final tagged = ctl.tagged.contains(track.player);
    final rate = track.rate(now, 3000);
    return Padding(
      key: Key('player-${track.player}'),
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: inRange ? Pg.lime : c.surface2, borderRadius: BorderRadius.circular(12)),
            child: Text(
              playerLabel(track.player),
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: inRange ? Pg.ink : Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      stale ? 'Lost ${age.toStringAsFixed(0)} s ago' : fmtDbm(sm),
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: stale ? c.ink2 : null),
                    ),
                    if (inRange) const Pill('in range', bg: Pg.lime, fg: Pg.ink),
                    if (tagged) const Pill('tagged', bg: Pg.orange, fg: Pg.ink),
                    if (track.lastSource == IdSource.overflow) const Pill('iPhone bg'),
                  ],
                ),
                const SizedBox(height: 6),
                SignalBar(rssi: sm, threshold: ctl.settings.thresholdDbm, stale: stale),
                const SizedBox(height: 4),
                Text(
                  'last ${fmtDbm(track.lastRssi)} · ${rate.toStringAsFixed(1)}/s'
                  '${track.model != null ? ' · ${track.model}' : ''}',
                  style: TextStyle(fontSize: 12, color: c.ink2),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _UnknownOverflowCard extends StatelessWidget {
  final SeekerController ctl;
  final int now;
  const _UnknownOverflowCard({required this.ctl, required this.now});

  @override
  Widget build(BuildContext context) {
    final c = PgColors.of(context);
    final list = ctl.unknownOverflow.values.toList()..sort((a, b) => b.rssi.compareTo(a.rssi));
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Unidentified iPhone background adverts',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
          ),
          const SizedBox(height: 4),
          Text(
            'Backgrounded iPhones running any app, not necessarily PulseProto. '
            'An iPhone Hider seen on screen first is linked automatically when it goes to the background.',
            style: TextStyle(fontSize: 12, color: c.ink2),
          ),
          const SizedBox(height: 6),
          for (final u in list.take(6))
            Text(
              '${fmtDbm(u.rssi)} · bits ${bitsToHex(u.bits)}',
              style: TextStyle(fontSize: 12, color: c.ink2, fontFamily: 'monospace'),
            ),
        ],
      ),
    );
  }
}

class _SettingsSheet extends StatelessWidget {
  final SeekerController ctl;
  const _SettingsSheet({required this.ctl});

  @override
  Widget build(BuildContext context) {
    final c = PgColors.of(context);
    final s = ctl.settings;
    // Scrolls so it still fits on a small iPhone with large text.
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Pulse settings', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
            const SizedBox(height: 14),
            const Label('Listening time per Pulse'),
            const SizedBox(height: 6),
            ChoiceRow<int>(
              keyPrefix: 'window',
              values: const [1000, 1500, 2000, 3000],
              selected: s.windowMs,
              label: (v) => '${(v / 1000).toStringAsFixed(v % 1000 == 0 ? 0 : 1)} s',
              onSelected: (v) => ctl.updateSettings(s.copyWith(windowMs: v)),
            ),
            const SizedBox(height: 14),
            const Label('Readings needed to tag'),
            const SizedBox(height: 6),
            ChoiceRow<int>(
              keyPrefix: 'min',
              values: const [1, 2, 3, 5],
              selected: s.minSamples,
              label: (v) => '$v',
              onSelected: (v) => ctl.updateSettings(s.copyWith(minSamples: v)),
            ),
            const SizedBox(height: 6),
            Text(
              'More readings = fewer lucky tags, but slow phones may miss.',
              style: TextStyle(fontSize: 12, color: c.ink2),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: s.skipTagged,
              onChanged: (v) => ctl.updateSettings(s.copyWith(skipTagged: v)),
              title: const Text(
                'Ignore players already tagged',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
              ),
            ),
            const Divider(),
            const SizedBox(height: 8),
            Text(
              'iPhone background patterns learned: ${ctl.learner.patterns.isEmpty ? 'none' : (ctl.learner.patterns.keys.toList()..sort()).map(playerLabel).join(', ')}',
              style: TextStyle(fontSize: 13, color: c.ink2),
            ),
            if (ctl.learner.patterns.isNotEmpty)
              TextButton(onPressed: ctl.forgetPatterns, child: const Text('Forget learned patterns')),
            const SizedBox(height: 6),
            Text('Cooldown is fixed at 5 s by the game rules.', style: TextStyle(fontSize: 12, color: c.ink2)),
          ],
        ),
      ),
    );
  }
}
