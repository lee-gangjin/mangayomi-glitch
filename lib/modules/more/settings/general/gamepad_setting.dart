import 'package:flutter/widgets.dart';
import 'package:mangayomi/utils/locale_glitch.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/services/gamepad/settings.dart';
import 'package:shiori/shiori.dart';

class GamepadSetting extends StatelessWidget {
  const GamepadSetting({super.key});

  @override
  Widget build(BuildContext context) => GamepadSettings.supported
      ? ValueListenableBuilder(
          valueListenable: GamepadSettings.enabled,
          builder: (context, enabled, _) => ShioriSwitchRow(
            title: context.koGlitch ? '게임패드 직접 입력' : 'Direct gamepad input',
            value: enabled,
            onChanged: (value) async {
              try {
                await GamepadSettings.save(value);
              } catch (error) {
                if (context.mounted) toastError(error.toString());
              }
            },
          ),
        )
      : const SizedBox.shrink();
}
