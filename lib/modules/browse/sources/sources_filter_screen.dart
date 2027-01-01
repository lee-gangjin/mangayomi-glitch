import 'package:mangayomi/modules/browse/sources/source_layout_glitch.dart'; // GLITCH
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/more/settings/browse/providers/browse_state_provider.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/utils/platform_utils.dart';

class SourcesFilterScreen extends ConsumerWidget {
  final ItemType itemType;
  const SourcesFilterScreen({required this.itemType, super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = l10nLocalizations(context)!;
    final showNSFW = ref.watch(showNSFWStateProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.sources)),
      body: Padding(
        // Same inset as the other TV list screens; zero off-TV.
        padding: const EdgeInsets.only(top: ShioriSpace.s12).add(tvPageInsets),
        child: StreamBuilder(
          stream: sourceRepository.watchWithCodeByItemType(itemType),
          builder: (context, snapshot) {
            if (snapshot.hasData && snapshot.data!.isNotEmpty) {
              final entries = snapshot.data!
                  .where((e) => showNSFW || !(e.isNsfw ?? false))
                  .toList();
              return SourceLayoutGlitch(entries: entries, itemType: itemType); // GLITCH
            }
            if (snapshot.hasData) {
              return ShioriEmptyState(
                icon: Symbols.extension_rounded,
                title: l10n.no_sources_installed,
                compact: true,
              );
            }
            return const ShioriLoading();
          },
        ),
      ),
    );
  }
}
