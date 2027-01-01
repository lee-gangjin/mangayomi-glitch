import 'dart:io';

Future<void> writeIfChangedGlitch(File file, List<int> bytes) async {
  if (await file.exists() && await file.length() == bytes.length) return;
  await file.writeAsBytes(bytes);
}
