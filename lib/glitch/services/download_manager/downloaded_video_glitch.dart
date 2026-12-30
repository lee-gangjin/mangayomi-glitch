import 'dart:io';

import 'package:path/path.dart' as p;

Iterable<File> _candidates(Iterable<Directory> directories, String name) sync* {
  for (final directory in directories) {
    for (final extension in ['.mp4', '.mkv']) {
      yield File(p.join(directory.path, '$name$extension'));
    }
  }
}

bool _ready(FileStat stat) =>
    stat.type == FileSystemEntityType.file && stat.size > 0;

File? downloadedVideoGlitch(Iterable<Directory> directories, String name) =>
    _candidates(
      directories,
      name,
    ).where((file) => _ready(file.statSync())).firstOrNull;

Future<File?> findDownloadedVideoGlitch(
  Iterable<Directory> directories,
  String name,
) async {
  for (final file in _candidates(directories, name)) {
    if (_ready(await file.stat())) return file;
  }
  return null;
}

void publishVideoGlitch(File staged, File target) {
  final other = File(
    p.setExtension(
      target.path,
      p.extension(target.path) == '.mkv' ? '.mp4' : '.mkv',
    ),
  );
  final replacing = other.existsSync();
  final rollback = replacing && !target.existsSync();
  staged.renameSync(target.path);
  if (!replacing) return;
  try {
    other.deleteSync();
  } on FileSystemException {
    if (rollback) target.deleteSync();
    rethrow;
  }
}
