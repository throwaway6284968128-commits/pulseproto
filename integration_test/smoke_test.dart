// End-to-end smoke test of the REAL app (real Bluetooth backend, real
// plugins), run by CI on an iOS Simulator and an Android emulator.
//
// Neither has phone-to-phone Bluetooth, so this cannot test detection. It
// checks what would otherwise only show up on a tester's phone:
//   - the app starts without a native crash (plugins, Info.plist, manifest),
//   - Seeker, Hider and Calibration each reach a settled state (scanning /
//     broadcasting, or a readable "Bluetooth isn't ready" card) instead of
//     hanging on "Starting…" or throwing,
//   - Stop returns to the home screen.
// Each step prints a "SMOKE|" line; CI copies them into the build summary.

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulseproto/main.dart' as app;

void report(String msg) {
  // ignore: avoid_print
  print('SMOKE|$msg');
}

/// Pumps real frames until [done] returns non-null or [timeout] passes.
Future<T?> waitUntil<T>(WidgetTester t, T? Function() done, {Duration timeout = const Duration(seconds: 30)}) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    await t.pump();
    final r = done();
    if (r != null) return r;
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }
  return null;
}

String? textOfKey(String key) {
  final f = find.byKey(Key(key));
  if (f.evaluate().isEmpty) return null;
  final w = f.evaluate().first.widget;
  return w is Text ? w.data : null;
}

/// The message on a "Bluetooth isn't ready" card, if one is showing.
String? problemText() {
  final title = find.text('Bluetooth isn’t ready');
  if (title.evaluate().isEmpty) return null;
  final texts = find.descendant(
    of: find.ancestor(of: title, matching: find.byType(Column)).first,
    matching: find.byType(Text),
  );
  return texts.evaluate().map((e) => (e.widget as Text).data ?? '').where((s) => s.isNotEmpty).skip(1).first;
}

Future<void> tapKey(WidgetTester t, String key) async {
  final f = find.byKey(Key(key));
  await t.scrollUntilVisible(f, 120, scrollable: find.byType(Scrollable).first, maxScrolls: 50);
  await t.pump(const Duration(milliseconds: 300));
  await t.tap(f);
  await t.pump();
}

Future<void> backHome(WidgetTester t) async {
  await t.tap(find.byKey(const Key('stop')));
  final home = await waitUntil(t, () => find.byKey(const Key('player-input')).evaluate().isNotEmpty ? true : null);
  expect(home, isTrue, reason: 'Stop did not return to the home screen');
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('real app: launch, Seeker, Hider, Calibration', (t) async {
    app.main();
    final launched = await waitUntil(
      t,
      () => find.byKey(const Key('player-input')).evaluate().isNotEmpty ? true : null,
    );
    expect(launched, isTrue, reason: 'home screen never appeared');
    report('home screen shown');

    // ---- Seeker
    await t.enterText(find.byKey(const Key('player-input')), '1');
    await t.pump();
    await tapKey(t, 'role-seeker');
    await tapKey(t, 'start');
    final seeker = await waitUntil(t, () {
      final p = problemText();
      if (p != null) return 'problem: $p';
      final s = textOfKey('scan-state');
      if (s == 'Scanning') return 'scanning';
      return null;
    });
    report('seeker: ${seeker ?? 'STUCK (still ${textOfKey('scan-state')})'}');
    expect(seeker, isNotNull, reason: 'Seeker neither started scanning nor showed a problem within 30 s');
    if (seeker == 'scanning') {
      // A Pulse must resolve (Tagged or Miss) after its 2 s listen and then
      // show the cooldown.
      await t.tap(find.byKey(const Key('pulse')));
      final result = await waitUntil(t, () {
        final title = textOfKey('pulse-title') ?? '';
        return title == 'Miss' || title.startsWith('Tagged') ? title : null;
      }, timeout: const Duration(seconds: 6));
      report('pulse: ${result ?? 'NO RESULT (title ${textOfKey('pulse-title')})'}, button ${textOfKey('pulse-label')}');
      expect(result, isNotNull, reason: 'Pulse never resolved');
    }
    await backHome(t);
    report('seeker stop ok');

    // ---- Hider
    await tapKey(t, 'role-hider');
    await tapKey(t, 'start');
    final hider = await waitUntil(t, () {
      final p = problemText();
      if (p != null) return 'problem: $p';
      final s = textOfKey('hider-status');
      if (s == 'Broadcasting') return 'broadcasting';
      if (s == 'Not broadcasting' && find.text('Try again').evaluate().isNotEmpty) return 'error: advertising failed';
      return null;
    });
    report('hider: ${hider ?? 'STUCK (still ${textOfKey('hider-status')})'}');
    expect(hider, isNotNull, reason: 'Hider neither broadcast nor showed a problem within 30 s');
    await backHome(t);
    report('hider stop ok');

    // ---- Calibration opens and closes
    await tapKey(t, 'calibrate');
    final cal = await waitUntil(
      t,
      () => find.byKey(const Key('record')).evaluate().isNotEmpty || problemText() != null ? true : null,
    );
    expect(cal, isTrue, reason: 'calibration screen did not open');
    report('calibration: ${problemText() == null ? 'opened' : 'opened with problem: ${problemText()}'}');
    await t.pageBack();
    await waitUntil(t, () => find.byKey(const Key('player-input')).evaluate().isNotEmpty ? true : null);
    report('done');
  });
}
