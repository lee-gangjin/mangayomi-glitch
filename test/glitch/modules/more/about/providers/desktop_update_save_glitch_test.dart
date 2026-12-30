import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/glitch/modules/more/about/providers/desktop_update_dialog_glitch.dart';
import 'package:mangayomi/glitch/services/app_exit_glitch.dart';
import 'package:mangayomi/glitch/services/desktop_update_glitch.dart';

class _Updater extends DesktopUpdaterGlitch {
  int installs = 0;
  int aborts = 0;
  @override
  bool get canInstall => true;
  @override
  Future<void> prepare(
    String version,
    void Function(int, int) progress,
  ) async {}
  @override
  Future<void> install() async {
    installs++;
    if (installs == 1) throw StateError('helper could not start');
  }

  @override
  void abortInstall() => aborts++;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('update waits for a pending save before closing and restarting', (
    tester,
  ) async {
    final release = Completer<void>();
    unawaited(AppExitGlitch.track(release.future));
    var closes = 0;
    final updater = _Updater();
    const window = MethodChannel('window_manager');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(window, (call) async {
      if (call.method == 'destroy' || call.method == 'close') closes++;
      return call.method == 'isFullScreen' ? true : null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(window, null));

    addTearDown(() {
      AppExitGlitch.cancel();
      if (!release.isCompleted) release.complete();
    });

    await tester.pumpWidget(
      MaterialApp(
        home: DesktopUpdateDialogGlitch(version: '0.9.674', updater: updater),
      ),
    );
    await tester.tap(find.text('Download'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Install and restart'));
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 1));
    }
    expect(updater.installs, 0);
    expect(closes, 0);

    await tester.runAsync(() => AppExitGlitch.close(user: true));
    expect(updater.installs, 0);
    expect(closes, 0);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Ready to install.'), findsOneWidget);
    expect(updater.installs, 0);
    expect(closes, 0);
    await tester.tap(find.text('Install and restart'));
    await tester.tap(find.text('Install and restart'));
    await tester.pump(const Duration(seconds: 10));
    expect(find.text('Preparing to restart.'), findsOneWidget);
    expect(updater.installs, 0);
    expect(closes, 0);
    release.complete();
    await tester.pumpAndSettle();
    expect(updater.installs, 1);
    expect(updater.aborts, 1);
    expect(closes, 0);
    expect(find.text('Ready to install.'), findsOneWidget);
    await tester.tap(find.text('Install and restart'));
    await tester.tap(find.text('Install and restart'));
    for (var i = 0; i < 200 && closes == 0; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 1));
    }
    await tester.pumpAndSettle();
    expect(updater.installs, 2);
    expect(closes, 1);
    tester.binding.platformDispatcher
      ..onBeginFrame = null
      ..onDrawFrame = null;
    await tester.pumpWidget(const SizedBox());
  });
}
