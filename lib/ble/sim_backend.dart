import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:clock/clock.dart';

import '../core/advert.dart';
import '../core/player_id.dart';
import 'ble_backend.dart';

/// A pretend Hider for demo mode.
class SimHider {
  final int player;
  final String deviceId;
  final bool iphone;

  /// Simulates a backgrounded iPhone: only Apple overflow adverts.
  bool background;
  double distanceM;
  double _velocity = 0;

  SimHider(this.player, this.deviceId, {this.iphone = false, this.background = false, this.distanceM = 6});
}

/// Simulated Bluetooth. Hiders wander between 0.5 m and 16 m from the phone
/// and their signal follows a log-distance path-loss model with noise:
///
///   rssi = -59 - 10 * 2.2 * log10(d) + noise(sd 4 dB) - occasional body dip
///
/// That is roughly what two phones in the open measure, so the screens, the
/// Pulse logic and the calibration report behave as they would in a field
/// test. It is not a substitute for real phones.
class SimBackend with BackendStreams implements BleBackend {
  final Random _rng;
  final List<SimHider> hiders;
  final int advertsPerSecond;
  Timer? _timer;
  bool _scanning = false;
  int _lastTickMs = 0;

  /// Distances pinned by the calibration screen (player -> metres).
  final Map<int, double> pinned = {};

  SimBackend({int seed = 7, List<SimHider>? hiders, this.advertsPerSecond = 8})
    : _rng = Random(seed),
      hiders =
          hiders ??
          [
            SimHider(7, 'sim:aa:07', distanceM: 2.5),
            SimHider(12, 'sim:aa:12', iphone: true, distanceM: 5.5),
            SimHider(23, 'sim:aa:23', distanceM: 9),
            SimHider(31, 'sim:aa:31', iphone: true, background: true, distanceM: 12),
          ];

  @override
  bool get isSimulated => true;
  @override
  Stream<RawAdvert> get adverts => advertCtrl.stream;
  @override
  Stream<AdvertisingStatus> get advertisingStatus => advStatusCtrl.stream;
  @override
  AdvertisingStatus get currentAdvertisingStatus => advStatus;
  @override
  String? get lastAdvertisingError => advError;
  @override
  bool get isScanning => _scanning;

  @override
  Future<BleProblem?> prepare({required bool scan, required bool advertise}) async => null;

  @override
  Future<void> startScan() async {
    if (_scanning) return;
    _scanning = true;
    _lastTickMs = clock.now().millisecondsSinceEpoch;
    _timer = Timer.periodic(const Duration(milliseconds: 100), (_) => tick());
  }

  @override
  Future<void> stopScan() async {
    _scanning = false;
    _timer?.cancel();
    _timer = null;
  }

  double _gauss() {
    // Box-Muller.
    final u1 = max(1e-9, _rng.nextDouble());
    final u2 = _rng.nextDouble();
    return sqrt(-2 * log(u1)) * cos(2 * pi * u2);
  }

  /// Expected (noise-free) RSSI at [d] metres.
  static double meanRssiAt(double d) => -59 - 22 * log(max(d, 0.3)) / ln10;

  int rssiAt(double d) {
    var r = meanRssiAt(d) + 4 * _gauss();
    if (_rng.nextDouble() < 0.08) r -= 6 + 6 * _rng.nextDouble(); // body in the way
    return r.round().clamp(-105, -30);
  }

  /// Advances the simulation by one 100 ms step and emits adverts.
  void tick() {
    final now = clock.now().millisecondsSinceEpoch;
    final dt = (now - _lastTickMs).clamp(0, 1000) / 1000;
    _lastTickMs = now;
    for (final h in hiders) {
      final pin = pinned[h.player];
      if (pin != null) {
        h.distanceM = pin;
      } else {
        h._velocity = (h._velocity + 0.6 * _gauss() * dt).clamp(-1.4, 1.4);
        h.distanceM += h._velocity * dt;
        if (h.distanceM < 0.5 || h.distanceM > 16) {
          h._velocity = -h._velocity;
          h.distanceM = h.distanceM.clamp(0.5, 16);
        }
      }
      // Backgrounded iPhones advertise less often.
      final rate = h.background ? advertsPerSecond / 4 : advertsPerSecond;
      if (_rng.nextDouble() > rate / 10) continue;
      final rssi = rssiAt(h.distanceM);
      if (h.background) {
        final bits = Uint8List(17);
        bits[0] = 0x01;
        // Deterministic stand-in for Apple's hash of the player's UUID.
        bits[1 + (h.player * 7) % 16] |= 1 << (h.player % 8);
        advertCtrl.add(
          RawAdvert(deviceId: h.deviceId, rssi: rssi, atMs: now, manufacturerData: {appleCompanyId: bits}),
        );
      } else {
        advertCtrl.add(
          RawAdvert(
            deviceId: h.deviceId,
            rssi: rssi,
            atMs: now,
            name: h.iphone ? localNameForPlayer(h.player) : null,
            services: [uuidForPlayer(h.player)],
            manufacturerData: h.iphone ? const {} : {testCompanyId: encodeModel('Sim Pixel ${h.player}')},
          ),
        );
      }
    }
    // Background noise: someone's earbuds.
    if (_rng.nextDouble() < 0.3) {
      advertCtrl.add(RawAdvert(deviceId: 'sim:noise', rssi: rssiAt(4), atMs: now, name: 'Buds'));
    }
  }

  @override
  Future<void> startAdvertising(int player, {String? model}) async {
    setAdvStatus(AdvertisingStatus.starting);
    await Future<void>.delayed(const Duration(milliseconds: 150));
    setAdvStatus(AdvertisingStatus.advertising);
  }

  @override
  Future<void> stopAdvertising() async => setAdvStatus(AdvertisingStatus.idle);

  @override
  Future<void> openAppSettings() async {}

  @override
  String describeAdvert(int player) => 'Simulated: service UUID ${uuidForPlayer(player)}';

  @override
  void dispose() {
    _timer?.cancel();
    closeStreams();
  }
}
