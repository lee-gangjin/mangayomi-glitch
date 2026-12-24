import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/glitch/services/custom_fonts_glitch.dart';
import 'package:mangayomi/glitch/utils/toast_glitch.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';

class CustomFontsTileGlitch extends StatelessWidget {
  const CustomFontsTileGlitch({super.key});

  @override
  Widget build(BuildContext context) {
    final ko = context.koGlitch;
    return ShioriSettingRow(
      key: const ValueKey('glitch-custom-fonts'),
      title: ko ? '커스텀 폰트' : 'Custom fonts',
      onTap: () => context.push('/glitchCustomFonts'),
    );
  }
}

class CustomFontsScreenGlitch extends ConsumerWidget {
  const CustomFontsScreenGlitch({super.key});

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: CustomFontsGlitch.extensions,
    );
    final path = picked.singleOrNull?.path;
    if (path == null) return;
    try {
      await ref.read(customFontsProviderGlitch.notifier).add(path);
    } catch (error, stack) {
      toastError(error, stack: stack, source: 'glitch-custom-fonts');
    }
  }

  Future<void> _remove(BuildContext context, WidgetRef ref, String id) async {
    try {
      await ref.read(customFontsProviderGlitch.notifier).remove(id);
    } catch (_) {
      if (context.mounted) toastSaveFailedGlitch(context);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ko = context.koGlitch;
    final fonts =
        ref.watch(customFontsProviderGlitch).asData?.value ?? const [];
    return Scaffold(
      appBar: AppBar(title: Text(ko ? '커스텀 폰트' : 'Custom fonts')),
      body: SingleChildScrollView(
        padding: pageInsets(context),
        child: Column(
          children: [
            ShioriSettingsGroup(
              title: ko ? '폰트' : 'Fonts',
              children: [
                ShioriSettingRow(
                  key: const ValueKey('glitch-custom-fonts-add'),
                  title: ko ? '폰트 추가' : 'Add font',
                  icon: Symbols.add_rounded,
                  onTap: () => _add(context, ref),
                ),
                for (final font in fonts)
                  ShioriSettingRow(
                    key: ValueKey('glitch-custom-font-${font.id}'),
                    title: font.label,
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          ko ? '가나다 Abc' : 'Abc 123',
                          style: context.shiori.text.row.copyWith(
                            fontFamily: font.family,
                          ),
                        ),
                        IconButton(
                          tooltip: ko ? '삭제' : 'Delete',
                          icon: const Icon(Symbols.delete_rounded),
                          onPressed: () => _remove(context, ref, font.id),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
