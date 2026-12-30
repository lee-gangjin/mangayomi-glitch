import 'package:mangayomi/glitch/modules/main_view/menu_always_glitch.dart';
import 'package:mangayomi/glitch/providers/chrome_options_glitch.dart';
import 'package:mangayomi/glitch/utils/duo_glitch.dart';

import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:shiori/shiori.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/glitch/services/reader_keys_glitch.dart';
import 'package:mangayomi/glitch/utils/toast_glitch.dart';

class ReaderKeysTilesGlitch extends ConsumerWidget {
  const ReaderKeysTilesGlitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ko = context.koGlitch;
    final config = ref.watch(readerKeysConfigGlitchProvider);
    final notifier = ref.read(readerKeysConfigGlitchProvider.notifier);
    Future<void> save({
      bool? volumeKeys,
      bool? invertVolumeKeys,
      int? scrollPixels,
    }) async {
      try {
        await notifier.updateValues(
          volumeKeys: volumeKeys,
          invertVolumeKeys: invertVolumeKeys,
          scrollPixels: scrollPixels,
        );
      } catch (_) {
        if (context.mounted) {
          toastSaveFailedGlitch(context);
        }
      }
    }

    final scrollTitle = ko ? '스크롤 이동 픽셀' : 'Scroll step (px)';
    return Column(
      children: [
        ShioriSwitchRow(
          key: const ValueKey('glitch-reader-keys-volume'),
          title: ko ? '볼륨키로 조작' : 'Volume key navigation',
          value: config.volumeKeys,
          onChanged: (value) => save(volumeKeys: value),
        ),
        ShioriSwitchRow(
          key: const ValueKey('glitch-reader-keys-invert'),
          title: ko ? '볼륨키 조작 반전' : 'Invert volume keys',
          value: config.invertVolumeKeys,
          onChanged: (value) => save(invertVolumeKeys: value),
        ),
        ShioriSettingRow(
          key: const ValueKey('glitch-reader-keys-scroll'),
          title: scrollTitle,
          trailing: Text(
            '${config.scrollPixels}',
            style: Theme.of(context).textTheme.bodyLarge,
          ),
          onTap: () async {
            final text = await showShioriPrompt(
              context,
              title: scrollTitle,
              confirmLabel: ko ? '확인' : 'OK',
              initialValue: '${config.scrollPixels}',
              message:
                  '$readerKeysScrollPixelsMinGlitch–$readerKeysScrollPixelsMaxGlitch',
              keyboardType: TextInputType.number,
              validator: (text) {
                final value = int.tryParse(text.trim());
                return value != null &&
                        value >= readerKeysScrollPixelsMinGlitch &&
                        value <= readerKeysScrollPixelsMaxGlitch
                    ? null
                    : '$readerKeysScrollPixelsMinGlitch–$readerKeysScrollPixelsMaxGlitch';
              },
            );
            final value = text == null ? null : int.parse(text.trim());
            if (value != null) await save(scrollPixels: value);
          },
        ),
      ],
    );
  }
}

class ReaderInputGlitch extends StatelessWidget {
  const ReaderInputGlitch({super.key, this.inReader = true});
  final bool inReader;
  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (inReader && DuoGlitch.current)
        const ChromeOptionTileGlitch(ChromeOptionGlitch.duoReaderRail),
      if (ReaderVolumeKeyChannelGlitch.supported) const ReaderKeysTilesGlitch(),
    ],
  );
}
