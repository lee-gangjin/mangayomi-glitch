import 'package:mangayomi/utils/locale_glitch.dart';
import 'package:shiori/shiori.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/utils/toast_glitch.dart';

import 'package:mangayomi/services/upscale/upscale_limit_glitch.dart';
export 'package:mangayomi/services/upscale/upscale_limit_glitch.dart';

class UpscaleMaxPixelsTileGlitch extends ConsumerWidget {
  const UpscaleMaxPixelsTileGlitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ko = context.koGlitch;
    final value = ref.watch(upscaleLimitGlitchProvider);
    final title = ko ? '업스케일 최대 픽셀' : 'Upscale pixel limit';
    return ShioriSettingRow(
      title: title,
      trailing: Text(formatPixelsGlitch(value)),
      onTap: () async {
        var text = value.toString();
        final entered = await showDialog<int>(
          context: context,
          builder: (context) => ShioriDialog(
            title: title,
            content: TextFormField(
              initialValue: text,
              onChanged: (next) => text = next,
              autofocus: true,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                helperText: ko
                    ? '가로 × 세로, ${formatPixelsGlitch(upscaleMaxPixelsMinGlitch)}'
                          ' ~ ${formatPixelsGlitch(upscaleMaxPixelsMaxGlitch)}'
                    : 'width × height, ${formatPixelsGlitch(upscaleMaxPixelsMinGlitch)}'
                          ' to ${formatPixelsGlitch(upscaleMaxPixelsMaxGlitch)}',
              ),
            ),
            actions: [
              ShioriButton.quiet(
                onPressed: () =>
                    Navigator.pop(context, upscaleMaxPixelsDefaultGlitch),
                label: ko ? '기본값' : 'Default',
              ),
              ShioriButton.quiet(
                onPressed: () => Navigator.pop(context),
                label: ko ? '취소' : 'Cancel',
              ),
              ShioriButton(
                onPressed: () => Navigator.pop(
                  context,
                  int.tryParse(text.replaceAll(',', '').trim()),
                ),
                label: ko ? '저장' : 'Save',
              ),
            ],
          ),
        );
        if (entered == null || !context.mounted) return;
        try {
          await ref.read(upscaleLimitGlitchProvider.notifier).set(entered);
        } catch (_) {
          if (context.mounted) {
            toastSaveFailedGlitch(context);
          }
        }
      },
    );
  }
}
