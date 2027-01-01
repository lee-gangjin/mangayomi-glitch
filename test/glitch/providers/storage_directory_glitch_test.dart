import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/providers/storage_directory_glitch.dart';
import 'package:path/path.dart' as path;

void main() {
  test('no variable means no override', () {
    expect(glitchDataDirectoryOverride(environment: const {}), isNull);
    expect(
      glitchDataDirectoryOverride(
        environment: const {glitchDataDirectoryVariable: ''},
      ),
      isNull,
    );
    expect(glitchDatabaseDirectoryOverride(environment: const {}), isNull);
  });

  test(
    'the variable redirects documents and creates the database folder',
    () async {
      final root = Directory.systemTemp.createTempSync('data_override');
      try {
        final env = {glitchDataDirectoryVariable: root.path};
        expect(glitchDataDirectoryOverride(environment: env)!.path, root.path);
        final db = await glitchDatabaseDirectoryOverride(environment: env)!;
        expect(db.path, path.join(root.path, 'databases'));
        expect(db.existsSync(), isTrue);
      } finally {
        root.deleteSync(recursive: true);
      }
    },
  );
}
