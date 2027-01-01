import 'dart:io';

import 'package:mangayomi/services/download_manager/download_receipt_glitch.dart';
import 'package:mangayomi/models/page.dart';
import 'package:mangayomi/utils/reg_exp_matcher.dart';
import 'package:path/path.dart' as p;

Future<void> writeCachedReceiptGlitch(
  int port,
  Directory pagesDirectory,
  int index,
) {
  final base = p.join(pagesDirectory.path, padIndex(index));
  return writeDownloadReceipt(
    PageUrl('http://127.0.0.1:$port/page/$index', fileName: base),
    File('$base.png'),
    extension: '.png',
  );
}
