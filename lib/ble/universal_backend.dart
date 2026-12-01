import 'dart:async';
import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:permission_handler/permission_handler.dart' as ph;
import 'package:universal_ble/universal_ble.dart';

import '../core/advert.dart';
import '../core/player_id.dart';
import '../core/scan_throttle.dart';
import 'ble_backend.dart';

/// Real Bluetooth, through the universal_ble plugin (scanning and advertising).
class UniversalBackend with BackendStreams implements BleBackend {
  StreamSubscription<BleDevice>? _scanSub;
  StreamSubscription<BlePeripheralAdvertisingStateChanged>? _advSub;
  bool _scanning = false;
  int _lastScanStartMs = 0;
  int _lastAdvertMs = 0;
  Timer? _watchdog;
  final ScanThrottle _throttle = ScanThrottle();
  bool _startPending = false;

  UniversalBackend() {
    _scanSub = UniversalBle.scanStream.listen(_onDevice);
  }

  @override
  bool get isSimulated => false;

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

  void _onDevice(BleDevice d) {
    final rssi = d.rssi;
    if (rssi == null || rssi == 0 || rssi > 20) return; // 127 = "unknown" on some stacks
    final now = DateTime.now().millisecondsSinceEpoch;
    _lastAdvertMs = now;
    advertCtrl.add(
      RawAdvert(
        deviceId: d.deviceId,
        rssi: rssi,
        atMs: now,
        name: d.name,
        services: d.services,
        manufacturerData: {for (final m in d.manufacturerDataList) m.companyId: Uint8List.fromList(m.payload)},
      ),
    );
  }

  Future<int> _androidSdk() async {
    final info = await DeviceInfoPlugin().androidInfo;
    return info.version.sdkInt;
  }

  @override
  Future<BleProblem?> prepare({required bool scan, required bool advertise}) async {
    if (Platform.isAndroid) {
      final sdk = await _androidSdk();
      final perms = <ph.Permission>[
        if (sdk >= 31) ...[
          if (scan) ph.Permission.bluetoothScan,
          if (advertise) ph.Permission.bluetoothAdvertise,
          ph.Permission.bluetoothConnect,
        ],
        // Scan results need location permission on Android 11 and below, and
        // on 12+ because the manifest does not claim "neverForLocation"
        // (that flag makes Android hide some adverts from the app).
        if (scan) ph.Permission.locationWhenInUse,
      ];
      final res = await perms.request();
      final denied = res.entries.where((e) => !e.value.isGranted).toList();
      if (denied.isNotEmpty) {
        final permanently = denied.any((e) => e.value.isPermanentlyDenied);
        final names = denied.map((e) => _permName(e.key)).toSet().join(' and ');
        return BleProblem(
          permanently
              ? 'Allow $names for this app in Settings, then come back.'
              : 'This test needs $names permission. Tap Try again and choose Allow.',
          openSettings: permanently,
        );
      }
      if (scan && sdk < 31) {
        final svc = await ph.Permission.location.serviceStatus;
        if (!svc.isEnabled) {
          return const BleProblem(
            'Turn on Location in quick settings. Android 11 and older can only scan for Bluetooth with Location on.',
          );
        }
      }
    }

    var state = await UniversalBle.getBluetoothAvailabilityState();
    // iOS reports "unknown" until CoreBluetooth has started up, and on first
    // launch until the tester answers the Bluetooth permission prompt.
    for (var i = 0; i < 75 && state == AvailabilityState.unknown; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
      state = await UniversalBle.getBluetoothAvailabilityState();
    }
    if (state == AvailabilityState.poweredOff && Platform.isAndroid) {
      try {
        await UniversalBle.enableBluetooth();
      } catch (_) {}
      await Future<void>.delayed(const Duration(milliseconds: 800));
      state = await UniversalBle.getBluetoothAvailabilityState();
    }
    switch (state) {
      case AvailabilityState.poweredOn:
        break;
      case AvailabilityState.poweredOff:
      case AvailabilityState.resetting:
        return const BleProblem('Turn Bluetooth on, then tap Try again.');
      case AvailabilityState.unauthorized:
        return const BleProblem('Allow Bluetooth for PulseProto in Settings, then come back.', openSettings: true);
      case AvailabilityState.unsupported:
        return const BleProblem('This phone does not support Bluetooth Low Energy.');
      case AvailabilityState.unknown:
        return const BleProblem('Bluetooth is still starting. Tap Try again in a moment.');
    }

    if (advertise) {
      final caps = await UniversalBlePeripheral.getCapabilities();
      if (!caps.supportsPeripheralMode) {
        return const BleProblem(
          'This phone cannot broadcast over Bluetooth (no advertising support), so it cannot be a Hider. It can still be a Seeker.',
        );
      }
      final ready = await UniversalBlePeripheral.getAvailabilityState();
      if (ready == PeripheralReadinessState.unauthorized) {
        return const BleProblem('Allow Bluetooth for PulseProto in Settings, then come back.', openSettings: true);
      }
      if (ready == PeripheralReadinessState.bluetoothOff) {
        return const BleProblem('Turn Bluetooth on, then tap Try again.');
      }
    }
    return null;
  }

  String _permName(ph.Permission p) {
    if (p == ph.Permission.locationWhenInUse || p == ph.Permission.location) return 'Location';
    return 'Nearby devices';
  }

  @override
  Future<void> startScan() async {
    if (_scanning || _startPending) return;
    if (Platform.isAndroid) {
      final wait = _throttle.delayBeforeStart(DateTime.now().millisecondsSinceEpoch);
      if (wait > 0) {
        _startPending = true;
        try {
          await Future<void>.delayed(Duration(milliseconds: wait));
        } finally {
          _startPending = false;
        }
      }
      _throttle.recordStart(DateTime.now().millisecondsSinceEpoch);
    }
    await UniversalBle.startScan(
      // iPhones must ask for our UUIDs by name to see backgrounded iPhones.
      // Android scans unfiltered so it can also see Apple "overflow" adverts.
      scanFilter: Platform.isIOS ? ScanFilter(withServices: allPlayerUuids()) : null,
      platformConfig: PlatformConfig(
        android: AndroidOptions(
          scanMode: AndroidScanMode.lowLatency,
          requestLocationPermission: false,
          // All our adverts are classic 31-byte ones. Legacy scanning is the
          // most widely supported mode; some older chipsets misbehave in the
          // plugin's default extended mode.
          legacy: true,
        ),
      ),
    );
    _scanning = true;
    _lastScanStartMs = DateTime.now().millisecondsSinceEpoch;
    _lastAdvertMs = _lastScanStartMs;
    _watchdog?.cancel();
    _watchdog = Timer.periodic(const Duration(seconds: 5), (_) => _checkScan());
  }

  /// Android quietly stops scans in some cases (e.g. after 30 minutes, or when
  /// the app restarted the scan more than 5 times in 30 seconds). If nothing
  /// at all has arrived for 20 s, restart once, no more than every 40 s.
  Future<void> _checkScan() async {
    if (!_scanning || !Platform.isAndroid) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final quiet = now - _lastAdvertMs > 20000;
    final longRun = now - _lastScanStartMs > 25 * 60 * 1000;
    if ((quiet || longRun) && now - _lastScanStartMs > 40000) {
      try {
        await UniversalBle.stopScan();
      } catch (_) {}
      _scanning = false;
      try {
        await startScan();
      } catch (_) {}
    }
  }

  @override
  Future<void> stopScan() async {
    _watchdog?.cancel();
    _watchdog = null;
    if (!_scanning) return;
    _scanning = false;
    try {
      await UniversalBle.stopScan();
    } catch (_) {}
  }

  @override
  Future<void> startAdvertising(int player, {String? model}) async {
    _advSub ??= UniversalBlePeripheral.advertisingStateStream.listen((e) {
      switch (e.state) {
        case PeripheralAdvertisingState.advertising:
          setAdvStatus(AdvertisingStatus.advertising);
        case PeripheralAdvertisingState.starting:
          setAdvStatus(AdvertisingStatus.starting);
        case PeripheralAdvertisingState.error:
          setAdvStatus(AdvertisingStatus.error, e.error ?? 'Advertising failed');
        case PeripheralAdvertisingState.idle:
        case PeripheralAdvertisingState.stopping:
          setAdvStatus(AdvertisingStatus.idle);
      }
    });
    setAdvStatus(AdvertisingStatus.starting);
    final android = Platform.isAndroid;
    try {
      await UniversalBlePeripheral.startAdvertising(
        services: [uuidForPlayer(player)],
        // Android: no name (UUID + name exceed 31 bytes, and the plugin would
        // rename the phone). iPhone: the name is a second way to identify.
        localName: android ? null : localNameForPlayer(player),
        manufacturerData: android && model != null && model.isNotEmpty
            ? ManufacturerData(testCompanyId, encodeModel(model))
            : null,
        platformConfig: PeripheralPlatformConfig(
          android: PeripheralAndroidOptions(addManufacturerDataInScanResponse: true),
        ),
      );
      // Some platforms do not emit a state event; ask directly.
      final s = await UniversalBlePeripheral.getAdvertisingState();
      if (s == PeripheralAdvertisingState.advertising) {
        setAdvStatus(AdvertisingStatus.advertising);
      }
    } catch (e) {
      setAdvStatus(AdvertisingStatus.error, e.toString());
    }
  }

  @override
  Future<void> stopAdvertising() async {
    try {
      await UniversalBlePeripheral.stopAdvertising();
    } catch (_) {}
    setAdvStatus(AdvertisingStatus.idle);
  }

  @override
  Future<void> openAppSettings() => ph.openAppSettings();

  @override
  String describeAdvert(int player) => Platform.isAndroid
      ? 'Service UUID ${uuidForPlayer(player)}, phone model in scan response'
      : 'Service UUID ${uuidForPlayer(player)}, name ${localNameForPlayer(player)} (name is dropped in background)';

  @override
  void dispose() {
    _watchdog?.cancel();
    _scanSub?.cancel();
    _advSub?.cancel();
    closeStreams();
  }
}
