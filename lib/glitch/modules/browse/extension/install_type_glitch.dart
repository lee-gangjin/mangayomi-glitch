import 'package:flutter/widgets.dart';
import 'package:mangayomi/glitch/services/extension_repositories_glitch.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:shiori/shiori.dart';

Future<ItemType?> installTypeGlitch(BuildContext context, Source source) async {
  if (!source.unclassifiedGlitch || source.isAdded == true) {
    return source.itemType;
  }
  final l = context.l10n;
  return showShioriChoice<ItemType>(
    context,
    title: l.type,
    options: [
      ShioriChoice(ItemType.manga, l.manga),
      ShioriChoice(ItemType.anime, l.anime),
      if (runnableGlitch(source, ItemType.novel))
        ShioriChoice(ItemType.novel, l.novel),
    ],
  );
}
