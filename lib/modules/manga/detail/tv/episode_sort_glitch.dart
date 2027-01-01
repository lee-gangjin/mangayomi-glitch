import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/modules/manga/detail/providers/state_providers.dart';
import 'package:mangayomi/providers/l10n_providers.dart';

class EpisodeSortGlitch extends ConsumerWidget {
  const EpisodeSortGlitch({super.key, required this.mangaId});
  final int mangaId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = sortChapterStateProvider(mangaId: mangaId);
    final sort = ref.watch(provider);
    return TextButton.icon(
      icon: Icon(
        sort.reverse == true ? Icons.arrow_upward : Icons.arrow_downward,
      ),
      label: Text(
        sort.reverse == true
            ? context.l10n.sort_ascending
            : context.l10n.sort_descending,
      ),
      onPressed: () => ref
          .read(provider.notifier)
          .update(
            sort.index == 1 ? sort.reverse == true : sort.reverse != true,
            1,
          ),
    );
  }
}
