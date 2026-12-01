import 'dart:async';

import '../core/advert.dart';

enum AdvertisingStatus { idle, starting, advertising, error }

/// Why Bluetooth can't be used right now, in words a tester can act on.
class BleProblem {
  final String message;

  /// True when the fix is in the phone's Settings app (denied permission).
  final bool openSettings;
  const BleProblem(this.message, {this.openSettings = false});
}

/// Everything the screens need from Bluetooth. A real implementation talks to
/// the radio; a simulated one lets the app (and the tests) run without phones.
abstract class BleBackend {
  bool get isSimulated;

  /// Every advertisement received while scanning.
  Stream<RawAdvert> get adverts;

  Stream<AdvertisingStatus> get advertisingStatus;
  AdvertisingStatus get currentAdvertisingStatus;
  String? get lastAdvertisingError;

  /// Asks for permissions and checks the adapter. Null means ready.
  Future<BleProblem?> prepare({required bool scan, required bool advertise});

  Future<void> startScan();
  Future<void> stopScan();
  bool get isScanning;

  /// Broadcasts [player]. [model] is the phone model, sent where the platform
  /// allows it (Android scan response).
  Future<void> startAdvertising(int player, {String? model});
  Future<void> stopAdvertising();

  Future<void> openAppSettings();

  /// What is being broadcast, for display ("what other phones see").
  String describeAdvert(int player);

  void dispose();
}

/// Shared stream plumbing for backends.
mixin BackendStreams {
  final advertCtrl = StreamController<RawAdvert>.broadcast();
  final advStatusCtrl = StreamController<AdvertisingStatus>.broadcast();
  AdvertisingStatus advStatus = AdvertisingStatus.idle;
  String? advError;

  void setAdvStatus(AdvertisingStatus s, [String? error]) {
    advStatus = s;
    advError = s == AdvertisingStatus.error ? error : null;
    if (!advStatusCtrl.isClosed) advStatusCtrl.add(s);
  }

  void closeStreams() {
    advertCtrl.close();
    advStatusCtrl.close();
  }
}
