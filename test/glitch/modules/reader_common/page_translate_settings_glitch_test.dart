import "package:mangayomi/glitch/services/translate/ai_api_glitch.dart";

import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/modules/reader_common/page_translate_settings_glitch.dart';
import 'package:mangayomi/glitch/services/translate/device_ocr_glitch.dart';
import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/glitch/services/live_sync/app_settings_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/settings_glitch.dart';

import '../../services/translate/title_translate_fake_glitch.dart';

class _Setting extends PageTranslateNotifierGlitch {
  _Setting([this.translator = PageTranslateSettingGlitch.translatorPlatform]);
  final String translator;
  @override
  Future<PageTranslateSettingGlitch> build() async =>
      PageTranslateSettingGlitch(enabled: true, translator: translator);
  @override
  Future<void> set(PageTranslateSettingGlitch value) async =>
      state = AsyncData(value);
}

class _BothOnSetting extends PageTranslateNotifierGlitch {
  @override
  Future<PageTranslateSettingGlitch> build() async =>
      const PageTranslateSettingGlitch(
        translator: 'openai',
        compatible: true,
        consistencySummary: true,
      );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'global summary UI disables both-on without rewriting the preference',
    (tester) async {
      final container = ProviderContainer(
        overrides: [
          pageTranslateProviderGlitch.overrideWith(_BothOnSetting.new),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(body: PageTranslateTilesGlitch.common()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final row = tester.widget<ShioriSwitchRow>(
        find.byWidgetPredicate(
          (w) =>
              w is ShioriSwitchRow &&
              w.title == 'Translation consistency summary',
        ),
      );
      expect(row.value, false);
      expect(row.onChanged, isNull);
      expect(
        container
            .read(pageTranslateProviderGlitch)
            .requireValue
            .consistencySummary,
        true,
      );
    },
  );
  test(
    'legacy both-on preferences remain stored and restore after compatibility',
    () {
      final setting = PageTranslateSettingGlitch.fromJson({
        'translator': 'openai',
        'compatible': true,
        'consistencySummary': true,
      });
      expect(setting.effectiveConsistencySummary, false);
      expect(setting.toFileJson()['consistencySummary'], true);
      expect(
        titlePageTranslateGlitch(null, setting).effectiveConsistencySummary,
        false,
      );
      expect(
        titlePageTranslateGlitch(
          setting,
          const PageTranslateSettingGlitch(),
        ).effectiveConsistencySummary,
        false,
      );
      expect(
        setting.copyWith(compatible: false).effectiveConsistencySummary,
        true,
      );
    },
  );
  for (final novel in [false, true]) {
    testWidgets('both-on summary UI preserves preference, novel=$novel', (
      tester,
    ) async {
      final container = ProviderContainer(
        overrides: [
          pageTranslateProviderGlitch.overrideWith(_Setting.new),
          pageTranslateOverrideProviderGlitch(2).overrideWith(
            () => TitleTranslateFakeGlitch(
              2,
              const PageTranslateSettingGlitch(
                enabled: true,
                translator: 'openai',
                compatible: true,
                consistencySummary: true,
              ),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: PageTranslateTilesGlitch(mangaId: 2, novel: novel),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      ShioriSwitchRow row() => tester.widget<ShioriSwitchRow>(
        find.byWidgetPredicate(
          (w) =>
              w is ShioriSwitchRow &&
              w.title == 'Translation consistency summary',
        ),
      );
      expect(row().value, false);
      expect(row().onChanged, isNull);
      await container
          .read(pageTranslateOverrideProviderGlitch(2).notifier)
          .set(
            const PageTranslateSettingGlitch(
              enabled: true,
              translator: 'openai',
              compatible: false,
              consistencySummary: true,
            ),
          );
      await tester.pumpAndSettle();
      expect(row().value, true);
      expect(row().onChanged, isNotNull);
      await container
          .read(pageTranslateOverrideProviderGlitch(2).notifier)
          .set(
            const PageTranslateSettingGlitch(
              enabled: true,
              consistencySummary: true,
            ),
          );
      await tester.pumpAndSettle();
      expect(find.text('Translation consistency summary'), findsNothing);
      expect(
        container
            .read(pageTranslateOverrideProviderGlitch(2))
            .requireValue!
            .consistencySummary,
        true,
      );
    });
  }
  for (final provider in [
    PageTranslateSettingGlitch.legacyApple,
    PageTranslateSettingGlitch.translatorPlatform,
    ...retiredTranslatorsGlitch.keys,
  ]) {
    final platform =
        provider == PageTranslateSettingGlitch.legacyApple ||
        provider == PageTranslateSettingGlitch.translatorPlatform;
    for (final scope in [
      'global',
      if (provider == PageTranslateSettingGlitch.legacyApple) ...[
        'manga',
        'novel',
        'inherited novel',
      ],
    ]) {
      testWidgets(
        'unavailable $provider selection remains unavailable until explicit reselection $scope',
        (tester) async {
          final expected = PageTranslateSettingGlitch(translator: provider)
              .translator;
          final container = ProviderContainer(
            overrides: [
              pageTranslateSupportedProviderGlitch.overrideWith(
                (_) async => false,
              ),
              appleDefaultTranslationProviderGlitch.overrideWith(
                (_) async => false,
              ),
              pageTranslateProviderGlitch.overrideWith(
                () => _Setting(provider),
              ),
              if (scope != 'global')
                pageTranslateOverrideProviderGlitch(2).overrideWith(
                  () => TitleTranslateFakeGlitch(
                    2,
                    scope == 'inherited novel'
                        ? null
                        : PageTranslateSettingGlitch(
                            enabled: true,
                            translator: provider,
                          ),
                  ),
                ),
            ],
          );
          addTearDown(container.dispose);
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                home: Scaffold(
                  body: SingleChildScrollView(
                    child: scope == 'global'
                        ? const PageTranslateTilesGlitch.common()
                        : PageTranslateTilesGlitch(
                            mangaId: 2,
                            novel: scope != 'manga',
                          ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          if (platform && scope != 'global') {
            final toggle = tester.widget<ShioriSwitchRow>(
              find.byType(ShioriSwitchRow).first,
            );
            expect(toggle.value, isFalse);
            expect(toggle.onChanged, isNull);
          }
          expect(
            find.text(
              platform
                  ? 'Default (unavailable)'
                  : 'On-device translation unavailable',
            ),
            findsOneWidget,
          );
          expect(
            container.read(pageTranslateProviderGlitch).requireValue.translator,
            expected,
          );
          await tester.tap(find.text('Translator'));
          await tester.pumpAndSettle();
          expect(find.text('Apple Intelligence'), findsNothing);
          expect(find.text('Gemma 4 E2B'), findsNothing);
          expect(find.text('Gemma 4 E4B'), findsNothing);
          expect(find.text('OpenAI'), findsOneWidget);
          expect(find.text('Claude'), findsOneWidget);
          expect(find.text('OpenAI compatible'), findsOneWidget);
          expect(
            container.read(pageTranslateProviderGlitch).requireValue.translator,
            expected,
          );
          await tester.tap(find.text('OpenAI'));
          await tester.pumpAndSettle();
          expect(
            container
                .read(
                  effectivePageTranslateProviderGlitch(
                    scope == 'global' ? null : 2,
                  ),
                )
                .requireValue
                .translator,
            'openai',
          );
        },
      );
    }
  }
  test('compatible requests default off and survive local save, copy and sync merge', () {
    final old = PageTranslateSettingGlitch.fromJson({'enabled': true});
    expect(old.compatible, false);
    final value = old.copyWith(compatible: true);
    expect(
      PageTranslateSettingGlitch.fromJson(value.toFileJson()).compatible,
      true,
    );
    expect(value.copyWith(source: 'en').compatible, true);
    expect(old.mergeLocalGlitch(value).compatible, true);
    expect(value.toJson().containsKey('compatible'), false);
    expect(titlePageTranslateGlitch(null, value).compatible, true);
    expect(titlePageTranslateGlitch(old, value).compatible, false);
  });
  test('consistency summaries default off and preserve local overrides without changing sync', () {
    final initial = PageTranslateSettingGlitch.fromJson({});
    expect(initial.consistencySummary, false);
    final enabled = initial.copyWith(consistencySummary: true);
    expect(
      PageTranslateSettingGlitch.fromJson(enabled.toFileJson())
          .consistencySummary,
      true,
    );
    expect(enabled.copyWith(source: 'ja').consistencySummary, true);
    expect(initial.mergeLocalGlitch(enabled).consistencySummary, true);
    expect(titlePageTranslateGlitch(null, enabled).consistencySummary, true);
    expect(
      titlePageTranslateGlitch(initial, enabled).consistencySummary,
      false,
    );
    expect(enabled.toJson().containsKey('consistencySummary'), false);
  });
  for (final novel in [false, true]) {
    testWidgets('${novel ? 'novel' : 'manga'} sheet rows follow one order', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            pageTranslateProviderGlitch.overrideWith(_Setting.new),
            pageTranslateOverrideProviderGlitch(2).overrideWith(
              () => TitleTranslateFakeGlitch(
                2,
                const PageTranslateSettingGlitch(enabled: true),
              ),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: PageTranslateTilesGlitch(mangaId: 2, novel: novel),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final titles = [
        novel ? 'Translation' : 'Overlay translation',
        if (!novel && deviceOcrPlatformGlitch) ...[
          'Text recognition',
          'Model settings',
        ],
        if (!novel && !deviceOcrPlatformGlitch) 'Glitch Assistant',
        if (!novel) 'Compatible translation requests',
        'Translator',
        'AI API',
        'Source language',
        'Translation language',
        if (novel) 'Reset translation cache',
      ];
      final tops = [
        for (final title in titles)
          tester.getTopLeft(find.text(title).first).dy,
      ];
      expect(tops, [...tops]..sort(), reason: titles.join(' > '));
      expect(
        find.byType(ShioriSettingRow),
        findsNWidgets(
          titles.length - find.byType(ShioriSwitchRow).evaluate().length,
        ),
      );
    });
  }
  test('legacy Nova migration, explicit off and automatic languages survive saving', () async {
    final dir = Directory.systemTemp.createTempSync('translate-setting');
    final previous = PageTranslateSettingGlitch.file;
    final file = File('${dir.path}/setting');
    PageTranslateSettingGlitch.file = () async => file;
    addTearDown(() {
      PageTranslateSettingGlitch.file = previous;
      dir.deleteSync(recursive: true);
    });
    await file.writeAsString(
      jsonEncode({'enabled': true, 'ocr': 'assistant:nova', 'target': 'ko'}),
    );
    final value = await PageTranslateSettingGlitch.read();
    expect(value.useAssistant, isTrue);
    expect(value.source, isNull);
    await value.save();
    expect((await PageTranslateSettingGlitch.read()).toJson(), value.toJson());
    await file.writeAsString(
      jsonEncode({
        ...value.toJson(),
        'assistant': false,
        'ocr': 'assistant:nova',
      }),
    );
    expect((await PageTranslateSettingGlitch.read()).useAssistant, isFalse);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await container.read(pageTranslateProviderGlitch.future);
    PageTranslateSettingGlitch.file = () async =>
        File('${file.path}/unwritable');
    await expectLater(
      container.read(pageTranslateProviderGlitch.notifier).set(value),
      throwsA(isA<FileSystemException>()),
    );
    expect(
      container.read(pageTranslateProviderGlitch).requireValue.useAssistant,
      isFalse,
    );
  });
  test('sync accepts only the four setting fields and never page content', () {
    expect(liveSyncSettingKeysGlitch, contains('page_translate'));
    final value = const PageTranslateSettingGlitch(
      enabled: true,
      ocr: 'assistant:nova',
    ).toJson();
    expect(validLiveSyncSettingGlitch('page_translate', value), isTrue);
    for (final key in value.keys) {
      final malformed = {...value}..remove(key);
      expect(validLiveSyncSettingGlitch('page_translate', malformed), isFalse);
      malformed[key] = 42;
      expect(validLiveSyncSettingGlitch('page_translate', malformed), isFalse);
    }
    expect(
      validLiveSyncSettingGlitch('page_translate', {
        ...value,
        'image': 'private',
      }),
      isFalse,
    );
    expect(
      validLiveSyncSettingGlitch('page_translate', {
        ...value,
        'target': 'invalid',
      }),
      isFalse,
    );
  });
}
