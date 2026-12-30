import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:mangayomi/models/page.dart';
import 'package:mangayomi/utils/avif.dart';
import 'package:mangayomi/utils/downloaded_page_file.dart';

bool validDownloadImage(Uint8List bytes) =>
    isJpegImage(bytes) ||
    isPngImage(bytes) ||
    isWebpImage(bytes) ||
    isGifImage(bytes) ||
    isAvifImage(bytes);

Future<void> writeDownloadReceipt(
  PageUrl page,
  File file, {
  String? extension,
}) async {
  await _write(page.fileName!, {
    'url': page.url,
    'size': await file.length(),
    'extension': ?extension,
  });
}

Future<void> _write(String base, Map<String, dynamic> receipt) async {
  final target = File('$base.complete-glitch');
  final staged = File('${target.path}.part');
  await staged.writeAsString(jsonEncode(receipt), flush: true);
  await staged.rename(target.path);
}

Future<void> updateDownloadReceiptGlitch(String base, File file) async {
  final Map<String, dynamic> receipt;
  try {
    receipt = jsonDecode(
      await File('$base.complete-glitch').readAsString(),
    ) as Map<String, dynamic>;
  } catch (_) {
    return;
  }
  await _write(base, {
    ...receipt,
    'size': await file.length(),
    'extension': p.extension(file.path),
  });
}

bool verifiedDownloadFile(PageUrl page, File file) =>
    _verified(page.fileName, file, url: page.url) != null;

bool verifiedDownloadVideoGlitch(PageUrl page) {
  final mp4 = File(page.fileName!);
  final mkv = File(p.setExtension(mp4.path, '.mkv'));
  if (mp4.existsSync()) {
    return !mkv.existsSync() && verifiedDownloadFile(page, mp4);
  }
  return mkv.existsSync() && verifiedDownloadFile(page, mkv);
}

File? verifiedDownloadImageGlitch(PageUrl page) =>
    _verified(page.fileName, null, url: page.url);

File archiveDownloadImageGlitch(File candidate) =>
    _verified(p.withoutExtension(candidate.path), null) ?? candidate;

File? _verified(String? base, File? file, {String? url}) {
  if (base == null) return null;
  try {
    final receipt =
        jsonDecode(File('$base.complete-glitch').readAsStringSync()) as Map;
    final size = receipt['size'];
    if (url != null && receipt['url'] != url) return null;
    if (size is! int || size <= 0) return null;
    final extension = receipt['extension'];
    if (file != null) {
      if (extension == null || extension == '') {
        if (file.path != base) return null;
      } else if (p.extension(file.path) != extension) {
        return null;
      }
      return file.lengthSync() == size ? file : null;
    }
    if (extension != null) {
      if (extension is! String ||
          !knownPageImageExtensions.contains(extension)) {
        return null;
      }
      final image = File(p.setExtension(base, extension));
      return image.lengthSync() == size ? image : null;
    }
    for (final ext in knownPageImageExtensions) {
      final image = File(p.setExtension(base, ext));
      if (image.existsSync() && image.lengthSync() == size) return image;
    }
  } catch (_) {}
  return null;
}
