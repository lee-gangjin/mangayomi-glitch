import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/glitch/providers/browse_layout_glitch.dart';
import 'package:mangayomi/glitch/utils/toast_glitch.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/browse/sources/widgets/source_list_tile.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/utils/language.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/utils/platform_utils.dart';

class BrowseRecentTileGlitch extends ConsumerWidget {
  const BrowseRecentTileGlitch({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(browseLayoutProviderGlitch);
    final ko = context.koGlitch;
    return ShioriSwitchRow(
      title: ko ? '탐색 최근 사용 숨기기' : 'Hide recently used sources',
      value: value.value?['hideRecent'] == true,
      onChanged: !value.hasValue
          ? null
          : (hidden) async {
              try {
                await ref
                    .read(browseLayoutProviderGlitch.notifier)
                    .setHidden(hidden);
              } catch (_) {
                if (context.mounted) toastSaveFailedGlitch(context);
              }
            },
    );
  }
}

class BrowseSwapPopularLatestTileGlitch extends ConsumerWidget {
  const BrowseSwapPopularLatestTileGlitch({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(browseLayoutProviderGlitch);
    final ko = context.koGlitch;
    return ShioriSwitchRow(
      title: ko ? '인기 - 최신 전환' : 'Swap popular and latest',
      value: value.value?[swapPopularLatestKeyGlitch] == true,
      onChanged: !value.hasValue
          ? null
          : (swap) async {
              try {
                await ref
                    .read(browseLayoutProviderGlitch.notifier)
                    .setSwapPopularLatest(swap);
              } catch (_) {
                if (context.mounted) toastSaveFailedGlitch(context);
              }
            },
    );
  }
}

class SourceLayoutGlitch extends ConsumerWidget {
  const SourceLayoutGlitch({
    super.key,
    required this.entries,
    required this.itemType,
  });
  final List<Source> entries;
  final ItemType itemType;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ko = context.koGlitch;
    final settings = ref.watch(browseLayoutProviderGlitch);
    final order =
        (settings.value ?? defaultBrowseLayoutGlitch)[itemType.name] as List;
    final sources = orderedBrowseSourcesGlitch(entries, order);
    final languages =
        entries.map((s) => (s.lang ?? '').toLowerCase()).toSet().toList()
          ..sort();
    Future<void> save(Future<void> Function() action) async {
      try {
        await action();
      } catch (_) {
        if (context.mounted) toastSaveFailedGlitch(context);
      }
    }

    void reorder(int oldIndex, int newIndex) {
      final changed = [...sources];
      changed.insert(newIndex, changed.removeAt(oldIndex));
      save(
        () => ref
            .read(browseLayoutProviderGlitch.notifier)
            .setOrder(itemType, changed.map(browseSourceKeyGlitch).toList()),
      );
    }

    return ReorderableListView.builder(
      buildDefaultDragHandles: false,
      header: Column(
        children: [
          const BrowseRecentTileGlitch(),
          for (final language in languages)
            ShioriSwitchRow(
              title: languageName(context, language),
              value: entries.any(
                (s) =>
                    (s.lang ?? '').toLowerCase() == language &&
                    s.isActive == true,
              ),
              onChanged: (active) => save(
                () => sourceRepository.putAll([
                  for (final source in entries)
                    if ((source.lang ?? '').toLowerCase() == language)
                      source
                        ..isActive = active
                        ..updatedAt = DateTime.now().millisecondsSinceEpoch,
                ]),
              ),
            ),
          ShioriSettingRow(
            title: ko ? '소스 표시 및 순서' : 'Source visibility and order',
            trailing: ShioriButton.quiet(
              onPressed: !settings.hasValue || order.isEmpty
                  ? null
                  : () => save(
                      () => ref
                          .read(browseLayoutProviderGlitch.notifier)
                          .setOrder(itemType, []),
                    ),
              label: ko ? '기본 순서' : 'Reset order',
            ),
          ),
        ],
      ),
      itemCount: sources.length,
      onReorderItem: reorder,
      itemBuilder: (context, index) {
        final source = sources[index];
        return Row(
          key: ValueKey(browseSourceKeyGlitch(source)),
          children: [
            Expanded(
              child: CheckboxListTile(
                secondary: SourceIcon(iconUrl: source.iconUrl),
                title: Text(source.name ?? ''),
                subtitle: Text(
                  languageName(context, (source.lang ?? '').toLowerCase()),
                ),
                value: source.isAdded == true,
                onChanged: source.isActive != true
                    ? null
                    : (visible) => save(
                        () => sourceRepository.save(
                          source..isAdded = visible == true,
                        ),
                      ),
              ),
            ),
            if (settings.hasValue && isTv) ...[
              IconButton(
                tooltip: ko ? '위로' : 'Move up',
                onPressed: index == 0 ? null : () => reorder(index, index - 1),
                icon: const Icon(Symbols.arrow_upward_rounded),
              ),
              IconButton(
                tooltip: ko ? '아래로' : 'Move down',
                onPressed: index == sources.length - 1
                    ? null
                    : () => reorder(index, index + 1),
                icon: const Icon(Symbols.arrow_downward_rounded),
              ),
            ],
            if (settings.hasValue && !isTv)
              ReorderableDragStartListener(
                index: index,
                child: const ColoredBox(
                  color: Colors.transparent,
                  child: Padding(
                    padding: EdgeInsets.all(ShioriSpace.s16),
                    child: Icon(Symbols.drag_handle_rounded),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
