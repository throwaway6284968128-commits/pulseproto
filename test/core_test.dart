import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulseproto/core/advert.dart';
import 'package:pulseproto/core/calibration.dart';
import 'package:pulseproto/core/player_id.dart';
import 'package:pulseproto/core/pulse.dart';
import 'package:pulseproto/core/rssi_tracker.dart';
import 'package:pulseproto/core/scan_throttle.dart';
import 'package:pulseproto/core/stats.dart';

RawAdvert ad(String dev, int rssi, int at, {int? player, String? name, Map<int, Uint8List>? mfr}) => RawAdvert(
  deviceId: dev,
  rssi: rssi,
  atMs: at,
  name: name,
  services: player == null ? const [] : [uuidForPlayer(player)],
  manufacturerData: mfr ?? const {},
);

Uint8List overflow(List<int> setBits) {
  final b = Uint8List(17);
  b[0] = 1;
  for (final i in setBits) {
    b[1 + i ~/ 8] |= 1 << (i % 8);
  }
  return b;
}

Sighting s(int player, int rssi, int at) =>
    Sighting(player: player, rssi: rssi, atMs: at, deviceId: 'd$player', source: IdSource.uuid);

void main() {
  group('player id', () {
    test('round-trips every player number through UUID and name', () {
      for (var n = 1; n <= 99; n++) {
        expect(playerFromUuid(uuidForPlayer(n)), n);
        expect(playerFromUuid(uuidForPlayer(n).toUpperCase()), n);
        expect(playerFromName(localNameForPlayer(n)), n);
      }
      expect(uuidForPlayer(7), '4d47c0de-7075-6c73-6568-756e74000007');
      expect(localNameForPlayer(7), 'PH07');
    });

    test('UUIDs are valid 128-bit form and unique', () {
      final all = allPlayerUuids();
      expect(all.length, 99);
      expect(all.toSet().length, 99);
      final re = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$');
      expect(all.every(re.hasMatch), isTrue);
    });

    test('rejects other UUIDs, names and out-of-range numbers', () {
      expect(playerFromUuid('0000180f-0000-1000-8000-00805f9b34fb'), isNull);
      expect(playerFromUuid('${uuidBase}0000'), isNull);
      expect(playerFromUuid('${uuidBase}0100'), isNull);
      expect(playerFromUuid('${uuidBase}00a1'), isNull);
      expect(playerFromName('PH'), isNull);
      expect(playerFromName('PH100'), isNull);
      expect(playerFromName('Buds'), isNull);
      expect(playerFromName(null), isNull);
      expect(() => uuidForPlayer(0), throwsArgumentError);
      expect(() => uuidForPlayer(100), throwsArgumentError);
    });

    test('parses typed player numbers', () {
      expect(parsePlayerInput('7'), 7);
      expect(parsePlayerInput(' 07 '), 7);
      expect(parsePlayerInput('99'), 99);
      expect(parsePlayerInput('0'), isNull);
      expect(parsePlayerInput('00'), isNull);
      expect(parsePlayerInput('100'), isNull);
      expect(parsePlayerInput('-1'), isNull);
      expect(parsePlayerInput(''), isNull);
      expect(parsePlayerInput('ab'), isNull);
    });
  });

  group('stats', () {
    test('median and percentiles', () {
      expect(median([3, 1, 2]), 2);
      expect(median([4, 1, 2, 3]), 2.5);
      expect(median(<int>[]), isNull);
      expect(percentile([10, 20, 30, 40, 50], 10), closeTo(14, 1e-9));
      expect(percentile([10, 20, 30, 40, 50], 90), closeTo(46, 1e-9));
      expect(percentile([5], 90), 5);
      expect(mean([1, 2, 3]), 2);
    });
  });

  group('advert decoding', () {
    test('identifies by UUID, then name; ignores strangers', () {
      final dec = AdvertDecoder(OverflowLearner());
      final a = dec.decode(ad('A', -60, 0, player: 7)) as Sighting;
      expect(a.player, 7);
      expect(a.source, IdSource.uuid);
      final b = dec.decode(ad('B', -61, 0, name: 'PH12')) as Sighting;
      expect(b.player, 12);
      expect(b.source, IdSource.name);
      expect(dec.decode(ad('C', -50, 0, name: 'Buds')), isNull);
    });

    test('reads the phone model from Android scan response data', () {
      final dec = AdvertDecoder(OverflowLearner());
      final r = dec.decode(ad('A', -60, 0, player: 7, mfr: {testCompanyId: encodeModel('Google Pixel 7')})) as Sighting;
      expect(r.model, 'Google Pixel 7');
      expect(encodeModel('X' * 40).length, 24);
      expect(encodeModel('Pixel 7 Pro ✓').length, 12, reason: 'non-ASCII is dropped');
    });

    test('backgrounded iPhone: links overflow advert to the same device and learns its bits', () {
      final learner = OverflowLearner();
      final dec = AdvertDecoder(learner);
      dec.decode(ad('iphone-1', -60, 0, player: 12, name: 'PH12'));
      final bg = dec.decode(
        ad(
          'iphone-1',
          -66,
          5000,
          mfr: {
            appleCompanyId: overflow([3, 40, 77]),
          },
        ),
      ) as Sighting;
      expect(bg.player, 12);
      expect(bg.source, IdSource.overflow);
      expect(learner.patterns[12], isNotNull);
      // A second sighting from the same phone with one stray bit gone narrows the pattern.
      dec.decode(
        ad(
          'iphone-1',
          -66,
          6000,
          mfr: {
            appleCompanyId: overflow([3, 77]),
          },
        ),
      );
      expect(popCount(learner.patterns[12]!), 2);
      // After an address change, the learned bits still identify player 12.
      final other = dec.decode(
        ad(
          'iphone-NEW',
          -70,
          9000,
          mfr: {
            appleCompanyId: overflow([3, 77, 101]),
          },
        ),
      ) as Sighting;
      expect(other.player, 12);
    });

    test('unknown overflow adverts are reported, not attributed', () {
      final dec = AdvertDecoder(OverflowLearner());
      final r = dec.decode(
        ad(
          'X',
          -70,
          0,
          mfr: {
            appleCompanyId: overflow([5]),
          },
        ),
      );
      expect(r, isA<UnknownOverflow>());
      // Other Apple adverts (e.g. Continuity, type 0x10) are ignored entirely.
      final cont = Uint8List.fromList([0x10, 5, 1, 2, 3, 4, 5]);
      expect(dec.decode(ad('X', -70, 0, mfr: {appleCompanyId: cont})), isNull);
    });

    test('on Android, non-overflow adverts from a known phone are not attributed', () {
      final dec = AdvertDecoder(OverflowLearner());
      dec.decode(ad('iphone-1', -60, 0, player: 12));
      expect(
        dec.decode(
          ad(
            'iphone-1',
            -60,
            100,
            mfr: {
              appleCompanyId: Uint8List.fromList([0x10, 1, 2]),
            },
          ),
        ),
        isNull,
      );
    });

    test('on iPhone, unlabeled adverts from a known device are attributed', () {
      final dec = AdvertDecoder(OverflowLearner(), trustUnlabeledKnownDevices: true);
      dec.decode(ad('peripheral-uuid', -60, 0, player: 12, name: 'PH12'));
      final r = dec.decode(ad('peripheral-uuid', -64, 1000)) as Sighting;
      expect(r.player, 12);
      expect(dec.decode(ad('never-seen', -64, 1000)), isNull);
      // ...but not after the identity window has expired.
      expect(dec.decode(ad('peripheral-uuid', -64, 30 * 60 * 1000)), isNull);
    });

    test('an advert listing several of our UUIDs (iPhone overflow hash collision) is never guessed', () {
      final dec = AdvertDecoder(OverflowLearner(), trustUnlabeledKnownDevices: true);
      RawAdvert multi(String dev, int at) =>
          RawAdvert(deviceId: dev, rssi: -60, atMs: at, services: [uuidForPlayer(12), uuidForPlayer(40)]);
      expect(dec.decode(multi('unknown-phone', 0)), isNull);
      // Once the phone was seen on screen as 12, the ambiguous advert is 12.
      dec.decode(ad('phone-12', -60, 0, player: 12, name: 'PH12'));
      final r = dec.decode(multi('phone-12', 1000)) as Sighting;
      expect(r.player, 12);
      expect(r.source, IdSource.overflow);
    });

    test('ambiguous learned patterns do not attribute', () {
      final l = OverflowLearner(
        initial: {
          1: overflow([3]).sublist(1),
          2: overflow([9]).sublist(1),
        },
      );
      expect(l.match(overflow([3, 9]).sublist(1)), isNull, reason: 'both match with 1 bit: tie');
      expect(l.match(overflow([3]).sublist(1)), 1);
      final json = l.toJson();
      expect(OverflowLearner.fromJson(json).keys, containsAll([1, 2]));
    });
  });

  group('rssi tracker', () {
    test('smooths with a median and ranks strongest first', () {
      final t = RssiTracker();
      for (var i = 0; i < 10; i++) {
        t.add(s(7, i == 5 ? -40 : -70, i * 100)); // one spike
        t.add(s(9, -65, i * 100));
      }
      expect(t.tracks[7]!.smoothed(1000, 2000), -70);
      expect(t.ranked(1000, 2000).map((e) => e.player).toList(), [9, 7]);
      expect(t.tracks[7]!.rate(1000, 1000), closeTo(10, 0.01));
    });

    test('drops old readings and forgotten players', () {
      final t = RssiTracker(keepMs: 5000);
      t.add(s(7, -60, 0));
      t.add(s(7, -61, 4000));
      t.prune(6000);
      expect(t.tracks[7]!.samples.length, 1);
      t.prune(20000);
      expect(t.tracks, isEmpty);
    });

    test('keeps readings ordered when timestamps arrive out of order', () {
      final t = RssiTracker();
      t.add(s(7, -60, 1000));
      t.add(s(7, -61, 900));
      expect(t.tracks[7]!.samples.map((e) => e.atMs).toList(), [1000, 1000]);
    });
  });

  group('pulse', () {
    RssiTracker trackerWith(Map<int, List<int>> readings, {int start = 0, int step = 100}) {
      final t = RssiTracker();
      readings.forEach((p, rs) {
        for (var i = 0; i < rs.length; i++) {
          t.add(s(p, rs[i], start + i * step));
        }
      });
      return t;
    }

    test('tags the strongest player above the threshold', () {
      final t = trackerWith({
        7: [-70, -71, -69],
        9: [-60, -62, -61],
        11: [-90, -91, -89],
      });
      final r = evaluatePulse(tracker: t, startMs: 0, endMs: 2000, settings: const PulseSettings(thresholdDbm: -75));
      expect(r.tagged, 9);
      expect(r.candidates.map((c) => c.player).toList(), [9, 7, 11]);
      expect(r.runnerUp!.player, 7);
      expect(r.closeCall(), isFalse);
    });

    test('misses when nobody is above the threshold, and names the strongest', () {
      final t = trackerWith({
        7: [-80, -82],
        11: [-90, -91],
      });
      final r = evaluatePulse(tracker: t, startMs: 0, endMs: 2000, settings: const PulseSettings(thresholdDbm: -75));
      expect(r.isMiss, isTrue);
      expect(r.strongestHeard!.player, 7);
    });

    test('a single lucky reading cannot tag (minimum readings)', () {
      final t = trackerWith({
        7: [-60],
      });
      final r = evaluatePulse(tracker: t, startMs: 0, endMs: 2000, settings: const PulseSettings(minSamples: 2));
      expect(r.isMiss, isTrue);
      final r1 = evaluatePulse(tracker: t, startMs: 0, endMs: 2000, settings: const PulseSettings(minSamples: 1));
      expect(r1.tagged, 7);
    });

    test('only readings inside the window count', () {
      final t = trackerWith(
        {
          7: [-50, -50, -50, -50, -50],
        },
        start: 0,
        step: 100,
      ); // 0..400 ms
      final r = evaluatePulse(tracker: t, startMs: 1000, endMs: 3000, settings: const PulseSettings());
      expect(r.candidates, isEmpty);
      expect(r.isMiss, isTrue);
    });

    test('skips already-tagged players and falls through to the next', () {
      final t = trackerWith({
        7: [-60, -60],
        9: [-70, -70],
      });
      final r = evaluatePulse(
        tracker: t,
        startMs: 0,
        endMs: 2000,
        settings: const PulseSettings(thresholdDbm: -75),
        tagged: {7},
      );
      expect(r.tagged, 9);
      final r2 = evaluatePulse(
        tracker: t,
        startMs: 0,
        endMs: 2000,
        settings: const PulseSettings(thresholdDbm: -75, skipTagged: false),
        tagged: {7},
      );
      expect(r2.tagged, 7);
    });

    test('flags close calls and breaks exact ties deterministically', () {
      final t = trackerWith({
        7: [-70, -70],
        9: [-71, -71],
      });
      final r = evaluatePulse(tracker: t, startMs: 0, endMs: 2000, settings: const PulseSettings());
      expect(r.tagged, 7);
      expect(r.closeCall(), isTrue);
      final tie = trackerWith({
        12: [-70, -70, -70],
        4: [-70, -70],
      });
      final rt = evaluatePulse(tracker: tie, startMs: 0, endMs: 2000, settings: const PulseSettings());
      expect(rt.tagged, 12, reason: 'equal median: more readings wins');
      final tie2 = trackerWith({
        12: [-70, -70],
        4: [-70, -70],
      });
      expect(evaluatePulse(tracker: tie2, startMs: 0, endMs: 2000, settings: const PulseSettings()).tagged, 4);
    });

    test('threshold is inclusive', () {
      final t = trackerWith({
        7: [-75, -75],
      });
      expect(
        evaluatePulse(tracker: t, startMs: 0, endMs: 2000, settings: const PulseSettings(thresholdDbm: -75)).tagged,
        7,
      );
    });
  });

  group('calibration', () {
    CalRun run(String id, double d, int start, {String holding = 'hand', String model = 'Pixel 7'}) => CalRun(
      runId: id,
      startMs: start,
      endMs: start + 10000,
      seekerPlayer: 1,
      seekerModel: 'Galaxy A54',
      seekerOs: 'Android 14 (SDK 34)',
      targetPlayer: 7,
      hiderModel: model,
      distanceM: d,
      holding: holding,
      place: 'outdoor',
      hiderState: 'on screen',
    );

    CalibrationLog logWith(Map<double, int> rssiAtDistance) {
      final log = CalibrationLog();
      var start = 1700000000000;
      rssiAtDistance.forEach((d, rssi) {
        final r = run('r$d', d, start);
        log.addRun(r, [
          for (var i = 0; i < 100; i++) CalReading(r.runId, start + i * 100, rssi + (i % 3) - 1, 'dev', 'uuid'),
        ]);
        start += 20000;
      });
      return log;
    }

    test('summaries per run', () {
      final log = logWith({1: -55, 10: -85});
      final sum = log.summarise(log.runs.first);
      expect(sum.count, 100);
      expect(sum.median, -55);
      expect(sum.perSecond, closeTo(10, 0.01));
    });

    test('threshold analysis finds a threshold that separates near from far', () {
      final log = logWith({1: -55, 3: -63, 5: -70, 8: -82, 10: -86});
      final a = log.analyse();
      expect(a.best, isNotNull);
      expect(a.best!.hitRate, 1.0);
      expect(a.best!.falseRate, 0.0);
      expect(a.best!.threshold, inInclusiveRange(-81, -70));
      // Every threshold from -81 to -70 separates perfectly; the middle of that
      // band leaves the most margin (12 values: index 6 = -75).
      expect(a.best!.threshold, -75);
      expect(a.best!.nearWindows, 15); // 3 runs x 5 windows of 2 s
      expect(a.best!.farWindows, 10);
    });

    test('analysis needs both near and far runs; undetected runs count as misses', () {
      final near = logWith({3: -63});
      expect(near.analyse().best, isNull);
      expect(near.analyse().rows.first.nearWindows, 5);
      final log = logWith({3: -63, 10: -86});
      log.addRun(run('silent', 5, 1800000000000), const []); // never heard at 5 m
      final a = log.analyse();
      expect(a.best!.hitRate, closeTo(5 / 10, 1e-9));
    });

    test('filters runs by condition', () {
      final log = CalibrationLog();
      log.addRun(run('a', 1, 0, holding: 'hand'), const []);
      log.addRun(run('b', 1, 0, holding: 'pocket'), const []);
      expect(log.filtered(holding: 'pocket').map((r) => r.runId), ['b']);
      expect(log.filtered().length, 2);
    });

    test('CSV has a header, one row per reading, and a row for undetected runs', () {
      final log = logWith({3: -63});
      log.addRun(run('silent', 8, 1800000000000, model: 'iPhone 13, "mini"'), const []);
      final lines = log.toCsv().trim().split('\n');
      expect(lines.first, CalibrationLog.csvHeader.join(','));
      expect(lines.length, 1 + 100 + 1);
      expect(
        lines[1],
        startsWith(
          'r3.0,2023-11-14T22:13:20.000Z,0,01,Galaxy A54,Android 14 (SDK 34),07,Pixel 7,3,hand,outdoor,on screen,,',
        ),
      );
      expect(lines.last, contains('"iPhone 13, ""mini"""'));
      expect(lines.last, endsWith(',,,not detected'));
      final summary = log.summaryCsv().trim().split('\n');
      expect(summary.length, 3);
      expect(summary[1], contains(',100,10.0,-63.0,'));
    });

    test('csvField escapes quotes, commas, newlines and formula starts', () {
      expect(csvField('plain'), 'plain');
      expect(csvField('a,b'), '"a,b"');
      expect(csvField('say "hi"'), '"say ""hi"""');
      expect(csvField('line\nbreak'), '"line\nbreak"');
      expect(csvField('=SUM(A1)'), "'=SUM(A1)");
      expect(csvField('-63'), '-63', reason: 'negative numbers stay numbers');
      expect(csvField('-x'), "'-x");
    });

    test('runs survive a JSON round trip', () {
      final r = run('x', 5, 123);
      final back = CalRun.fromJson(r.toJson());
      expect(back.toJson(), r.toJson());
      const reading = CalReading('x', 5, -70, 'dev', 'uuid');
      expect(CalReading.fromJson(reading.toJson()).toJson(), reading.toJson());
    });
  });

  group('scan throttle', () {
    test('allows 4 scan starts per 30 s, then waits for the oldest to expire', () {
      final t = ScanThrottle();
      for (var i = 0; i < 4; i++) {
        expect(t.delayBeforeStart(i * 1000), 0);
        t.recordStart(i * 1000);
      }
      expect(t.delayBeforeStart(5000), 30000 - 5000 + 250);
      // After waiting, the start is allowed.
      expect(t.delayBeforeStart(30250), 0);
      t.recordStart(30250);
      expect(t.delayBeforeStart(30300), 31000 - 30300 + 250);
    });
  });
}
