import 'dart:io';

import 'package:bot_toast/bot_toast.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/http/linux_webview_sandbox_glitch.dart';
import 'package:mangayomi/services/crash_report.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('the log tells why the WebView was refused', () {
    for (final (code, reason) in [
      (2, 'not isolated'),
      (124, 'timed out'),
      (127, 'missing'),
      (-6, 'crashed'),
      (1, 'failed'),
    ]) {
      expect(
        linuxWebviewBlockReasonGlitch(code),
        allOf(contains(reason), endsWith('(exit $code)')),
      );
    }
  });

  test('a refused probe leaves its reason and output in the reports', () async {
    CrashReports.resetForTest();
    final directory = await Directory.systemTemp.createTemp('webkit-probe-');
    final executable = File('${directory.path}/probe');
    await executable.writeAsString(
      '#!/bin/sh\nsleep 3 &\nprintf "\\377bwrap: denied" >&2\nkill -ABRT \$\$\n',
    );
    await Process.run('chmod', ['700', executable.path]);
    try {
      expect(await linuxWebviewIsolatedGlitch(executable.path), isFalse);
      expect(
        CrashReports.latest?.error,
        '${linuxWebviewBlockReasonGlitch(-6)}\n\uFFFDbwrap: denied',
      );
    } finally {
      await directory.delete(recursive: true);
    }
  }, skip: !Platform.isLinux);

  test('only a passing probe allows the WebView', () async {
    expect(await linuxWebviewIsolatedGlitch('/bin/true'), isTrue);
    expect(await linuxWebviewIsolatedGlitch('/bin/false'), isFalse);
    expect(await linuxWebviewIsolatedGlitch('/missing/probe'), isFalse);
  }, skip: !Platform.isLinux);

  testWidgets('without a sandbox only a web link of an open screen reaches the '
      'browser', (tester) async {
    const launcher = MethodChannel('plugins.flutter.io/url_launcher');
    final launched = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(launcher, (
      call,
    ) async {
      launched.add((call.arguments as Map)['url']);
      return true;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        launcher,
        null,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        builder: BotToastInit(),
        home: const SizedBox(key: Key('screen')),
      ),
    );
    final open = tester.element(find.byKey(const Key('screen')));
    for (final url in [
      'file:///etc/passwd',
      'smb://host/share',
      'https://a:b/',
    ]) {
      expect(
        await tester.runAsync(() => linuxWebviewBlockedGlitch(open, url)),
        isTrue,
      );
    }
    expect(launched, isEmpty);
    await tester.runAsync(
      () => linuxWebviewBlockedGlitch(open, 'https://example.com/'),
    );
    expect(launched, ['https://example.com/']);

    launched.clear();
    final closing = tester.runAsync(
      () => linuxWebviewBlockedGlitch(open, 'https://example.com/'),
    );
    await tester.pumpWidget(const SizedBox());
    await closing;
    expect(launched, isEmpty);
    await tester.pump(const Duration(seconds: 10));
  }, skip: !Platform.isLinux);

  test('a stalled probe is killed and refused', () async {
    final directory = await Directory.systemTemp.createTemp('webkit-probe-');
    final executable = File('${directory.path}/probe');
    await executable.writeAsString('#!/bin/sh\nexec sleep 30\n');
    await Process.run('chmod', ['700', executable.path]);
    try {
      expect(
        await linuxWebviewIsolatedGlitch(
          executable.path,
          timeout: const Duration(milliseconds: 100),
        ),
        isFalse,
      );
    } finally {
      await directory.delete(recursive: true);
    }
  }, skip: !Platform.isLinux);
}
