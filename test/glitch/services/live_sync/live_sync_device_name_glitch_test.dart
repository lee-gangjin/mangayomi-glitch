import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/live_sync/device_name_glitch.dart';

void main() {
  test(
    'device model default, custom name persistence and validation',
    () async {
      final dir = await Directory.systemTemp.createTemp('glitch-device-name-');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/name.json');
      ProviderContainer container() => ProviderContainer(
        overrides: [
          liveSyncDeviceNameFileProviderGlitch.overrideWithValue(
            Future.value(file),
          ),
          liveSyncDeviceModelProviderGlitch.overrideWith(
            (_) async => 'SM-F956N',
          ),
        ],
      );
      final first = container();
      addTearDown(first.dispose);
      expect(
        await first.read(liveSyncDeviceNameProviderGlitch.future),
        'SM-F956N',
      );
      await first
          .read(liveSyncDeviceNameProviderGlitch.notifier)
          .save('  내 휴대폰  ');
      expect(first.read(liveSyncDeviceNameProviderGlitch).value, '내 휴대폰');
      final second = container();
      addTearDown(second.dispose);
      expect(
        await second.read(liveSyncDeviceNameProviderGlitch.future),
        '내 휴대폰',
      );
      expect(jsonDecode(await file.readAsString()), '내 휴대폰');
      for (final name in ['', ' ', 'x' * 101, '가' * 34, 'a\nb']) {
        expect(() => validateDeviceNameGlitch(name), throwsFormatException);
      }
      expect(validateDeviceNameGlitch('가' * 33), '가' * 33);
      for (final value in [
        '',
        ' ',
        'x' * 101,
        '가' * 34,
        'a\nb',
        1,
        <String>[],
      ]) {
        await file.writeAsString(jsonEncode(value));
        expect(await readDeviceNameGlitch(file), isNull);
      }
      await file.writeAsString(jsonEncode(' x '));
      expect(await readDeviceNameGlitch(file), 'x');
      await file.writeAsString('{bad');
      expect(await readDeviceNameGlitch(file), isNull);
    },
  );
}
