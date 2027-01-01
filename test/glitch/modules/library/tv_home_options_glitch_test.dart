import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/library/tv_home_options_glitch.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/widgets/entry_badge_chip.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';

Manga _anime({String? lang, List<int>? categories}) => Manga(
  source: 's',
  sourceId: 1,
  author: '',
  artist: '',
  genre: const [],
  imageUrl: '',
  lang: lang,
  link: '',
  name: 'n',
  status: Status.unknown,
  description: '',
  itemType: ItemType.anime,
  categories: categories,
);

void main() {
  testWidgets('card badges follow the anime library badge options', (
    tester,
  ) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      ),
    );
    final anime = _anime(lang: 'ko');
    expect(tvCardBadgesGlitch(context, anime, 3, Settings()), isEmpty);
    final badges = tvCardBadgesGlitch(
      context,
      anime,
      3,
      Settings()
        ..animeLibraryDownloadedChapters = true
        ..animeLibraryShowLanguage = true,
    );
    await tester.pumpWidget(MaterialApp(home: Stack(children: badges)));
    expect(
      tester
          .widgetList<EntryBadgeChip>(find.byType(EntryBadgeChip))
          .map((chip) => chip.label),
      ['3', 'KO'],
    );
  });

  test('pill counts and the options hidden on the TV home', () {
    final entries = [
      _anime(categories: [1]),
      _anime(categories: [1, 2]),
      _anime(),
    ];
    expect(tvPillCountGlitch(entries, null), 3);
    expect(tvPillCountGlitch(entries, 1), 2);
    expect(tvPillCountGlitch(entries, 9), 0);
    final settings = Settings();
    expect(tvHomeActiveGlitch(ItemType.anime, settings), isFalse);
    debugIsTvOverride = true;
    addTearDown(() => debugIsTvOverride = null);
    expect(tvHomeActiveGlitch(ItemType.anime, settings), isTrue);
    expect(tvHomeActiveGlitch(ItemType.manga, settings), isFalse);
    expect(
      tvHomeActiveGlitch(ItemType.anime, settings..tvHomeStyle = false),
      isFalse,
    );
  });
}
