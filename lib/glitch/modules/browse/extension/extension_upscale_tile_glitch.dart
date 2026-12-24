import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/glitch/services/extension_upscale_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/upscale_choice_glitch.dart';
import 'package:mangayomi/glitch/utils/toast_glitch.dart';
import 'package:shiori/shiori.dart';

class ExtensionUpscaleTileGlitch<T extends UpscaleChoiceGlitch>
    extends ConsumerWidget {
  const ExtensionUpscaleTileGlitch({
    super.key,
    required this.sourceId,
    required this.provider,
    required this.choices,
    this.inherited,
  });

  final int sourceId;
  final AsyncNotifierProvider<ExtensionUpscaleSettingGlitch<T>, Map<int, T>>
  provider;
  final List<T> choices;
  final T? inherited;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ko = context.koGlitch;
    final setting = ref.watch(provider);
    final mode = setting.asData?.value[sourceId];
    final supported = choices.contains(mode);
    final fallback = inherited;
    final useDefault = fallback == null
        ? ko
              ? '글리치 기본값 사용'
              : 'Use Glitch default'
        : '${ko ? '기본값' : 'Default'} (${fallback.title(ko)})';
    return ShioriValueRow<String>(
      title: ko ? '확장 기본 업스케일' : 'Extension default upscale',
      value: !supported && fallback != null
          ? 'default'
          : mode?.name ?? 'default',
      options: [
        ShioriChoice('default', useDefault),
        if (mode != null && !supported && fallback == null)
          ShioriChoice(
            mode.name,
            '${mode.title(ko)} (${ko ? '저장된 설정' : 'Saved setting'})',
          ),
        for (final option in choices)
          ShioriChoice(option.name, option.title(ko)),
      ],
      onChanged: !setting.hasValue
          ? null
          : (value) async {
              try {
                await ref
                    .read(provider.notifier)
                    .setMode(
                      sourceId,
                      choices
                          .where((option) => option.name == value)
                          .firstOrNull,
                    );
              } catch (_) {
                if (context.mounted) toastSaveFailedGlitch(context);
              }
            },
    );
  }
}
