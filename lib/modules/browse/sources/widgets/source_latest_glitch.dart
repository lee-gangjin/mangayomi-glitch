import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/providers/browse_layout_glitch.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/source_repository.dart';

bool swapPopularLatestGlitch(BuildContext context) =>
    ProviderScope.containerOf(
      context,
      listen: false,
    ).read(browseLayoutProviderGlitch).value?[swapPopularLatestKeyGlitch] ==
    true;

String sourceLatestLabelGlitch(BuildContext context, WidgetRef ref) =>
    ref.watch(browseLayoutProviderGlitch).value?[swapPopularLatestKeyGlitch] ==
        true
    ? context.l10n.popular
    : context.l10n.latest;

void openSourceLatestGlitch(
  BuildContext context,
  Source source,
  ItemType type,
) {
  if (source.name != 'local' || source.lang != '') {
    sourceRepository.markLastUsed(type, source.id);
  }
  context.push(
    '/mangaHome',
    extra: (source, !swapPopularLatestGlitch(context)),
  );
}
