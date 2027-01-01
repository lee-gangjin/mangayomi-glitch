import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../../core/integrated_files.dart';

void main() {
  test('every IconButton in the Glitch layer and Shiori has a tooltip', () {
    final call = RegExp(r'\bIconButton(?:\.(?!styleFrom\b)\w+)?\(');
    final offenders = <String>[];
    for (final entity in [
      ...integratedFiles(),
      ...Directory('packages/shiori/lib').listSync(recursive: true),
    ]) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final source = entity.readAsStringSync();
      for (final match in call.allMatches(source)) {
        if (_arguments(source, match.end).contains('tooltip:')) continue;
        final line = '\n'.allMatches(source.substring(0, match.start)).length;
        offenders.add('${entity.path}:${line + 1}');
      }
    }
    expect(offenders, isEmpty);
  });
}

String _arguments(String source, int start) {
  var depth = 1;
  var i = start;
  while (depth > 0 && i < source.length) {
    final c = source[i];
    if (c == '(') depth++;
    if (c == ')') depth--;
    i++;
  }
  return source.substring(start, i);
}
