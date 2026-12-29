import 'dart:async';

import 'package:bot_toast/bot_toast.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/modules/library/widgets/tv_library_refresh_glitch.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/library/providers/isar_providers.dart';
import 'package:mangayomi/router/router.dart';
import 'package:mangayomi/services/library_updater.dart';
import 'package:mangayomi/services/update_errors_provider.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';

class _Updater extends LibraryUpdateNotifier {
  final calls = <(List<Manga>, String)>[];
  Completer<void>? gate;

  @override
  Future<LibraryUpdateResult> runUpdate({
    required List<Manga> mangaList,
    required String itemtype,
    bool wholeLibrary = false,
    bool bypassSmartSkip = false,
    void Function(int done, int failed, int total)? onProgress,
  }) async {
    calls.add((mangaList, itemtype));
    await gate?.future;
    return const LibraryUpdateResult();
  }
}

class _Errors extends UpdateErrorsNotifier {
  @override
  List<UpdateError> build() => const [];

  @override
  void set(List<UpdateError> errors) {}
}

void main() {
  tearDown(() => debugIsTvOverride = null);

  testWidgets('the TV refresh button is reached by d-pad and runs one update', (
    tester,
  ) async {
    debugIsTvOverride = true;
    final updater = _Updater()..gate = Completer<void>();
    final anime = Manga(
      source: 's',
      sourceId: 1,
      author: '',
      artist: '',
      genre: const [],
      imageUrl: '',
      lang: 'ko',
      link: '',
      name: 'a',
      status: Status.unknown,
      description: '',
      itemType: ItemType.anime,
      favorite: true,
    );
    const buttonKey = Key('refresh');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          getAllMangaStreamProvider.overrideWith(
            (ref, args) => Stream.value([anime]),
          ),
          libraryUpdateProvider.overrideWith(() => updater),
          updateErrorsProvider.overrideWith(_Errors.new),
        ],
        child: MaterialApp(
          navigatorKey: navigatorKey,
          builder: BotToastInit(),
          navigatorObservers: [BotToastNavigatorObserver()],
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Row(
              children: [
                ElevatedButton(
                  autofocus: true,
                  onPressed: () {},
                  child: const Text('neighbour'),
                ),
                const TvLibraryRefreshGlitch(buttonKey: buttonKey),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    bool focused() => Focus.of(tester.element(find.byKey(buttonKey))).hasFocus;
    expect(focused(), isFalse);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(focused(), isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(updater.calls.length, 1);
    expect(updater.calls.single.$1.single.name, 'a');
    expect(updater.calls.single.$2, 'Anime');

    updater.gate!.complete();
    await tester.pump(const Duration(seconds: 2));
    BotToast.cleanAll();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(focused(), isFalse);
  });
}
