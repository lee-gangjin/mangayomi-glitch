import 'package:mangayomi/utils/locale_glitch.dart';
import 'package:shiori/shiori.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/providers/chapter_number_notice_glitch.dart';
import 'package:mangayomi/utils/toast_glitch.dart';

class ChapterNumberNoticeTileGlitch extends ConsumerWidget {
  const ChapterNumberNoticeTileGlitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(hideChapterNumberNoticeProviderGlitch);
    final ko = context.koGlitch;
    return ShioriSwitchRow(
      title: ko ? '회차 번호 인식 알림 숨기기' : 'Hide chapter numbering notice',
      value: value.value ?? false,
      onChanged: value.isLoading
          ? null
          : (hidden) async {
              try {
                await ref
                    .read(hideChapterNumberNoticeProviderGlitch.notifier)
                    .setHidden(hidden);
              } catch (_) {
                if (context.mounted) toastSaveFailedGlitch(context);
              }
            },
    );
  }
}
