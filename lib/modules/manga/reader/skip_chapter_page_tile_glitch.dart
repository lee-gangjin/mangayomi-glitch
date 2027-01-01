import 'package:mangayomi/utils/locale_glitch.dart';
import 'package:shiori/shiori.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/providers/skip_chapter_page_glitch.dart';
import 'package:mangayomi/utils/toast_glitch.dart';
import 'package:material_ui/material_ui.dart';

class SkipChapterPageTileGlitch extends ConsumerWidget {
  const SkipChapterPageTileGlitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ko = context.koGlitch;
    return ShioriSwitchRow(
      key: const ValueKey('glitch-manga-skip-chapter-page'),
      title: ko ? '회차 준비 페이지 건너뛰기' : 'Skip chapter transition page',
      value: ref.watch(skipChapterPageProviderGlitch).asData?.value ?? false,
      onChanged: (value) async {
        try {
          await ref.read(skipChapterPageProviderGlitch.notifier).set(value);
        } catch (_) {
          if (context.mounted) toastSaveFailedGlitch(context);
        }
      },
    );
  }
}
