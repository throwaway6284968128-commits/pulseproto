import 'package:flutter_test/flutter_test.dart';
import 'package:pulseproto/app/seeker_controller.dart';
import 'package:pulseproto/ble/sim_backend.dart';

import 'widget_test.dart' as w;

void main() {
  testWidgets('calibration records only the target, only during the run, and saves it', (t) async {
    final h = await w.harness(hiders: [SimHider(7, 'dev7', distanceM: 2), SimHider(9, 'dev9', distanceM: 2)]);
    final ctl = SeekerController(h.services, 1);
    await ctl.start();
    await t.pump(const Duration(seconds: 1));
    expect(ctl.scanState, ScanState.scanning);

    ctl.startRecording(
      targetPlayer: 7,
      distanceM: 8,
      holding: 'pocket',
      place: 'indoor',
      hiderState: 'locked',
      hiderModel: '',
      seconds: 10,
    );
    // The simulation moves player 7 to the chosen distance while recording.
    expect(h.sim.pinned[7], 8);
    await t.pump(const Duration(seconds: 12));
    expect(ctl.isRecording, isFalse);
    expect(h.sim.pinned, isEmpty);

    final run = ctl.calLog.runs.single;
    final rs = ctl.calLog.readingsFor(run.runId);
    expect(rs, isNotEmpty);
    expect(rs.every((r) => r.deviceId == 'dev7'), isTrue, reason: 'player 9 must not be recorded');
    expect(rs.every((r) => r.atMs >= run.startMs && r.atMs <= run.endMs), isTrue);
    expect(run.endMs - run.startMs, 10000);
    expect(run.hiderModel, 'Sim Pixel 7', reason: 'filled from the Android scan response');
    expect(run.seekerModel, 'Test Phone');
    expect(ctl.lastSaved, same(run));
    expect(h.store.saves, 1);

    // Pulse is refused while not scanning.
    await ctl.stop();
    expect(ctl.pulse(), isFalse);
    ctl.dispose();
  });

  testWidgets('stopping a recording early keeps what was recorded; discard keeps nothing', (t) async {
    final h = await w.harness(hiders: [SimHider(7, 'dev7', distanceM: 2)]);
    final ctl = SeekerController(h.services, 1);
    await ctl.start();
    ctl.startRecording(
      targetPlayer: 7,
      distanceM: 1,
      holding: 'hand',
      place: 'outdoor',
      hiderState: 'on screen',
      hiderModel: 'X',
      seconds: 30,
    );
    await t.pump(const Duration(seconds: 3));
    await ctl.finishRecording();
    final run = ctl.calLog.runs.single;
    expect(run.endMs - run.startMs, inInclusiveRange(2900, 3100));
    expect(run.hiderModel, 'X', reason: 'a typed model is not overwritten');

    ctl.startRecording(
      targetPlayer: 7,
      distanceM: 3,
      holding: 'hand',
      place: 'outdoor',
      hiderState: 'on screen',
      hiderModel: '',
      seconds: 30,
    );
    await t.pump(const Duration(seconds: 2));
    await ctl.finishRecording(discard: true);
    expect(ctl.calLog.runs, hasLength(1));
    await ctl.stop();
    ctl.dispose();
  });
}
