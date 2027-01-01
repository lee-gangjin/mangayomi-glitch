import 'dart:convert';
import 'dart:io';

import 'package:mangayomi/utils/atomic_json.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;

String validateDeviceNameGlitch(String value) {
  final name = value.trim();
  if (name.isEmpty ||
      utf8.encode(name).length > 100 ||
      RegExp(r'[\x00-\x1f\x7f-\x9f]').hasMatch(name)) {
    throw const FormatException('Invalid device name');
  }
  return name;
}

Future<String?> readDeviceNameGlitch(File file) async {
  try {
    return validateDeviceNameGlitch(
      jsonDecode(await file.readAsString()) as String,
    );
  } catch (_) {
    return null;
  }
}

Future<File> deviceNameFileGlitch() async => File(
  '${(await getApplicationSupportDirectory()).path}/glitch_live_sync_device_name.json',
);

final liveSyncDeviceModelProviderGlitch = FutureProvider<String>((ref) async {
  try {
    final info = DeviceInfoPlugin();
    String model;
    if (Platform.isAndroid) {
      model = (await info.androidInfo).model;
    } else if (Platform.isIOS) {
      model = (await info.iosInfo).modelName;
    } else if (Platform.isMacOS) {
      model = (await info.macOsInfo).modelName;
    } else if (Platform.isWindows) {
      final result = await Process.run(
        p.join(
          Platform.environment['SystemRoot'] ?? r'C:\Windows',
          'System32',
          'WindowsPowerShell',
          'v1.0',
          'powershell.exe',
        ),
        [
          '-NoProfile',
          '-NonInteractive',
          '-Command',
          '(Get-CimInstance Win32_ComputerSystem).Model',
        ],
      ).timeout(const Duration(seconds: 5));
      model = result.exitCode == 0 ? result.stdout.toString() : '';
    } else {
      model = await File('/sys/devices/virtual/dmi/id/product_name')
          .readAsString();
    }
    return validateDeviceNameGlitch(model);
  } catch (_) {
    return Platform.localHostname;
  }
});

final liveSyncDeviceNameFileProviderGlitch = Provider<Future<File>>(
  (ref) => deviceNameFileGlitch(),
);

final liveSyncDeviceNameProviderGlitch =
    AsyncNotifierProvider<LiveSyncDeviceNameGlitch, String>(
      LiveSyncDeviceNameGlitch.new,
      retry: (_, _) => null,
    );

class LiveSyncDeviceNameGlitch extends AsyncNotifier<String> {
  @override
  Future<String> build() async {
    try {
      final file = await ref.watch(liveSyncDeviceNameFileProviderGlitch);
      final name = await readDeviceNameGlitch(file);
      if (name != null) return name;
    } catch (_) {}
    return ref.watch(liveSyncDeviceModelProviderGlitch.future);
  }

  Future<void> save(String value) async {
    final name = validateDeviceNameGlitch(value);
    final file = await ref.read(liveSyncDeviceNameFileProviderGlitch);
    await writeJsonFileGlitch(file, name);
    if (ref.mounted) state = AsyncData(name);
  }
}
