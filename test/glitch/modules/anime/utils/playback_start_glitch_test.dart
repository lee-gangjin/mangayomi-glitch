import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/modules/anime/utils/playback_start_glitch.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/services/crash_report.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

class _Engine {
  final logs = StreamController<PlayerLog>.broadcast(sync: true);
  final state = {'idle-active': 'no', 'core-idle': 'yes'};
  bool playing = true;
  late final start = PlaybackStartGlitch(
    logs: logs.stream,
    property: (name) async => state[name]!,
    playing: () => playing,
  );
  void say(String text) =>
      logs.add(PlayerLog(prefix: 'ffmpeg', level: 'warn', text: text));
  void open() => start
    ..begin()
    ..opened();
}

void main() {
  setUp(CrashReports.clear);

  void run(void Function(FakeAsync time, _Engine engine) body) =>
      fakeAsync((time) {
        final engine = _Engine();
        body(time, engine);
        engine.start.dispose();
        expect(time.pendingTimers, isEmpty);
      });

  test(
    'a stream the player gave up on is told at once, without its address',
    () {
      run((time, engine) {
        engine.open();
        engine.say('http: HTTP error 403 Forbidden');
        engine.say('Failed to open https://cdn.example.org/title/a?t=hidden.');
        engine.say('youtube-dl failed: not found or not enough permissions');
        engine.state['idle-active'] = 'yes';
        time.elapse(const Duration(seconds: 2));
        expect(
          engine.start.value,
          'http: HTTP error 403 Forbidden\n'
          'Failed to open https://cdn.example.org',
        );
        expect(engine.start.waiting, isTrue);
        final report = CrashReports.reports.single;
        expect(report.source, 'anime playback');
        expect(report.error, contains('stopped'));
        expect(
          report.error,
          isNot(anyOf(contains('hidden'), contains('title'))),
        );
      });
    },
  );

  test(
    'pieces that keep failing are told after a while, once, until it plays',
    () {
      run((time, engine) {
        engine.open();
        for (var n = 0; n < 200; n++) {
          engine.say('hls: Failed to open segment $n of playlist 0');
        }
        time.elapse(const Duration(seconds: 39));
        expect(engine.start.value, isNull);
        time.elapse(const Duration(seconds: 60));
        expect(
          engine.start.value,
          'hls: Failed to open segment 0 of playlist 0',
        );
        expect(CrashReports.reports, hasLength(1));
        engine.state['core-idle'] = 'no';
        time.elapse(const Duration(seconds: 1));
        expect(engine.start.value, isNull);
        expect(engine.start.waiting, isFalse);
        expect(time.pendingTimers, isEmpty);
      });
    },
  );

  test('a slow or paused start without a failure is left alone', () {
    run((time, engine) {
      engine.open();
      engine.say('hls: Disabling http_persistent due to custom io_open.');
      time.elapse(const Duration(minutes: 5));
      expect(engine.start.value, isNull);
      engine.open();
      engine.playing = false;
      engine.say('http: Error reading HTTP response: Operation timed out');
      time.elapse(const Duration(minutes: 5));
      expect(engine.start.value, isNull);
      expect(CrashReports.reports, isEmpty);
    });
  });

  test(
    'a stream that never gets to the player is told, and a retry starts over',
    () {
      run((time, engine) {
        engine.playing = false;
        engine.start.begin();
        time.elapse(const Duration(seconds: 40));
        expect(engine.start.value, '');
        expect(CrashReports.reports.single.error, contains('not opened'));
        engine.playing = true;
        engine.open();
        expect(engine.start.value, isNull);
        time.elapse(const Duration(seconds: 39));
        expect(engine.start.value, isNull);
      });
    },
  );

  testWidgets('the failure fits a phone on its side and retries', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(640, 320)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final engine = _Engine();
    var retries = 0;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Stack(
          children: [
            PlaybackStartFailureGlitch(engine.start, onRetry: () => retries++),
          ],
        ),
      ),
    );
    expect(find.text('Retry'), findsNothing);
    engine.start.value = 'http: HTTP error 403 Forbidden';
    await tester.pump();
    expect(find.text('http: HTTP error 403 Forbidden'), findsOneWidget);
    await tester.ensureVisible(find.text('Retry'));
    await tester.tap(find.text('Retry'));
    expect(retries, 1);
    engine.start.dispose();
  });
}
