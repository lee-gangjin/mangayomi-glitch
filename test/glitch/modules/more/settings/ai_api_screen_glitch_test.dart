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
