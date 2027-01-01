import 'dart:ffi';
import 'dart:io';
import 'dart:math';

import 'package:isar_community/isar.dart';

const isarIosMaxSizeMiBGlitch = 2048;
const isarIosHeadroomMiBGlitch = 512;

int isarMaxSizeMiBGlitch(
  String directory, {
  String name = 'mangayomiDb',
  bool? ios,
}) {
  if (sizeOf<IntPtr>() != 8) return Isar.defaultMaxSizeMiB;
  if (!(ios ?? Platform.isIOS)) return 8192;
  final file = File('$directory/$name.isar');
  final fileMiB = file.existsSync() ? file.lengthSync() >> 20 : 0;
  return max(isarIosMaxSizeMiBGlitch, fileMiB + isarIosHeadroomMiBGlitch);
}

const isarCompactConditionGlitch = CompactCondition(
  minFileSize: 128 << 20,
  minBytes: 64 << 20,
  minRatio: 1.5,
);
