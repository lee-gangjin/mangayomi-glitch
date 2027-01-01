import 'dart:io';

import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:path_provider/path_provider.dart';

const pageTranslateOverridesDirGlitch = 'glitch_page_translate_overrides';
const mangaUpscaleOverridesDirGlitch = 'glitch_manga_upscale_overrides';
final pageTranslateWritesGlitch = DbWriteQueue();
final mangaUpscaleWritesGlitch = DbWriteQueue();

Future<void> deleteTitleSettingFileGlitch(String directory, int mangaId) {
  final queue = directory == pageTranslateOverridesDirGlitch
      ? pageTranslateWritesGlitch
      : mangaUpscaleWritesGlitch;
  return queue.run(() async {
    final root = await getApplicationSupportDirectory();
    final file = File('${root.path}/$directory/$mangaId');
    if (await file.exists()) await file.delete();
  });
}

Future<void> wipeTitleSettingsGlitch(int mangaId) async {
  await Future.wait([
    deleteTitleSettingFileGlitch(mangaUpscaleOverridesDirGlitch, mangaId),
    deleteTitleSettingFileGlitch(pageTranslateOverridesDirGlitch, mangaId),
  ]);
}
