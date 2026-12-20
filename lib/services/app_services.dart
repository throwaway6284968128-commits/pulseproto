import 'dart:convert';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show Rect;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ble/ble_backend.dart';
import '../core/advert.dart';
import '../core/calibration.dart';
import '../core/pulse.dart';

/// Phone model and OS, for the calibration log.
class DeviceDescription {
  final String model;
  final String os;
  final bool isIos;
  const DeviceDescription(this.model, this.os, {this.isIos = false});

  static Future<DeviceDescription> load() async {
    if (kIsWeb) return const DeviceDescription('Web demo', 'web');
    try {
      final p = DeviceInfoPlugin();
      if (Platform.isAndroid) {
        final a = await p.androidInfo;
        final brand = a.manufacturer.isEmpty ? '' : a.manufacturer[0].toUpperCase() + a.manufacturer.substring(1);
        final model = a.model.toLowerCase().startsWith(a.manufacturer.toLowerCase())
            ? a.model
            : '$brand ${a.model}'.trim();
        return DeviceDescription(model, 'Android ${a.version.release} (SDK ${a.version.sdkInt})');
      }
      if (Platform.isIOS) {
        final i = await p.iosInfo;
        return DeviceDescription('${i.modelName} (${i.utsname.machine})', 'iOS ${i.systemVersion}', isIos: true);
      }
    } catch (_) {}
    return DeviceDescription('Unknown', Platform.operatingSystem);
  }
}

/// Small key-value settings. Wraps SharedPreferences so tests can use the
/// in-memory implementation.
class SettingsStore {
  final SharedPreferences prefs;
  SettingsStore(this.prefs);

  int? get player => prefs.getInt('player');
  set player(int? v) => v == null ? prefs.remove('player') : prefs.setInt('player', v);

  String get role => prefs.getString('role') ?? 'seeker';
  set role(String v) => prefs.setString('role', v);

  PulseSettings get pulse => PulseSettings(
    thresholdDbm: prefs.getInt('threshold') ?? -75,
    windowMs: prefs.getInt('windowMs') ?? 2000,
    minSamples: prefs.getInt('minSamples') ?? 2,
    skipTagged: prefs.getBool('skipTagged') ?? true,
  );

  set pulse(PulseSettings s) {
    prefs.setInt('threshold', s.thresholdDbm);
    prefs.setInt('windowMs', s.windowMs);
    prefs.setInt('minSamples', s.minSamples);
    prefs.setBool('skipTagged', s.skipTagged);
  }

  bool get keepScreenOn => prefs.getBool('keepScreenOn') ?? true;
  set keepScreenOn(bool v) => prefs.setBool('keepScreenOn', v);

  /// Hider phone models typed in on the calibration screen, by player.
  Map<int, String> get hiderModels {
    final raw = prefs.getString('hiderModels');
    if (raw == null) return {};
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      return {for (final e in m.entries) int.parse(e.key): e.value as String};
    } catch (_) {
      return {};
    }
  }

  void setHiderModel(int player, String model) {
    final m = hiderModels..[player] = model;
    prefs.setString('hiderModels', jsonEncode({for (final e in m.entries) '${e.key}': e.value}));
  }

  Map<int, Uint8List> get overflowPatterns {
    final raw = prefs.getString('overflowPatterns');
    if (raw == null) return {};
    try {
      return OverflowLearner.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return {};
    }
  }

  set overflowPatterns(Map<int, Uint8List> p) =>
      prefs.setString('overflowPatterns', jsonEncode(OverflowLearner(initial: p).toJson()));

  /// Last calibration choices, so a tester doesn't re-pick them every run.
  Map<String, dynamic> get calChoices {
    final raw = prefs.getString('calChoices');
    if (raw == null) return {};
    try {
      return jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return {};
    }
  }

  set calChoices(Map<String, dynamic> v) => prefs.setString('calChoices', jsonEncode(v));
}

/// Saves the calibration log so a field session survives the app closing.
abstract class CalibrationStore {
  Future<CalibrationLog> load();
  Future<void> save(CalibrationLog log);
}

class FileCalibrationStore implements CalibrationStore {
  Future<File> _file() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/calibration_log.json');
  }

  @override
  Future<CalibrationLog> load() async {
    final log = CalibrationLog();
    try {
      final f = await _file();
      if (!await f.exists()) return log;
      final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      for (final r in (j['runs'] as List)) {
        log.runs.add(CalRun.fromJson(r as Map<String, dynamic>));
      }
      for (final r in (j['readings'] as List)) {
        log.readings.add(CalReading.fromJson(r as Map<String, dynamic>));
      }
    } catch (_) {
      // A damaged file should not stop the app; start a fresh log.
    }
    return log;
  }

  @override
  Future<void> save(CalibrationLog log) async {
    final f = await _file();
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(
      jsonEncode({
        'runs': [for (final r in log.runs) r.toJson()],
        'readings': [for (final r in log.readings) r.toJson()],
      }),
    );
    await tmp.rename(f.path);
  }
}

class MemoryCalibrationStore implements CalibrationStore {
  CalibrationLog saved = CalibrationLog();
  int saves = 0;
  @override
  Future<CalibrationLog> load() async => saved;
  @override
  Future<void> save(CalibrationLog log) async {
    saved = log;
    saves++;
  }
}

/// Hands files to the share sheet. Replaceable in tests.
abstract class Exporter {
  /// [origin] is where the share sheet points from (required on iPads).
  Future<String> exportCsv(Map<String, String> files, {required String subject, Rect? origin});
}

class ShareExporter implements Exporter {
  @override
  Future<String> exportCsv(Map<String, String> files, {required String subject, Rect? origin}) async {
    if (kIsWeb) return 'Export is not available in the web demo.';
    try {
      return await _share(files, subject, origin);
    } catch (e) {
      return 'Could not open the share sheet: $e';
    }
  }

  Future<String> _share(Map<String, String> files, String subject, Rect? origin) async {
    final dir = await getTemporaryDirectory();
    final xfiles = <XFile>[];
    for (final e in files.entries) {
      final f = File('${dir.path}/${e.key}');
      // A byte-order mark makes Excel read the file as UTF-8.
      await f.writeAsString('﻿${e.value}');
      xfiles.add(XFile(f.path, mimeType: 'text/csv', name: e.key));
    }
    final res = await SharePlus.instance.share(
      ShareParams(files: xfiles, subject: subject, sharePositionOrigin: origin),
    );
    return switch (res.status) {
      ShareResultStatus.success => 'Shared',
      ShareResultStatus.dismissed => 'Share cancelled',
      ShareResultStatus.unavailable => 'Shared',
    };
  }
}

class RecordingExporter implements Exporter {
  final List<Map<String, String>> exported = [];
  @override
  Future<String> exportCsv(Map<String, String> files, {required String subject, Rect? origin}) async {
    exported.add(files);
    return 'Shared';
  }
}

/// Everything the screens share.
class AppServices {
  final BleBackend backend;
  final SettingsStore settings;
  final DeviceDescription device;
  final CalibrationStore calStore;
  final Exporter exporter;
  final Future<void> Function(bool on) setWakelock;

  AppServices({
    required this.backend,
    required this.settings,
    required this.device,
    required this.calStore,
    required this.exporter,
    required this.setWakelock,
  });

  /// Short timestamp for file names: 20261201-1405.
  static String stamp() {
    final n = clock.now();
    String p(int v) => v.toString().padLeft(2, '0');
    return '${n.year}${p(n.month)}${p(n.day)}-${p(n.hour)}${p(n.minute)}';
  }
}
