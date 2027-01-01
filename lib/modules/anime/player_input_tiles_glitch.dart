import 'package:mangayomi/utils/locale_glitch.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/providers/player_input_glitch.dart';
import 'package:mangayomi/utils/toast_glitch.dart';

class PlayerInputTilesGlitch extends ConsumerWidget {
  const PlayerInputTilesGlitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ko = context.koGlitch;
    final value =
        ref.watch(playerInputProviderGlitch).asData?.value ??
        PlayerInputGlitch.current;
    Future<void> save({bool? clickControls, int? seekSeconds}) async {
      try {
        await ref
            .read(playerInputProviderGlitch.notifier)
            .set(clickControls: clickControls, seekSeconds: seekSeconds);
      } catch (_) {
        if (context.mounted) toastSaveFailedGlitch(context);
      }
    }

    return Column(
      children: [
        ShioriSwitchRow(
          title: ko ? '클릭으로 컨트롤 표시' : 'Show controls on click',
          value: value.clickControls,
          onChanged: (v) => save(clickControls: v),
        ),
        ShioriSettingRow(
          title: ko ? '방향키 탐색 간격' : 'Arrow key seek interval',
          trailing: Text(
            ko ? '${value.seekSeconds}초' : '${value.seekSeconds} s',
          ),
          onTap: () async {
            final text = await showShioriPrompt(
              context,
              title: ko ? '방향키 탐색 간격' : 'Arrow key seek interval',
              confirmLabel: ko ? '확인' : 'OK',
              initialValue: '${value.seekSeconds}',
              message: ko
                  ? '1–$playerSeekMaxSecondsGlitch초'
                  : '1–$playerSeekMaxSecondsGlitch s',
              keyboardType: TextInputType.number,
              validator: (text) =>
                  validPlayerSeekSecondsGlitch(int.tryParse(text.trim()))
                  ? null
                  : (ko
                        ? '1–$playerSeekMaxSecondsGlitch초'
                        : '1–$playerSeekMaxSecondsGlitch s'),
            );
            final seconds = text == null ? null : int.parse(text.trim());
            if (seconds != null && context.mounted) {
              await save(seekSeconds: seconds);
            }
          },
        ),
      ],
    );
  }
}
