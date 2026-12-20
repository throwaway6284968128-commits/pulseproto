import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'widget_test.dart' as w;

/// Every screen on the smallest supported iPhone (iPhone SE 1st gen,
/// 320 x 568 points) with large text, so nothing overflows on testers' phones.
void main() {
  for (final scale in [1.0, 1.3]) {
    testWidgets('all screens fit 320x568 at text scale $scale', (t) async {
      t.view.physicalSize = const Size(640, 1136);
      t.view.devicePixelRatio = 2;
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final h = await w.harness(hiders: w.fixedHiders());
      await w.pin(h);
      await w.startAs(t, h, 'seeker');
      await t.pump(const Duration(seconds: 2));
      await t.tap(find.byKey(const Key('pulse')));
      await t.pump(const Duration(milliseconds: 2100));
      await w.reveal(t, find.byKey(const Key('player-23')));
      await t.tap(find.byKey(const Key('open-settings')));
      await t.pumpAndSettle();
      Navigator.of(t.element(find.text('Pulse settings'))).pop();
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('open-calibration')));
      await t.pump(const Duration(seconds: 2));
      await w.tapKey(t, 'seen-7');
      await w.tapKey(t, 'secs-10 s');
      await w.tapKey(t, 'record');
      await t.pump(const Duration(seconds: 11));
      await w.reveal(t, find.byKey(const Key('export')));
      await t.pageBack();
      await t.pump(const Duration(seconds: 1));
      await t.tap(find.byKey(const Key('stop')));
      await t.pumpAndSettle();
      await w.tapKey(t, 'role-hider');
      await w.tapKey(t, 'start');
      await t.pump(const Duration(seconds: 2));
      await w.reveal(t, find.text('Broadcasting started'));
      await t.tap(find.byKey(const Key('stop')));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });
  }
}
