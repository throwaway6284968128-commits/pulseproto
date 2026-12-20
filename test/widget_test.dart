import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulseproto/ble/ble_backend.dart';
import 'package:pulseproto/ble/sim_backend.dart';
import 'package:pulseproto/core/advert.dart';
import 'package:pulseproto/core/calibration.dart';
import 'package:pulseproto/main.dart';
import 'package:pulseproto/services/app_services.dart';
import 'package:shared_preferences/shared_preferences.dart';

class Harness {
  final AppServices services;
  final SimBackend sim;
  final MemoryCalibrationStore store;
  final RecordingExporter exporter;
  final List<bool> wakelock;
  Harness(this.services, this.sim, this.store, this.exporter, this.wakelock);
}

/// Phone-sized test surface (360 x 780 logical pixels, like a mid-range Android).
void phoneSize(WidgetTester t) {
  t.view.physicalSize = const Size(1080, 2340);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
}

/// Scrolls the screen's list until [f] is built and visible.
Future<void> reveal(WidgetTester t, Finder f) async {
  if (f.evaluate().isEmpty) {
    // The front screen's main list is the last ListView in the tree (text
    // fields have their own Scrollables, so don't just take the last one).
    final list = find.descendant(of: find.byType(ListView).last, matching: find.byType(Scrollable)).first;
    try {
      await t.scrollUntilVisible(f, 150, scrollable: list, maxScrolls: 60);
    } on StateError {
      await t.scrollUntilVisible(f, -150, scrollable: list, maxScrolls: 60);
    }
  }
  await t.ensureVisible(f);
  // Let any scroll momentum finish (pumpAndSettle would spin forever on
  // screens with periodic timers).
  for (var i = 0; i < 10; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> tapKey(WidgetTester t, String key) async {
  await reveal(t, find.byKey(Key(key)));
  await t.tap(find.byKey(Key(key)));
}

Future<Harness> harness({List<SimHider>? hiders, Map<String, Object> prefs = const {}, BleBackend? backend}) async {
  SharedPreferences.setMockInitialValues(prefs);
  final p = await SharedPreferences.getInstance();
  final sim = SimBackend(hiders: hiders, seed: 1);
  final store = MemoryCalibrationStore();
  final exporter = RecordingExporter();
  final wake = <bool>[];
  final services = AppServices(
    backend: backend ?? sim,
    settings: SettingsStore(p),
    device: const DeviceDescription('Test Phone', 'Android 14 (SDK 34)'),
    calStore: store,
    exporter: exporter,
    setWakelock: (on) async => wake.add(on),
  );
  return Harness(services, sim, store, exporter, wake);
}

/// Hiders at fixed distances (no wandering): 7 at 1 m, 9 at 3 m, 23 at 12 m.
List<SimHider> fixedHiders() => [
  SimHider(7, 'dev7', distanceM: 1),
  SimHider(9, 'dev9', iphone: true, distanceM: 3),
  SimHider(23, 'dev23', distanceM: 12),
];

Future<void> pin(Harness h) async {
  for (final x in h.sim.hiders) {
    h.sim.pinned[x.player] = x.distanceM;
  }
}

String textOf(WidgetTester t, Key k) => (t.widget(find.byKey(k)) as Text).data!;

Future<void> startAs(WidgetTester t, Harness h, String role, {String number = '1'}) async {
  await t.pumpWidget(PulseProtoApp(services: h.services));
  await reveal(t, find.byKey(const Key('player-input')));
  await t.enterText(find.byKey(const Key('player-input')), number);
  await t.pump();
  await tapKey(t, 'role-$role');
  await t.pump();
  await tapKey(t, 'start');
  await t.pumpAndSettle(const Duration(milliseconds: 100));
}

void main() {
  testWidgets('home validates the player number', (t) async {
    phoneSize(t);
    final h = await harness();
    await t.pumpWidget(PulseProtoApp(services: h.services));
    expect(find.textContaining('Demo mode'), findsOneWidget);
    await tapKey(t, 'start');
    await t.pump();
    expect(find.text('Enter a player number from 1 to 99.'), findsOneWidget);
    await t.enterText(find.byKey(const Key('player-input')), '00');
    await t.pump();
    await tapKey(t, 'start');
    await t.pump();
    expect(find.text('Enter a player number from 1 to 99.'), findsOneWidget);
  });

  testWidgets('number keyboard closes after two digits (iPhone number pads have no Done key)', (t) async {
    phoneSize(t);
    final h = await harness();
    await t.pumpWidget(PulseProtoApp(services: h.services));
    final field = find.byKey(const Key('player-input'));
    await t.tap(field);
    await t.pump();
    EditableTextState edit() =>
        t.state<EditableTextState>(find.descendant(of: field, matching: find.byType(EditableText)));
    expect(edit().widget.focusNode.hasFocus, isTrue);
    await t.enterText(field, '0');
    await t.pump();
    expect(edit().widget.focusNode.hasFocus, isTrue, reason: 'one digit: keep typing');
    await t.enterText(field, '07');
    await t.pump();
    expect(edit().widget.focusNode.hasFocus, isFalse, reason: 'two digits: keyboard closes');
  });

  testWidgets('remembers the player number and role', (t) async {
    phoneSize(t);
    final h = await harness(prefs: {'player': 7, 'role': 'hider'});
    await t.pumpWidget(PulseProtoApp(services: h.services));
    expect(find.text('07'), findsOneWidget);
    await reveal(t, find.byKey(const Key('start')));
    expect(find.text('Start broadcasting'), findsOneWidget);
  });

  testWidgets('Seeker lists nearby players strongest first with smoothed signal', (t) async {
    phoneSize(t);
    final h = await harness(hiders: fixedHiders());
    await pin(h);
    await startAs(t, h, 'seeker', number: '3');
    expect(find.text('Seeker 03'), findsOneWidget);
    await t.pump(const Duration(seconds: 3));
    expect(textOf(t, const Key('scan-state')), 'Scanning');
    final rows = find.byWidgetPredicate(
      (w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('player-'),
    );
    final order = t.widgetList(rows).map((w) => (w.key! as ValueKey<String>).value).toList();
    expect(order, ['player-7', 'player-9', 'player-23']);
    // Player 7 at 1 m is above the default -75 dBm threshold; 23 at 12 m is not.
    expect(find.descendant(of: find.byKey(const Key('player-7')), matching: find.text('in range')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('player-23')), matching: find.text('in range')), findsNothing);
    expect(h.wakelock.last, isTrue);
    // Leave: scanning stops and the wakelock is released.
    await t.tap(find.byKey(const Key('stop')));
    await t.pumpAndSettle();
    expect(h.sim.isScanning, isFalse);
    expect(h.wakelock.last, isFalse);
    expect(find.byKey(const Key('start')), findsOneWidget);
  });

  testWidgets('Pulse: listens 2 s, tags strongest, 5 s cooldown, skips tagged, then misses', (t) async {
    phoneSize(t);
    final h = await harness(hiders: fixedHiders());
    await pin(h);
    await startAs(t, h, 'seeker');
    await t.pump(const Duration(seconds: 2));
    expect(textOf(t, const Key('pulse-label')), 'PULSE');

    await t.tap(find.byKey(const Key('pulse')));
    await t.pump();
    expect(textOf(t, const Key('pulse-title')), 'Listening…');
    expect(textOf(t, const Key('pulse-label')), '5.0 s');

    await t.pump(const Duration(milliseconds: 1000));
    expect(textOf(t, const Key('pulse-title')), 'Listening…');
    await t.pump(const Duration(milliseconds: 1050));
    expect(textOf(t, const Key('pulse-title')), 'Tagged 07!');

    // Still cooling down: tapping does nothing.
    await t.pump(const Duration(milliseconds: 1000));
    expect(textOf(t, const Key('pulse-label')), endsWith(' s'));
    await t.tap(find.byKey(const Key('pulse')), warnIfMissed: false);
    await t.pump();
    expect(textOf(t, const Key('pulse-title')), 'Tagged 07!');

    // Ready again after 5 s from the tap.
    await t.pump(const Duration(milliseconds: 2000));
    expect(textOf(t, const Key('pulse-label')), 'PULSE');

    // Second Pulse skips the already-tagged 07 and gets 09 (3 m).
    await t.tap(find.byKey(const Key('pulse')));
    await t.pump(const Duration(milliseconds: 2100));
    expect(textOf(t, const Key('pulse-title')), 'Tagged 09!');
    await t.pump(const Duration(seconds: 3));

    // Third Pulse: only 23 at 12 m is left; that is a miss.
    await t.tap(find.byKey(const Key('pulse')));
    await t.pump(const Duration(milliseconds: 2100));
    expect(textOf(t, const Key('pulse-title')), 'Miss');
    expect(textOf(t, const Key('pulse-sub')), contains('Strongest: 23'));
    expect(find.textContaining('Tagged so far: 07, 09'), findsOneWidget);

    // Reset clears tags so 07 can be tagged again.
    await t.tap(find.byKey(const Key('reset-tags')));
    await t.pump(const Duration(seconds: 3));
    await t.tap(find.byKey(const Key('pulse')));
    await t.pump(const Duration(milliseconds: 2100));
    expect(textOf(t, const Key('pulse-title')), 'Tagged 07!');
    await t.tap(find.byKey(const Key('stop')));
    await t.pumpAndSettle();
  });

  testWidgets('threshold control changes who counts as in range and is saved', (t) async {
    phoneSize(t);
    final h = await harness(hiders: fixedHiders());
    await pin(h);
    await startAs(t, h, 'seeker');
    await t.pump(const Duration(seconds: 2));
    expect(textOf(t, const Key('threshold-value')), '-75 dBm');
    // Raise to -45: nobody at 1 m (about -59 dBm) qualifies any more.
    for (var i = 0; i < 30; i++) {
      await t.tap(find.byKey(const Key('thr-plus')));
    }
    await t.pump(const Duration(seconds: 1));
    expect(textOf(t, const Key('threshold-value')), '-45 dBm');
    expect(find.text('in range'), findsNothing);
    expect(h.services.settings.pulse.thresholdDbm, -45);
    await t.tap(find.byKey(const Key('pulse')));
    await t.pump(const Duration(milliseconds: 2100));
    expect(textOf(t, const Key('pulse-title')), 'Miss');
    await t.tap(find.byKey(const Key('stop')));
    await t.pumpAndSettle();
  });

  testWidgets('Pulse settings sheet changes listening time', (t) async {
    phoneSize(t);
    final h = await harness(hiders: fixedHiders());
    await startAs(t, h, 'seeker');
    await t.tap(find.byKey(const Key('open-settings')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('window-1 s')));
    await t.pump();
    await t.tap(find.byKey(const Key('min-3')));
    await t.pump();
    expect(h.services.settings.pulse.windowMs, 1000);
    expect(h.services.settings.pulse.minSamples, 3);
    await t.tapAt(const Offset(10, 10)); // close the sheet
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('stop')));
    await t.pumpAndSettle();
  });

  testWidgets('Hider broadcasts, logs events, toggles screen-on, stops', (t) async {
    phoneSize(t);
    final h = await harness();
    await startAs(t, h, 'hider', number: '7');
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Hider 07'), findsOneWidget);
    expect(textOf(t, const Key('hider-status')), 'Broadcasting');
    expect(h.sim.currentAdvertisingStatus, AdvertisingStatus.advertising);
    expect(h.wakelock.last, isTrue);
    await t.pump(const Duration(seconds: 65));
    expect(find.text('On air for 1:05'), findsOneWidget);
    await reveal(t, find.text('Broadcasting started'));
    expect(find.text('Broadcasting started'), findsOneWidget);

    await tapKey(t, 'keep-screen-on');
    await t.pump();
    expect(h.wakelock.last, isFalse);
    expect(h.services.settings.keepScreenOn, isFalse);

    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await t.pump();
    await reveal(t, find.text('App went to background (or screen locked)'));
    expect(find.text('App went to background (or screen locked)'), findsOneWidget);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump();
    await reveal(t, find.text('App back on screen'));
    expect(find.text('App back on screen'), findsOneWidget);

    await t.tap(find.byKey(const Key('stop')));
    await t.pumpAndSettle();
    expect(h.sim.currentAdvertisingStatus, AdvertisingStatus.idle);
    expect(find.byKey(const Key('start')), findsOneWidget);
  });

  testWidgets('shows a fixable problem when Bluetooth is not ready, and retries', (t) async {
    phoneSize(t);
    final h = await harness();
    final flaky = _FlakyBackend(h.sim);
    final h2 = await harness(backend: flaky);
    await startAs(t, h2, 'seeker');
    expect(find.text('Bluetooth isn’t ready'), findsOneWidget);
    expect(find.text('Open Settings'), findsOneWidget);
    expect(textOf(t, const Key('pulse-label')), 'OFF');
    await t.tap(find.text('Open Settings'));
    expect(flaky.settingsOpened, 1);
    flaky.fail = false;
    await t.tap(find.text('Try again'));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Bluetooth isn’t ready'), findsNothing);
    expect(textOf(t, const Key('scan-state')), 'Scanning');
    await t.tap(find.byKey(const Key('stop')));
    await t.pumpAndSettle();
  });

  testWidgets('Calibration: record near and far, analyse, apply threshold, export CSV', (t) async {
    phoneSize(t);
    final h = await harness(hiders: [SimHider(7, 'dev7', distanceM: 6)]);
    await t.pumpWidget(PulseProtoApp(services: h.services));
    await t.enterText(find.byKey(const Key('player-input')), '1');
    await t.pump();
    await tapKey(t, 'calibrate');
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text('Calibration'), findsOneWidget);

    // Missing player number is caught.
    await tapKey(t, 'record');
    await t.pump();
    expect(find.byKey(const Key('target-error')), findsOneWidget);

    await t.pump(const Duration(seconds: 2));
    await tapKey(t, 'seen-7');
    await t.pump();
    // Android Hiders send their model; picking the player fills it in.
    expect(find.text('Sim Pixel 7'), findsOneWidget);

    Future<void> recordAt(String dist) async {
      await tapKey(t, 'dist-$dist');
      await tapKey(t, 'secs-10 s');
      await t.pump();
      await tapKey(t, 'record');
      await t.pump(const Duration(seconds: 5));
      expect(find.byKey(const Key('rec-count')), findsOneWidget);
      await t.pump(const Duration(seconds: 6));
      expect(find.byKey(const Key('saved-note')), findsOneWidget);
    }

    await recordAt('1 m');
    await reveal(t, find.byKey(const Key('analysis-empty')));
    expect(find.byKey(const Key('analysis-empty')), findsOneWidget);
    await recordAt('3 m');
    await recordAt('10 m');
    expect(h.store.saves, 3);
    expect(h.services.settings.hiderModels[7], 'Sim Pixel 7');

    expect(h.store.saved.runs, hasLength(3));

    await reveal(t, find.byKey(const Key('best-threshold')));
    final bestText = textOf(t, const Key('best-threshold'));
    final best = int.parse(RegExp(r'-\d+').firstMatch(bestText)!.group(0)!);
    // 3 m reads about -69 dBm and 10 m about -81 dBm in the simulation.
    expect(best, inInclusiveRange(-80, -68));

    if (best != -75) {
      await tapKey(t, 'use-best');
      await t.pump();
      expect(h.services.settings.pulse.thresholdDbm, best);
    }

    await tapKey(t, 'export');
    await t.pump();
    expect(h.exporter.exported, hasLength(1));
    final files = h.exporter.exported.single;
    expect(files.keys.first, startsWith('pulse_calibration_'));
    final raw = files.values.first.trim().split('\n');
    expect(raw.first, CalibrationLog.csvHeader.join(','));
    expect(raw.length, greaterThan(100));
    expect(raw[1], contains(',Test Phone,Android 14 (SDK 34),07,Sim Pixel 7,1,hand,outdoor,on screen,'));
    expect(raw.where((l) => l.contains(',10,hand,')).length, greaterThan(20));
    final summary = files.values.last.trim().split('\n');
    expect(summary.length, 4);

    // Delete one run, then everything (with confirmation).
    final firstDelete = find.byWidgetPredicate(
      (w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('delete-'),
    );
    expect(firstDelete, findsNWidgets(3));
    await reveal(t, firstDelete.first);
    await t.tap(firstDelete.first);
    await t.pump();
    expect(firstDelete, findsNWidgets(2));
    await tapKey(t, 'clear-log');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('confirm-clear')));
    await t.pumpAndSettle();
    expect(firstDelete, findsNothing);
    expect(find.text('No runs yet.'), findsOneWidget);

    await t.pageBack();
    await t.pumpAndSettle();
  });

  testWidgets('Calibration: an undetected Hider is recorded as such, discard drops a run', (t) async {
    phoneSize(t);
    final h = await harness(hiders: [SimHider(7, 'dev7', distanceM: 2)]);
    await t.pumpWidget(PulseProtoApp(services: h.services));
    await t.enterText(find.byKey(const Key('player-input')), '1');
    await t.pump();
    await tapKey(t, 'calibrate');
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    await t.enterText(find.byKey(const Key('target-input')), '42'); // nobody is 42
    await t.pump();
    await tapKey(t, 'record');
    await t.pump(const Duration(seconds: 4));
    expect(find.textContaining('Nothing heard from 42 yet'), findsOneWidget);
    await t.tap(find.byKey(const Key('finish-early')));
    await t.pump();
    expect(find.textContaining('42 at 5 m, not detected'), findsOneWidget);
    await reveal(t, find.textContaining('Player 42: not detected'));

    await tapKey(t, 'record');
    await t.pump(const Duration(seconds: 2));
    await t.tap(find.byKey(const Key('discard')));
    await t.pump();
    await reveal(t, find.textContaining('Runs on this phone (1)'));
    expect(find.textContaining('Runs on this phone (1)'), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
  });

  testWidgets('a backgrounded iPhone Hider stays identified after it was seen on screen', (t) async {
    phoneSize(t);
    final iphone = SimHider(12, 'ios-12', iphone: true, distanceM: 2);
    final h = await harness(hiders: [iphone]);
    await pin(h);
    await startAs(t, h, 'seeker');
    await t.pump(const Duration(seconds: 2));
    expect(find.byKey(const Key('player-12')), findsOneWidget);
    iphone.background = true;
    await t.pump(const Duration(seconds: 6));
    expect(find.descendant(of: find.byKey(const Key('player-12')), matching: find.text('iPhone bg')), findsOneWidget);
    expect(find.textContaining('Lost'), findsNothing);
    await t.tap(find.byKey(const Key('stop')));
    await t.pumpAndSettle();
  });

  testWidgets('Pulse button has screen-reader labels for each state', (t) async {
    phoneSize(t);
    final handle = t.ensureSemantics();
    final h = await harness(hiders: fixedHiders());
    await pin(h);
    await startAs(t, h, 'seeker');
    await t.pump(const Duration(seconds: 1));
    expect(find.bySemanticsLabel('Pulse'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Pulse'));
    await t.pump(const Duration(milliseconds: 2100));
    expect(find.bySemanticsLabel(RegExp(r'^Pulse, cooling down \d seconds$')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Tagged 07!')), findsOneWidget);
    await t.pump(const Duration(seconds: 3));
    expect(find.bySemanticsLabel('Pulse'), findsOneWidget);
    await t.tap(find.byKey(const Key('stop')));
    await t.pumpAndSettle();
    handle.dispose();
  });

  testWidgets('dark theme renders the Seeker screen', (t) async {
    phoneSize(t);
    t.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
    final h = await harness(hiders: fixedHiders());
    await startAs(t, h, 'seeker');
    await t.pump(const Duration(seconds: 2));
    expect(t.takeException(), isNull);
    await t.tap(find.byKey(const Key('stop')));
    await t.pumpAndSettle();
  });
}

/// Fails `prepare` until [fail] is cleared, like a phone with permission denied.
class _FlakyBackend implements BleBackend {
  final SimBackend inner;
  bool fail = true;
  int settingsOpened = 0;
  _FlakyBackend(this.inner);

  @override
  Future<BleProblem?> prepare({required bool scan, required bool advertise}) async =>
      fail ? const BleProblem('Allow Nearby devices for this app in Settings.', openSettings: true) : null;
  @override
  Future<void> openAppSettings() async => settingsOpened++;
  @override
  bool get isSimulated => true;
  @override
  Stream<RawAdvert> get adverts => inner.adverts;
  @override
  Stream<AdvertisingStatus> get advertisingStatus => inner.advertisingStatus;
  @override
  AdvertisingStatus get currentAdvertisingStatus => inner.currentAdvertisingStatus;
  @override
  String? get lastAdvertisingError => inner.lastAdvertisingError;
  @override
  Future<void> startScan() => inner.startScan();
  @override
  Future<void> stopScan() => inner.stopScan();
  @override
  bool get isScanning => inner.isScanning;
  @override
  Future<void> startAdvertising(int player, {String? model}) => inner.startAdvertising(player, model: model);
  @override
  Future<void> stopAdvertising() => inner.stopAdvertising();
  @override
  String describeAdvert(int player) => inner.describeAdvert(player);
  @override
  void dispose() => inner.dispose();
}
