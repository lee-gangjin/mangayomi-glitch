import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/library/providers/hidden_categories_glitch.dart';
import 'package:mangayomi/modules/more/categories/providers/isar_providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

/// Filter-sheet controls for toggling hidden categories and narrowing the
/// library to specific categories only (tag-like filtering).
class LibraryCategoryFilterControlsGlitch extends ConsumerWidget {
  const LibraryCategoryFilterControlsGlitch({
    super.key,
    required this.itemType,
  });

  final ItemType itemType;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final categories =
        ref
            .watch(getMangaCategorieStreamProvider(itemType: itemType))
            .asData
            ?.value ??
        const <Category>[];
    final sorted = [...categories]
      ..sort((a, b) => (a.pos ?? 0).compareTo(b.pos ?? 0));
    final hiddenIds = hiddenCategoryIdsGlitch(sorted);
    final showHidden = ref.watch(showHiddenCategoriesGlitchProvider);
    final onlyIds = ref.watch(onlyCategoryIdsGlitchProvider(itemType));

    final selectable = sorted
        .where((c) => c.id != null && (showHidden || !(c.hide ?? false)))
        .toList();
    if (hiddenIds.isEmpty &&
        !showHidden &&
        selectable.isEmpty &&
        onlyIds.isEmpty) {
      return const SizedBox.shrink();
    }

    final selectedNames = [
      for (final c in sorted)
        if (c.id != null && onlyIds.contains(c.id)) c.name ?? '',
    ].where((name) => name.isNotEmpty).toList();

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (hiddenIds.isNotEmpty || showHidden)
          ShioriSwitchRow(
            title: '숨긴 카테고리 표시',
            subtitle: hiddenIds.isEmpty
                ? '재시작 시 자동으로 다시 숨겨집니다'
                : '숨긴 카테고리 ${hiddenIds.length}개 (재시작 시 자동 숨김)',
            value: showHidden,
            onChanged: (on) => setShowHiddenCategoriesGlitch(ref, on),
          ),
        if (selectable.isNotEmpty || onlyIds.isNotEmpty)
          ShioriSettingRow(
            icon: Symbols.label_rounded,
            title: '특정 카테고리만 보기',
            subtitle: onlyIds.isEmpty
                ? '전체'
                : selectedNames.isEmpty
                ? '${onlyIds.length}개 선택됨'
                : selectedNames.join(', '),
            onTap: () async {
              final picked = await showShioriMultiChoice<int>(
                context,
                title: '특정 카테고리만 보기',
                confirmLabel: '적용',
                selected: onlyIds,
                options: [
                  for (final c in selectable)
                    ShioriChoice(
                      c.id!,
                      (c.hide ?? false)
                          ? '${c.name ?? ''} (숨김)'
                          : (c.name ?? ''),
                    ),
                ],
              );
              if (picked == null) return;
              ref
                  .read(onlyCategoryIdsGlitchProvider(itemType).notifier)
                  .set(picked);
            },
          ),
      ],
    );
  }
}

/// Active dismissible chips shown under the library header when hidden
/// categories are temporarily revealed or "only selected categories" is on.
class LibraryCategoryActiveChipsGlitch extends ConsumerWidget {
  const LibraryCategoryActiveChipsGlitch({super.key, required this.itemType});

  final ItemType itemType;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final showHidden = ref.watch(showHiddenCategoriesGlitchProvider);
    final onlyIds = ref.watch(onlyCategoryIdsGlitchProvider(itemType));
    if (!showHidden && onlyIds.isEmpty) return const SizedBox.shrink();

    final categories =
        ref
            .watch(getMangaCategorieStreamProvider(itemType: itemType))
            .asData
            ?.value ??
        const <Category>[];
    final names = [
      for (final c in categories)
        if (c.id != null && onlyIds.contains(c.id)) c.name ?? '',
    ].where((name) => name.isNotEmpty).toList();
    final onlyLabel = names.isNotEmpty && names.length <= 2
        ? '카테고리: ${names.join(', ')}'
        : '카테고리 ${onlyIds.length}개만';

    final accent = context.shiori.color.accentInk;
    return SizedBox(
      height: context.shiori.density.minTarget,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: ShioriSpace.s16),
        children: [
          if (showHidden)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: ShioriSpace.s8),
              child: InputChip(
                avatar: Icon(Symbols.visibility_rounded, color: accent),
                label: const Text('숨김 표시 중'),
                deleteButtonTooltipMessage: '숨기기',
                onDeleted: () => setShowHiddenCategoriesGlitch(ref, false),
              ),
            ),
          if (onlyIds.isNotEmpty)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: ShioriSpace.s8),
              child: InputChip(
                avatar: Icon(Symbols.label_rounded, color: accent),
                label: Text(onlyLabel),
                deleteButtonTooltipMessage: '필터 해제',
                onDeleted: () => ref
                    .read(onlyCategoryIdsGlitchProvider(itemType).notifier)
                    .clear(),
              ),
            ),
        ],
      ),
    );
  }
}
