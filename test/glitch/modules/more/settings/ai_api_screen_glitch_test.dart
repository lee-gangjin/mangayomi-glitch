import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bot_toast/bot_toast.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/modules/more/settings/ai_api_screen_glitch.dart';
import 'package:mangayomi/glitch/services/translate/ai_api_glitch.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:material_ui/material_ui.dart';

import '../../../services/translate/serve_glitch.dart';

class _Settings extends AiApiNotifierGlitch {
  @override
  Future<AiApiSettingGlitch> build() async =>
      const AiApiSettingGlitch(models: {'gemini': 'gemini-saved'});
}

void main() {
  testWidgets(
    'anime instructions edit, persist, reopen, clear and reset independently',
    (tester) async {
      final root = Directory.systemTemp.createTempSync('anime-instructions-');
      final originalFile = aiApiSettingGlitch.file;
      final originalValue = aiApiSettingGlitch.current;
      aiApiSettingGlitch.file = () async => File('${root.path}/ai.json');
      for (final name in aiApiProvidersGlitch) {
        aiApiPresetKeyGlitch(name);
      }
      addTearDown(() async {
        aiApiSettingGlitch.file = originalFile;
        aiApiSettingGlitch.current = originalValue;
        aiApiPresetKeyGlitch(null);
        await root.delete(recursive: true);
      });
      await tester.runAsync(
        () => aiApiSettingGlitch.save(
          const AiApiSettingGlitch(
            mangaInstructions: 'manga only',
            novelInstructions: 'novel only',
          ),
        ),
      );
      var container = ProviderContainer();
      addTearDown(() => container.dispose());
      await tester.runAsync(() => container.read(aiApiProviderGlitch.future));
      await tester.binding.setSurfaceSize(const Size(640, 1800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      Future<void> show() async {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              builder: BotToastInit(),
              localizationsDelegates: appLocalizationsDelegates,
              home: const AiApiScreenGlitch(),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      Future<void> edit(String? value) async {
        await tester.ensureVisible(find.text('Anime instructions'));
        await tester.tap(find.text('Anime instructions'));
        await tester.pumpAndSettle();
        if (value != null) {
          await tester.enterText(find.byType(TextFormField), value);
        }
        await tester.tap(find.text(value == null ? 'Default' : 'OK'));
        await tester.pumpAndSettle();
        final deadline = DateTime.now().add(const Duration(seconds: 5));
        final expected = value ?? aiApiDefaultAnimeInstructionsGlitch;
        while (container
                .read(aiApiProviderGlitch)
                .requireValue
                .animeInstructions !=
            expected) {
          expect(DateTime.now().isBefore(deadline), isTrue);
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)),
          );
          await tester.pump();
        }
        await tester.pumpAndSettle();
      }

      await show();
      await edit('anime only');
      await tester.pumpWidget(const SizedBox());
      container.dispose();
      container = ProviderContainer();
      await tester.runAsync(() => container.read(aiApiProviderGlitch.future));
      await show();
      expect(find.text('anime only'), findsOneWidget);
      await edit('');
      expect(find.text('No extra instructions'), findsOneWidget);
      await edit(null);
      final saved = await tester.runAsync(() => aiApiSettingGlitch.read());
      expect(saved!.animeInstructions, aiApiDefaultAnimeInstructionsGlitch);
      expect(saved.mangaInstructions, 'manga only');
      expect(saved.novelInstructions, 'novel only');
    },
  );

  testWidgets(
    'Gemini refreshes on key change and picker open, ignoring stale results',
    (tester) async {
      final endpoint = aiApiEndpointsGlitch['gemini']!;
      final overrides = HttpOverrides.current;
      HttpOverrides.global = null;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const channel = MethodChannel(
        'plugins.it_nomads.com/flutter_secure_storage',
      );
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.arguments['key'], 'glitch_ai_api_key_gemini');
        return null;
      });
      for (final name in aiApiProvidersGlitch) {
        aiApiPresetKeyGlitch(name);
      }
      final keys = <String?>[];
      final release = Completer<void>();
      addTearDown(() {
        if (!release.isCompleted) release.complete();
        messenger.setMockMethodCallHandler(channel, null);
        aiApiPresetKeyGlitch(null);
        aiApiEndpointsGlitch['gemini'] = endpoint;
        HttpOverrides.global = overrides;
      });
      final server = await tester.runAsync(
        () => serveGlitch((request) async {
          expect(request.uri.path, '/models');
          keys.add(request.headers.value('authorization'));
          final n = keys.length;
          if (n == 1) await release.future;
          if (n == 4) request.response.statusCode = 403;
          request.response.write(
            jsonEncode({
              'data': [
                if (n < 3) {'id': 'gemini-test-$n'},
              ],
            }),
          );
          await request.response.close();
        }),
      );
      aiApiEndpointsGlitch['gemini'] = Uri.parse(
        'http://127.0.0.1:${server!.port}/',
      );
      await tester.binding.setSurfaceSize(const Size(640, 1050));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [aiApiProviderGlitch.overrideWith(_Settings.new)],
          child: MaterialApp(
            builder: BotToastInit(),
            localizationsDelegates: appLocalizationsDelegates,
            home: const AiApiScreenGlitch(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> waitFor(bool Function() done) async {
        final deadline = DateTime.now().add(const Duration(seconds: 10));
        while (!done()) {
          expect(DateTime.now().isBefore(deadline), isTrue);
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)),
          );
          await tester.pump();
        }
        await tester.pumpAndSettle();
      }

      Future<void> enter(String text) async {
        await tester.tap(find.text('API key').at(2));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextFormField), text);
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
      }

      final manual = find.text('Enter manually');
      await tester.tap(find.text('gemini-saved'));
      await tester.pumpAndSettle();
      expect(manual, findsOneWidget);
      expect(keys, isEmpty);
      await tester.tapAt(const Offset(8, 8));
      await tester.pumpAndSettle();
      await enter('one');
      await waitFor(() => keys.isNotEmpty);
      await tester.tap(find.text('gemini-saved'));
      await tester.pumpAndSettle();
      expect(keys, ['Bearer one']);
      await enter('two');
      await waitFor(() => manual.evaluate().isNotEmpty);
      release.complete();
      await tester.pumpAndSettle();
      expect(find.text('gemini-test-2'), findsOneWidget);
      expect(find.text('gemini-test-1'), findsNothing);
      for (final n in [3, 4]) {
        await tester.tapAt(const Offset(8, 8));
        await tester.pumpAndSettle();
        await tester.tap(find.text('gemini-saved'));
        await waitFor(() => keys.length >= n && manual.evaluate().isNotEmpty);
        expect(find.text('gemini-saved'), findsNWidgets(2));
      }
      expect(keys, ['Bearer one', 'Bearer two', 'Bearer two', 'Bearer two']);
      await tester.pump(const Duration(seconds: 7));
      await tester.pumpAndSettle();
    },
  );
}
