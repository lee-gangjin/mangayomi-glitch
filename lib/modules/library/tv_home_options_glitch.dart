import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/library/providers/isar_providers.dart';
import 'package:mangayomi/modules/widgets/entry_badge_chip.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/utils/platform_utils.dart';

bool tvHomeActiveGlitch(ItemType itemType, [Settings? settings]) =>
    isTv &&
    itemType == ItemType.anime &&
    ((settings ?? settingsRepository.current).tvHomeStyle ?? true);

Widget tvHomeUnusedOptionGlitch(ItemType itemType, Widget option) =>
    tvHomeActiveGlitch(itemType) ? const SizedBox.shrink() : option;

List<Widget> tvCardBadgesGlitch(
  BuildContext context,
  Manga manga,
  int downloaded, [
  Settings? current,
]) {
  final settings = current ?? settingsRepository.current;
  final local =
      (settings.animeLibraryLocalSource ?? false) &&
      (manga.isLocalArchive ?? false);
  final count = (settings.animeLibraryDownloadedChapters ?? false)
      ? downloaded
      : 0;
  final lang = (settings.animeLibraryShowLanguage ?? false)
      ? manga.lang ?? ''
      : '';
  if (!local && count == 0 && lang.isEmpty) return const [];
  return [
    PositionedDirectional(
      top: ShioriSpace.s4,
      end: ShioriSpace.s4,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: ShioriSpace.s4,
        children: [
          if (local) EntryBadgeChip(label: context.l10n.local),
          if (count > 0)
            EntryBadgeChip(
              label: '$count',
              tone: context.shiori.color.downloaded,
            ),
          if (lang.isNotEmpty) EntryBadgeChip(label: lang.toUpperCase()),
        ],
      ),
    ),
  ];
}

String tvPillLabelGlitch(
  BuildContext context,
  String name, [
  Category? category,
]) {
  if (!(settingsRepository.current.animeLibraryShowNumbersOfItems ?? false)) {
    return name;
  }
  final entries = ProviderScope.containerOf(context, listen: false)
      .read(
        getAllMangaStreamProvider(categoryId: null, itemType: ItemType.anime),
      )
      .asData
      ?.value;
  if (entries == null) return name;
  return '$name ${tvPillCountGlitch(entries, category?.id)}';
}

int tvPillCountGlitch(List<Manga> entries, int? category) => category == null
    ? entries.length
    : entries.where((m) => m.categories?.contains(category) ?? false).length;
