import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as path;

const glitchDataDirectoryVariable = 'MANGAYOMI_GLITCH_DATA_DIR';

Directory? glitchDataDirectoryOverride({Map<String, String>? environment}) {
  if (!kDebugMode) return null;
  final value =
      (environment ?? Platform.environment)[glitchDataDirectoryVariable];
  return value == null || value.isEmpty ? null : Directory(value);
}

Future<Directory>? glitchDatabaseDirectoryOverride({
  Map<String, String>? environment,
}) {
  final root = glitchDataDirectoryOverride(environment: environment);
  if (root == null) return null;
  return Directory(path.join(root.path, 'databases')).create(recursive: true);
}
