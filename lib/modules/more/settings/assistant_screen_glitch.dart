import 'package:mangayomi/utils/locale_glitch.dart';
import 'package:mangayomi/utils/platform_utils.dart';

import 'assistant_admin_screen_glitch.dart';

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/modules/manga/reader/remote_upscale_glitch.dart';
import 'package:mangayomi/modules/more/widgets/list_tile_widget.dart';

class GlitchAssistantTile extends StatelessWidget {
  const GlitchAssistantTile({super.key});

  @override
  Widget build(BuildContext context) => ListTileWidget(
    title: context.koGlitch ? '글리치 어시스턴트' : 'Glitch Assistant',
    icon: Symbols.dns_rounded,
    onTap: () => context.push('/glitchAssistant'),
  );
}

class GlitchAssistantScreen extends StatelessWidget {
  const GlitchAssistantScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final ko = context.koGlitch;
    return Scaffold(
      appBar: AppBar(title: Text(ko ? '글리치 어시스턴트' : 'Glitch Assistant')),
      body: SingleChildScrollView(
        padding: pageInsets(context),
        child: Column(
          children: [
            ShioriSettingsGroup(
              title: ko ? '서버' : 'Server',
              children: [
                const RemoteUpscaleServerTilesGlitch(),
                ShioriSettingRow(
                  title: ko ? '원격 설정' : 'Remote settings',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const AssistantAdminScreenGlitch(),
                    ),
                  ),
                ),
              ],
            ),
            ShioriSettingsGroup(
              title: ko ? '업스케일' : 'Upscale',
              children: const [RemoteUpscaleModelTilesGlitch()],
            ),
          ],
        ),
      ),
    );
  }
}
