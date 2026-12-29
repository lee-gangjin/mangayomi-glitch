import 'dart:async';

import 'package:flutter/services.dart';
import 'package:shiori/shiori.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/modules/more/about/providers/desktop_update_dialog_glitch.dart';
import 'package:mangayomi/glitch/services/desktop_update_glitch.dart';
import 'package:mangayomi/glitch/services/app_exit_glitch.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:material_ui/material_ui.dart';

class _Updater extends DesktopUpdaterGlitch {
  final bool installable;
  final bool fails;
  _Updater(this.installable, {this.fails = false});
  int installs = 0;
  int aborts = 0;
  bool failInstall = false;
  bool downloaded = false;
  @override
  bool get canInstall => installable;
  @override
  Future<void> prepare(String version, void Function(int, int) progress) async {
    if (fails) throw const DesktopUpdateErrorGlitch('network');
    progress(100, 100);
    downloaded = true;
  }

  @override
  Future<void> install() async {
    installs++;
    if (failInstall) throw StateError('handoff failed');
  }

  @override
  void abortInstall() {
    aborts++;
  }
}

class _ExitPreparation {
  final requests = <Completer<AppExitStateGlitch>>[];
  int cancellations = 0;

  Future<AppExitStateGlitch> prepare() {
    final request = Completer<AppExitStateGlitch>();
    requests.add(request);
    return request.future;
  }

  void cancel() => cancellations++;
}

class _PausedWrite with WidgetsBindingObserver {
  final Future<void> Function() write;
  final bool chain;
  _PausedWrite(this.write, {this.chain = false});
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      (chain ? AppExitGlitch.track(write()) : dbWriteQueue.run<void>(write))
          .ignore();
    }
  }
}

void main() {
  for (final installable in [true, false]) {
    testWidgets('download waits for consent; installable=$installable', (
      tester,
    ) async {
      final updater = _Updater(installable);
      await tester.pumpWidget(
        MaterialApp(
          home: DesktopUpdateDialogGlitch(version: '0.9.674', updater: updater),
        ),
      );
      await tester.tap(find.text('Download'));
      await tester.pumpAndSettle();
      expect(updater.downloaded, isTrue);
      expect(updater.installs, 0);
      expect(
        find.text(installable ? 'Install and restart' : 'Save file'),
        findsOneWidget,
      );
      if (!installable) expect(find.text('Install and restart'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('a failed download offers the download page', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: DesktopUpdateDialogGlitch(
          version: '0.9.674',
          updater: _Updater(true, fails: true),
        ),
      ),
    );
    expect(find.text('Download page'), findsNothing);
    await tester.tap(find.text('Download'));
    await tester.pumpAndSettle();
    expect(find.text('Download page'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  group('shutdown handoff', () {
    var closes = 0;
    setUp(() {
      closes = 0;
      AppExitGlitch.cancel();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('window_manager'), (
            call,
          ) async {
            if (call.method == 'destroy' || call.method == 'close') closes++;
            return call.method == 'isFullScreen' ? true : null;
          });
    });
    tearDown(() {
      AppExitGlitch.cancel();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('window_manager'),
            null,
          );
    });

    Future<void> flush(WidgetTester tester) async {
      for (var i = 0; i < 8; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 1)),
        );
        await tester.pump(const Duration(milliseconds: 1));
      }
    }

    Future<void> closed(WidgetTester tester) async {
      for (var i = 0; i < 50 && closes == 0; i++) {
        await flush(tester);
      }
      expect(closes, 1);
      tester.binding.platformDispatcher
        ..onBeginFrame = null
        ..onDrawFrame = null;
    }

    Future<void> ready(
      WidgetTester tester,
      _Updater updater,
      _ExitPreparation? exit,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: DesktopUpdateDialogGlitch(
            version: '0.9.674',
            updater: updater,
            prepareExit: exit?.prepare,
            cancelExit: exit?.cancel,
            closeExit: exit == null ? null : () async => closes++,
          ),
        ),
      );
      await tester.tap(find.text('Download'));
      await tester.pumpAndSettle();
    }

    Future<void> start(WidgetTester tester) async {
      await tester.tap(find.text('Install and restart'));
      await flush(tester);
    }

    void stopped(_Updater updater) {
      expect(updater.installs, 0);
      expect(closes, 0);
      expect(find.text('Ready to install.'), findsOneWidget);
      expect(find.text('Preparing to restart.'), findsNothing);
    }

    for (final end in [
      AppExitStateGlitch.failed,
      AppExitStateGlitch.timedOut,
      null,
    ]) {
      testWidgets(
        'a save that did not finish blocks handoff and permits retry: '
        '${end?.name ?? 'error'}',
        (tester) async {
          final updater = _Updater(true);
          final exit = _ExitPreparation();
          await ready(tester, updater, exit);
          await start(tester);
          if (end == null) {
            exit.requests.single.completeError(StateError('save failed'));
          } else {
            exit.requests.single.complete(end);
          }
          await flush(tester);
          stopped(updater);
          expect(exit.cancellations, 1);
          await start(tester);
          expect(updater.installs, 0);
          expect(closes, 0);
          exit.requests.last.complete(AppExitStateGlitch.ready);
          await flush(tester);
          expect(updater.installs, 1);
          expect(closes, 1);
          await tester.pumpWidget(const SizedBox());
        },
      );
    }

    for (final lateError in [false, true]) {
      testWidgets(
        'cancel releases UI and ignores stale completion: error=$lateError',
        (tester) async {
          final updater = _Updater(true);
          final exit = _ExitPreparation();
          await ready(tester, updater, exit);
          await start(tester);
          await tester.tap(find.text('Cancel'));
          await flush(tester);
          stopped(updater);
          expect(exit.cancellations, 1);
          await start(tester);
          if (lateError) {
            exit.requests.first.completeError(StateError('late failure'));
          } else {
            exit.requests.first.complete(AppExitStateGlitch.ready);
          }
          await flush(tester);
          expect(updater.installs, 0);
          expect(closes, 0);
          expect(exit.cancellations, 1);
          exit.requests.last.complete(AppExitStateGlitch.ready);
          await flush(tester);
          expect(updater.installs, 1);
          expect(closes, 1);
          await tester.pumpWidget(const SizedBox());
        },
      );
    }

    testWidgets(
      'cancel callback from the previous frame cancels preparation and keeps retry available',
      (tester) async {
        final updater = _Updater(true);
        final exit = _ExitPreparation();
        await ready(tester, updater, exit);
        final cancel = tester
            .widget<ShioriButton>(find.widgetWithText(ShioriButton, 'Cancel'))
            .onPressed!;
        await tester.tap(find.text('Install and restart'));
        cancel();
        await flush(tester);
        stopped(updater);
        expect(exit.cancellations, 1);
        exit.requests.single.complete(AppExitStateGlitch.ready);
        await flush(tester);
        stopped(updater);
        await tester.pumpWidget(const SizedBox());
      },
    );

    testWidgets('double click starts one preparation and one handoff', (
      tester,
    ) async {
      final updater = _Updater(true);
      final exit = _ExitPreparation();
      await ready(tester, updater, exit);
      await tester.tap(find.text('Install and restart'));
      await tester.tap(find.text('Install and restart'));
      await flush(tester);
      expect(exit.requests, hasLength(1));
      exit.requests.single.complete(AppExitStateGlitch.ready);
      await flush(tester);
      expect(updater.installs, 1);
      expect(closes, 1);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets(
      'failed handoff aborts the helper and restores preparation for retry',
      (tester) async {
        final updater = _Updater(true)..failInstall = true;
        final exit = _ExitPreparation();
        await ready(tester, updater, exit);
        await start(tester);
        exit.requests.single.complete(AppExitStateGlitch.ready);
        await flush(tester);
        expect(updater.installs, 1);
        expect(updater.aborts, 1);
        expect(closes, 0);
        expect(exit.cancellations, 1);
        expect(find.text('Ready to install.'), findsOneWidget);
        updater.failInstall = false;
        await start(tester);
        exit.requests.last.complete(AppExitStateGlitch.ready);
        await flush(tester);
        expect(updater.installs, 2);
        expect(closes, 1);
        await tester.pumpWidget(const SizedBox());
      },
    );

    testWidgets('disposed preparation cannot install or close the app', (
      tester,
    ) async {
      final updater = _Updater(true);
      final exit = _ExitPreparation();
      await ready(tester, updater, exit);
      await start(tester);
      await tester.pumpWidget(const SizedBox());
      expect(exit.cancellations, 1);
      exit.requests.single.complete(AppExitStateGlitch.ready);
      await flush(tester);
      expect(updater.installs, 0);
      expect(closes, 0);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'common preparation leaves an earlier close alone, rejects failures, times out, and safely retries cancellation',
      (tester) async {
        {
          final updater = _Updater(true);
          final saved = Completer<void>();
          await ready(tester, updater, null);
          unawaited(dbWriteQueue.run(() => saved.future));
          final closing = AppExitGlitch.close(user: true);
          await tester.tap(find.text('Install and restart'));
          await tester.pump();
          await tester.tap(find.text('Cancel'));
          await tester.pump();
          saved.complete();
          await flush(tester);
          expect(updater.installs, 0);
          await closed(tester);
          await closing;
          await tester.pumpWidget(const SizedBox());
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
        }
        AppExitGlitch.cancel();
        await flush(tester);
        closes = 0;
        {
          final updater = _Updater(true);
          final observer = _PausedWrite(() async {
            throw StateError('disk failure');
          });
          WidgetsBinding.instance.addObserver(observer);
          await ready(tester, updater, null);
          await start(tester);
          WidgetsBinding.instance.removeObserver(observer);
          stopped(updater);
          await start(tester);
          expect(updater.installs, 1);
          await closed(tester);
          await tester.pumpWidget(const SizedBox());
        }
        AppExitGlitch.cancel();
        await flush(tester);
        closes = 0;
        {
          final updater = _Updater(true);
          var writes = 0;
          final observer = _PausedWrite(() async {
            await dbWriteQueue.run(() {
              writes++;
            });
            await dbWriteQueue.run<void>(() {
              writes++;
              throw StateError('history save failed');
            });
          }, chain: true);
          WidgetsBinding.instance.addObserver(observer);
          try {
            await ready(tester, updater, null);
            await start(tester);
            expect(writes, 2);
            stopped(updater);
          } finally {
            WidgetsBinding.instance.removeObserver(observer);
          }
          await start(tester);
          expect(updater.installs, 1);
          await closed(tester);
          await tester.pumpWidget(const SizedBox());
        }
        AppExitGlitch.cancel();
        await flush(tester);
        closes = 0;
        {
          final updater = _Updater(true);
          final pending = Completer<void>();
          final observer = _PausedWrite(() => pending.future);
          WidgetsBinding.instance.addObserver(observer);
          try {
            await ready(tester, updater, null);
            await start(tester);
            await tester.pump(const Duration(seconds: 31));
            await flush(tester);
            stopped(updater);
          } finally {
            WidgetsBinding.instance.removeObserver(observer);
            pending.complete();
            await flush(tester);
          }
          expect(updater.installs, 0);
          expect(closes, 0);
          await start(tester);
          expect(updater.installs, 1);
          await closed(tester);
          await tester.pumpWidget(const SizedBox());
        }
        AppExitGlitch.cancel();
        await flush(tester);
        closes = 0;
        {
          final updater = _Updater(true);
          final pending = Completer<void>();
          var saves = 0;
          final observer = _PausedWrite(
            () => saves++ == 0 ? pending.future : Future.value(),
          );
          WidgetsBinding.instance.addObserver(observer);
          try {
            await ready(tester, updater, null);
            await start(tester);
            await tester.tap(find.text('Cancel'));
            await flush(tester);
            stopped(updater);
            await start(tester);
            expect(updater.installs, 0);
            pending.complete();
            await flush(tester);
            expect(updater.installs, 1);
            await closed(tester);
          } finally {
            WidgetsBinding.instance.removeObserver(observer);
            if (!pending.isCompleted) pending.complete();
            await flush(tester);
          }
          await tester.pumpWidget(const SizedBox());
        }
      },
    );
  });
}
