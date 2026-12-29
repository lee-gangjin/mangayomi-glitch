import 'dart:async';
import 'dart:io';

import 'package:bot_toast/bot_toast.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/library_update_concurrency_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/app_settings_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/settings_glitch.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/library/widgets/library_update_runner.dart';
import 'package:mangayomi/router/router.dart';
import 'package:mangayomi/services/library_updater.dart';
import 'package:mangayomi/services/update_errors_provider.dart';
import 'package:material_ui/material_ui.dart';

class _Store extends LibraryUpdateConfigStoreGlitch {
  _Store(this.config) : super(() async => Directory.systemTemp);
  final LibraryUpdateConfigGlitch config;

  @override
  Future<LibraryUpdateConfigGlitch> load() async => config;
}

class _Updater extends LibraryUpdateNotifier {
  final gate = Completer<void>();

  @override
  Future<LibraryUpdateResult> runUpdate({
    required List<Manga> mangaList,
    required String itemtype,
    bool wholeLibrary = false,
    bool bypassSmartSkip = false,
    void Function(int done, int failed, int total)? onProgress,
  }) async {
    onProgress?.call(1, 0, 1);
    await gate.future;
    return LibraryUpdateResult(
      failures: [UpdateError(mangaId: 1, name: 'a', error: 'e')],
    );
  }
}

class _Errors extends UpdateErrorsNotifier {
  @override
  List<UpdateError> build() => const [];

  @override
  void set(List<UpdateError> errors) {}
}

void main() {
  test(
    'hide toast is stored with the config and synced under its own key',
    () async {
      final dir = Directory.systemTemp.createTempSync('library_update_toast');
      addTearDown(() => dir.deleteSync(recursive: true));
      final store = LibraryUpdateConfigStoreGlitch(() async => dir);
      expect((await store.load()).hideToast, isFalse);
      await store.save(const LibraryUpdateConfigGlitch(hideToast: true));
      expect((await store.load()).hideToast, isTrue);
      expect(
        validLiveSyncSettingGlitch(
          'library_update',
          const LibraryUpdateConfigGlitch(hideToast: true).toJson(),
        ),
        isTrue,
      );
      const key = 'client.library_update_hide_toast';
      expect(liveSyncSettingKeysGlitch, contains(key));
      expect(validLiveSyncSettingGlitch(key, true), isTrue);
      expect(validLiveSyncSettingGlitch(key, 1), isFalse);
    },
  );

  for (final hide in [false, true]) {
    testWidgets('library update toast hidden: $hide', (tester) async {
      final updater = _Updater();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            libraryUpdateConfigGlitchProvider.overrideWith(
              () => LibraryUpdateConfigNotifierGlitch(
                _Store(LibraryUpdateConfigGlitch(hideToast: hide)),
              ),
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
            home: Consumer(
              builder: (context, ref, _) {
                ref.watch(libraryUpdateConfigGlitchProvider);
                return TextButton(
                  onPressed: () => updateLibrary(
                    ref: ref,
                    context: context,
                    mangaList: [
                      Manga(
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
                      ),
                    ],
                    itemType: ItemType.manga,
                  ),
                  child: const Text('go'),
                );
              },
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.text('go'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        find.textContaining('Updating library'),
        hide ? findsNothing : findsWidgets,
      );
      updater.gate.complete();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(
        find.textContaining("couldn't be updated"),
        hide ? findsNothing : findsOneWidget,
      );
      BotToast.cleanAll();
      await tester.pump(const Duration(milliseconds: 300));
    });
  }
}
