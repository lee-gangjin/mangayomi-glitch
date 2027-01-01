import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'integrated_files.dart';

void main() {
  test(
    'integrated implementations remain in the architecture and design scope',
    () {
      final files = integratedFiles().toList();
      expect(files.length, greaterThan(350));
      for (final file in files) {
        expect(file.existsSync(), isTrue, reason: file.path);
        expect(file.path, startsWith('lib/'));
        expect(file.path, isNot(startsWith('lib/glitch/')));
      }
      final old = Directory('lib/glitch');
      expect(
        old.existsSync()
            ? old.listSync(recursive: true).whereType<File>()
            : <File>[],
        isEmpty,
      );
    },
  );
}
