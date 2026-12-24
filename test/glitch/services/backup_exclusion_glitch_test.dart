import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/backup_exclusion_glitch.dart';

void main() {
  test('the folder carries the system backup exclusion', () {
    final folder = Directory.systemTemp.createTempSync('백업 제외');
    addTearDown(() => folder.deleteSync(recursive: true));
    expect(excludeFromBackupGlitch(folder), isTrue);
    expect(
      Process.runSync('tmutil', ['isexcluded', folder.path]).stdout,
      contains('[Excluded]'),
    );
  }, skip: !Platform.isMacOS);
}
