import 'dart:convert';
import 'dart:io';

Future<void> writeTextFileGlitch(File file, String text) async {
  await file.parent.create(recursive: true);
  final temporary = File('${file.path}.tmp');
  await temporary.writeAsString(text, flush: true);
  await temporary.rename(file.path);
}

Future<void> writeJsonFileGlitch(File file, Object? value) async =>
    writeTextFileGlitch(file, jsonEncode(value));
