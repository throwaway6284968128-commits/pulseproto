import 'package:clock/clock.dart';
import 'package:material_ui/material_ui.dart';

import '../app/hider_controller.dart';
import '../ble/ble_backend.dart';
import '../core/player_id.dart';
import '../services/app_services.dart';
import 'theme.dart';
import 'widgets.dart';

class HiderScreen extends StatefulWidget {
  final AppServices services;
  final int player;
  const HiderScreen({super.key, required this.services, required this.player});

  @override
  State<HiderScreen> createState() => _HiderScreenState();
}

class _HiderScreenState extends State<HiderScreen> {
  late final HiderController ctl;

  @override
  void initState() {
    super.initState();
    ctl = HiderController(widget.services, widget.player)..start();
  }

  @override
  void dispose() {
    ctl.dispose();
    super.dispose();
  }

  Future<void> _stop() async {
    await ctl.stop();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final c = PgColors.of(context);
    return ListenableBuilder(
      listenable: ctl,
      builder: (context, _) {
        final on = ctl.status == AdvertisingStatus.advertising;
        final err = ctl.status == AdvertisingStatus.error;
        final (statusText, statusColor) = switch (ctl.status) {
          AdvertisingStatus.advertising => ('Broadcasting', c.accentText),
          AdvertisingStatus.starting => ('Starting…', c.ink2),
          AdvertisingStatus.error => ('Not broadcasting', c.danger),
          AdvertisingStatus.idle => (ctl.starting ? 'Starting…' : 'Not broadcasting', c.ink2),
        };
        final since = ctl.broadcastingSince;
        return Scaffold(
          appBar: AppBar(
            title: Text('Hider ${playerLabel(widget.player)}'),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 12),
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
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                  children: [
                    if (ctl.problem != null) ...[
                      ProblemCard(
                        problem: ctl.problem!,
                        onRetry: ctl.start,
                        onSettings: widget.services.backend.openAppSettings,
                      ),
                      const SizedBox(height: 16),
                    ],
                    Center(
                      child: Container(
                        width: 200,
                        height: 200,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: on ? Pg.lime : c.surface2,
                          border: Border.all(color: on ? Pg.lime : c.line, width: 10),
                        ),
                        alignment: Alignment.center,
                        padding: const EdgeInsets.all(18),
                        // Scales down with large accessibility text sizes.
                        child: FittedBox(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                playerLabel(widget.player),
                                key: const Key('big-number'),
                                style: TextStyle(
                                  fontSize: 84,
                                  fontWeight: FontWeight.w800,
                                  height: 1,
                                  color: on ? Pg.ink : Theme.of(context).colorScheme.onSurface,
                                ),
                              ),
                              Text(
                                'PLAYER',
                                style: TextStyle(
                                  letterSpacing: 2,
                                  fontWeight: FontWeight.w700,
                                  color: on ? Pg.ink : c.ink2,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Center(
                      child: Text(
                        statusText,
                        key: const Key('hider-status'),
                        style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: statusColor),
                      ),
                    ),
                    if (since != null)
                      Center(
                        child: Text(
                          'On air for ${fmtDuration(clock.now().difference(since))}',
                          style: TextStyle(color: c.ink2),
                        ),
                      ),
                    if (err) ...[
                      const SizedBox(height: 8),
                      Text(
                        widget.services.backend.lastAdvertisingError ?? '',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: c.danger),
                      ),
                      const SizedBox(height: 8),
                      Center(
                        child: FilledButton(onPressed: ctl.start, child: const Text('Try again')),
                      ),
                    ],
                    const SizedBox(height: 20),
                    SectionCard(
                      padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
                      child: Material(
                        type: MaterialType.transparency,
                        child: SwitchListTile(
                          key: const Key('keep-screen-on'),
                          contentPadding: EdgeInsets.zero,
                          value: ctl.keepScreenOn,
                          onChanged: ctl.setKeepScreenOn,
                          title: const Text('Keep screen on', style: TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: Text(
                            'Leave on during play. Turn off for the background test.',
                            style: TextStyle(color: c.ink2),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    SectionCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Background test', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                          const SizedBox(height: 6),
                          Text(
                            '1. Check a Seeker phone shows player ${playerLabel(widget.player)}.\n'
                            '2. Press Home (app in background). Note what the Seeker shows after 30 s.\n'
                            '3. Lock this phone. Note again after 30 s.\n'
                            '4. Come back here. The log below has the exact times.',
                            style: TextStyle(color: c.ink2, height: 1.4),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    SectionCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'What other phones receive',
                            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                          ),
                          const SizedBox(height: 6),
                          SelectableText(
                            widget.services.backend.describeAdvert(widget.player),
                            style: TextStyle(color: c.ink2, fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Label('Log'),
                    const SizedBox(height: 6),
                    if (ctl.events.isEmpty) Text('Nothing yet.', style: TextStyle(color: c.ink2)),
                    for (final e in ctl.events.take(30))
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: 78,
                              child: Text(
                                fmtClock(e.at),
                                style: TextStyle(color: c.ink2, fontFeatures: const [FontFeature.tabularFigures()]),
                              ),
                            ),
                            Expanded(child: Text(e.text)),
                          ],
                        ),
                      ),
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
