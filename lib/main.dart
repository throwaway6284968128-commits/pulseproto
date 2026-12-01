import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'ble/ble_backend.dart';
import 'ble/sim_backend.dart';
import 'ble/universal_backend.dart';
import 'services/app_services.dart';
import 'ui/home_screen.dart';
import 'ui/theme.dart';

/// Build with `--dart-define=SIM=true` to run with simulated Bluetooth (the
/// web build always simulates; browsers cannot advertise).
const bool forceSim = bool.fromEnvironment('SIM');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  final sim = kIsWeb || forceSim;
  final BleBackend backend = sim ? SimBackend() : UniversalBackend();
  final services = AppServices(
    backend: backend,
    settings: SettingsStore(prefs),
    device: sim ? const DeviceDescription('Demo phone', 'simulated') : await DeviceDescription.load(),
    calStore: kIsWeb ? MemoryCalibrationStore() : FileCalibrationStore(),
    exporter: ShareExporter(),
    setWakelock: (on) async {
      try {
        await WakelockPlus.toggle(enable: on);
      } catch (_) {}
    },
  );
  runApp(PulseProtoApp(services: services));
}

class PulseProtoApp extends StatelessWidget {
  final AppServices services;
  const PulseProtoApp({super.key, required this.services});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PulseProto',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      home: HomeScreen(services: services),
    );
  }
}
