import 'package:mangayomi/utils/locale_glitch.dart';
import 'package:shiori/shiori.dart';

import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:path_provider/path_provider.dart';

Future<Directory> upscaleCacheDirectoryGlitch() async =>
    Directory('${(await getTemporaryDirectory()).path}/upscale_glitch_v1');

Future<void> clearUpscaleCacheGlitch() async {
  final cache = await upscaleCacheDirectoryGlitch();
  if (!await cache.exists()) return;
  await for (final entry in cache.list()) {
    try {
      await entry.delete(recursive: true);
      // ignore: empty_catches
    } on FileSystemException {}
  }
}

class UpscaleCacheTileGlitch extends StatelessWidget {
  const UpscaleCacheTileGlitch({super.key});

  @override
  Widget build(BuildContext context) {
    final ko = context.koGlitch;
    return ShioriSettingRow(
      destructive: true,
      title: ko ? '업스케일 캐시 삭제' : 'Delete upscale cache',
      onTap: () async {
        final confirmed = await showShioriConfirm(
          context,
          title: ko ? '업스케일 캐시 삭제' : 'Delete upscale cache',
          message: ko
              ? '업스케일 캐시를 삭제합니다.'
              : 'Deletes every cached upscale result.',
          confirmLabel: context.l10n.delete,
          cancelLabel: context.l10n.cancel,
          destructive: true,
        );
        if (confirmed == true) await clearUpscaleCacheGlitch();
      },
    );
  }
}
