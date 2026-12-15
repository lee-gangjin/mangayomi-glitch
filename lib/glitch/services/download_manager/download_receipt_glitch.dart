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
  final receipt = File('${page.fileName}.complete-glitch');
  final staged = File('${receipt.path}.part');
  await staged.writeAsString(
    jsonEncode({
      'url': page.url,
      'size': await file.length(),
      'extension': ?extension,
    }),
    flush: true,
  );
  await staged.rename(receipt.path);
}

bool verifiedDownloadFile(PageUrl page, File file) =>
    _verified(page.fileName, file, url: page.url) != null;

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
      if (extension != null &&
          extension != '' &&
          p.extension(file.path) != extension) {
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

class DownloadUrlExpired implements Exception {
  const DownloadUrlExpired(this.status);
  final int status;
  @override
  String toString() => 'Download URL rejected (HTTP $status)';
}
