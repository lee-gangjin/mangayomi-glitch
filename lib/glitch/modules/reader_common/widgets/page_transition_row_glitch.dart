import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/glitch/providers/page_curl_glitch.dart';
import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:mangayomi/glitch/utils/toast_glitch.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class PageTransitionRowGlitch extends ConsumerWidget {
  const PageTransitionRowGlitch({
    super.key,
    required this.mode,
    this.novel = false,
  });
  final ReaderMode mode;
  final bool novel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (novel && mode != ReaderMode.ltr) return const SizedBox.shrink();
    final ko = context.koGlitch;
    final style = ref.watch(readerTransitionGlitch(mode, novel: novel));
    final flipbook = mode.isHorizontalPaged && !ShioriMotion.reducedOf(context);
    return ShioriValueRow<PageTransitionGlitch>(
      title: ko ? '페이지 전환 방식' : 'Page transition',
      value: !flipbook && style == PageTransitionGlitch.flipbook
          ? PageTransitionGlitch.animation
          : style,
      options: [
        ShioriChoice(PageTransitionGlitch.off, ko ? '끄기' : 'Off'),
        ShioriChoice(
          PageTransitionGlitch.animation,
          ko ? '애니메이션' : 'Animation',
        ),
        if (flipbook)
          ShioriChoice(PageTransitionGlitch.flipbook, ko ? '플립북' : 'Flipbook'),
      ],
      onChanged: (value) async {
        if (!context.mounted) return;
        try {
          await ref
              .read(pageCurlProviderGlitch.notifier)
              .select(value, novel: novel, mode: mode);
        } catch (_) {
          if (context.mounted) toastSaveFailedGlitch(context);
        }
      },
    );
  }
}
