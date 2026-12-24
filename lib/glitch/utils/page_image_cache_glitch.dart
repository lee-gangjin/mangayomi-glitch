import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

Future<File> cachePageImageGlitch(
  File file,
  FutureOr<Uint8List> Function() bytesProvider,
) async {
  if ((await file.stat()).size > 0) return file;
  final bytes = await bytesProvider();
  final directory = await file.parent.createTemp('.page-');
  try {
    final staged = File(p.join(directory.path, 'image'));
    await staged.writeAsBytes(bytes, flush: true);
    if ((await file.stat()).size <= 0) await staged.rename(file.path);
    return file;
  } finally {
    await directory.delete(recursive: true);
  }
}
