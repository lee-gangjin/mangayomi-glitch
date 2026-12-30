import 'package:shiori/shiori.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/modules/more/providers/incognito_mode_state_provider.dart';
import 'package:mangayomi/modules/more/widgets/list_tile_widget.dart';
import 'package:mangayomi/providers/l10n_providers.dart';

class IncognitoModeWidget extends ConsumerWidget {
  const IncognitoModeWidget({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = l10nLocalizations(context);
    final incognitoMode = ref.watch(incognitoModeStateProvider);
    return ListTileWidget(
      // GLITCH
      onTap: () => ref
          .read(incognitoModeStateProvider.notifier)
          .setIncognitoMode(!incognitoMode),
      icon: Symbols.eyeglasses_rounded,
      subtitle: l10n!.incognito_mode_description,
      title: l10n.incognito_mode,
      trailing: Switch(
        value: incognitoMode,
        // GLITCH
        onChanged: (value) =>
            ref.read(incognitoModeStateProvider.notifier).setIncognitoMode(value),
      ),
    );
  }
}
