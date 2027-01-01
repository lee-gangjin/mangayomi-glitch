import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../../core/integrated_files.dart';

const _patterns = {
  'named colour (Colors.*)':
      r'\bColors\.(?!black\b|white\b|transparent\b)[a-zA-Z]\w*',
  'hex colour (Color(0x...))': r'\bColor\(\s*0x[0-9A-Fa-f]{8}\s*\)',
  'font size (fontSize: n)': r'\bfontSize:\s*[0-9]',
  'corner radius (BorderRadius.circular(n))':
      r'BorderRadius\.circular\(\s*[0-9]',
  'animation duration (duration: Duration(milliseconds: n))':
      r'\b\w*[dD]uration\w*\s*[:=]\s*(?:const\s+)?'
      r'Duration\(\s*milliseconds:\s*[0-9]',
};

final _allow = RegExp(r'//\s*shiori:\s*\S');
final _allowFile = RegExp(r'//\s*shiori-file:\s*\S');

void main() {
  final files =
      [
        ...integratedFiles(),
        ...Directory('packages/shiori/lib').listSync(recursive: true),
      ].whereType<File>().where(
        (f) =>
            f.path.endsWith('.dart') &&
            !f.path.endsWith('.g.dart') &&
            !f.path.endsWith('.freezed.dart'),
      );

  for (final MapEntry(key: name, value: pattern) in _patterns.entries) {
    test('no $name in the Glitch layer or Shiori without a reason', () {
      final regex = RegExp(pattern);
      final offenders = <String>[];
      for (final file in files) {
        final lines = file.readAsLinesSync();
        if (lines.any(_allowFile.hasMatch)) continue;
        for (var i = 0; i < lines.length; i++) {
          if (!regex.hasMatch(lines[i])) continue;
          final reasoned =
              _allow.hasMatch(lines[i]) ||
              (i > 0 && _allow.hasMatch(lines[i - 1]));
          if (!reasoned) offenders.add('${file.path}:${i + 1}');
        }
      }
      expect(offenders, isEmpty);
    });
  }

  test('a reason is never left empty', () {
    final empty = RegExp(r'//\s*shiori(?:-file)?:\s*$');
    final offenders = <String>[];
    for (final file in files) {
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (empty.hasMatch(lines[i])) offenders.add('${file.path}:${i + 1}');
      }
    }
    expect(offenders, isEmpty);
  });
}
