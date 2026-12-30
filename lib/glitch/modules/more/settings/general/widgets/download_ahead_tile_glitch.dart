import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/glitch/providers/download_ahead_glitch.dart';
import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:mangayomi/glitch/utils/toast_glitch.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/more/settings/downloads/providers/downloads_state_provider.dart';
import 'package:material_ui/material_ui.dart';

class DownloadAheadTileGlitch extends ConsumerWidget {
  const DownloadAheadTileGlitch.manga({super.key, this.description})
    : type = ItemType.manga;
  const DownloadAheadTileGlitch.novel({super.key})
    : type = ItemType.novel,
      description = null;
  const DownloadAheadTileGlitch.anime({super.key})
    : type = ItemType.anime,
      description = null;
  final ItemType type;
  final String? description;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ko = context.koGlitch;
    final provider = switch (type) {
      ItemType.novel => novelDownloadAheadProviderGlitch,
      ItemType.anime => animeDownloadAheadProviderGlitch,
      ItemType.manga => null,
    };
    final value = provider == null
        ? ref.watch(downloadAheadWhileReadingStateProvider)
        : ref.watch(provider).asData?.value;
    final title = switch (type) {
      ItemType.manga =>
        ko ? '만화 읽는 중 미리 다운로드' : 'Download ahead while reading manga',
      ItemType.novel =>
        ko ? '소설 읽는 중 미리 다운로드' : 'Download ahead while reading novels',
      ItemType.anime =>
        ko ? '애니 보는 중 미리 다운로드' : 'Download ahead while watching anime',
    };
    return ShioriSettingRow(
      title: title,
      subtitle: value == 0 ? description : null,
      trailing: Text('${value ?? 0}'),
      onTap: value == null
          ? null
          : () async {
              var text = '$value';
              final entered = await showDialog<int>(
                context: context,
                builder: (context) => ShioriDialog(
                  title: title,
                  content: TextFormField(
                    initialValue: text,
                    onChanged: (value) => text = value,
                    autofocus: true,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      helperText: ko
                          ? '0 ~ ${DownloadAheadGlitch.max}, 0은 끄기'
                          : '0 to ${DownloadAheadGlitch.max}, 0 is off',
                    ),
                  ),
                  actions: [
                    ShioriButton.quiet(
                      onPressed: () => Navigator.pop(context),
                      label: ko ? '취소' : 'Cancel',
                    ),
                    ShioriButton(
                      onPressed: () => Navigator.pop(
                        context,
                        int.tryParse(text.trim()) ?? -1,
                      ),
                      label: ko ? '저장' : 'Save',
                    ),
                  ],
                ),
              );
              if (entered == null || !context.mounted) return;
              try {
                if (provider == null) {
                  RangeError.checkValueInInterval(
                    entered,
                    0,
                    DownloadAheadGlitch.max,
                    'value',
                  );
                  ref
                      .read(downloadAheadWhileReadingStateProvider.notifier)
                      .set(entered);
                } else {
                  await ref.read(provider.notifier).set(entered);
                }
              } catch (_) {
                if (context.mounted) toastSaveFailedGlitch(context);
              }
            },
    );
  }
}
