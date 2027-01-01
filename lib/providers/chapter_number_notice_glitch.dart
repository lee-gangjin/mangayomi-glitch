import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/utils/atomic_json.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:path_provider/path_provider.dart';

final hideChapterNumberNoticeProviderGlitch =
    AsyncNotifierProvider<HideChapterNumberNoticeGlitch, bool>(
      HideChapterNumberNoticeGlitch.new,
      retry: (_, _) => null,
    );

class HideChapterNumberNoticeGlitch extends AsyncNotifier<bool> {
  HideChapterNumberNoticeGlitch({
    this.directory = getApplicationSupportDirectory,
  });

  final Future<Directory> Function() directory;
  final _writes = DbWriteQueue();

  Future<File> _file() async =>
      File('${(await directory()).path}/glitch_chapter_number_notice.json');

  @override
  Future<bool> build() async {
    final file = await _file();
    if (!await file.exists()) return false;
    final value = jsonDecode(await file.readAsString());
    if (value is! bool) {
      throw const FormatException('Invalid chapter notice setting');
    }
    return value;
  }

  Future<void> setHidden(bool hidden) => _writes.run(() async {
    try {
      await future;
    } catch (_) {}
    await writeJsonFileGlitch(await _file(), hidden);
    if (ref.mounted) state = AsyncData(hidden);
  });
}
