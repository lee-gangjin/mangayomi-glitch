import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/eval/mihon/runtime_glitch.dart';
import 'package:mangayomi/models/source.dart';

void main() {
  test('an extension read again keeps its digest and a changed APK gets a '
      'new one', () {
    String apk(int fill) => base64Encode([80, 75, 3, 4, fill, fill]);
    Source source(String code, [String version = '1']) => Source()
      ..id = 7
      ..version = version
      ..sourceCode = code;
    final first = mihonDigestGlitch(source(apk(1)));
    expect(mihonDigestGlitch(source(apk(1))), first);
    expect(mihonDigestGlitch(source(apk(2))), isNot(first));
    expect(mihonDigestGlitch(source(apk(1), '2')), first);
    expect(
      () => mihonDigestGlitch(source(base64Encode([1, 2, 3, 4]))),
      throwsFormatException,
    );
    expect(() => mihonDigestGlitch(source('')), throwsStateError);
  });

  test('a call hands over the APK only when the runtime asks for it', () async {
    final sent = <String?>[];
    expect(
      await mihonLoadedGlitch((apk) async {
        sent.add(apk);
        return 'loaded';
      }, 'apk'),
      'loaded',
    );
    expect(sent, [null]);
    sent.clear();
    expect(
      await mihonLoadedGlitch((apk) async {
        sent.add(apk);
        return apk == null ? null : 'installed';
      }, 'apk'),
      'installed',
    );
    expect(sent, [null, 'apk']);
  });

  test('only chapter and episode list calls get the long limit', () {
    for (final method in ['getChapterList', 'getEpisodeList']) {
      expect(mihonCallLimitGlitch(method), const Duration(seconds: 120));
    }
    for (final method in [
      'getDetailsManga',
      'getDetailsAnime',
      'getPageList',
      'getVideoList',
      'getPopular',
      'getImageUrl',
      null,
    ]) {
      expect(mihonCallLimitGlitch(method), const Duration(seconds: 40));
    }
  });

  test('the limit of a call starts when the earlier call of the same '
      'extension ends', () {
    fakeAsync((async) {
      const limit = Duration(seconds: 40);
      Future<int> work(int value) =>
          Future.delayed(const Duration(seconds: 30), () => value);
      final results = <Object>[];
      for (final value in [1, 2]) {
        mihonTurnGlitch(
          'a',
          limit,
          () => work(value),
        ).then(results.add, onError: results.add);
      }
      async.elapse(const Duration(seconds: 60));
      expect(results, [1, 2]);
    });
  });

  test('a waiting call runs after the earlier call hits its own limit', () {
    fakeAsync((async) {
      const limit = Duration(seconds: 40);
      final results = <Object>[];
      void add(Object value) => results.add(value);
      mihonTurnGlitch(
        'b',
        limit,
        () => Completer<int>().future,
      ).then(add, onError: (Object e) => add(e is TimeoutException));
      mihonTurnGlitch('b', limit, () async => 2).then(add);
      mihonTurnGlitch('c', limit, () async => 3).then(add);
      async.elapse(const Duration(seconds: 39));
      expect(results, [3]);
      async.elapse(const Duration(seconds: 1));
      expect(results, [3, true, 2]);
    });
  });

  test('the saved values folder of extensions stays out of backups', () async {
    final root = Directory.systemTemp.createTempSync('mihon');
    addTearDown(() => root.deleteSync(recursive: true));
    expect(await mihonSupportGlitch(() async => root), root.path);
    expect(
      Process.runSync('tmutil', [
        'isexcluded',
        '${root.path}/mihon-local',
      ]).stdout,
      contains('[Excluded]'),
    );
  }, skip: !Platform.isMacOS);

  test('Android backups and device transfers leave the folder out', () {
    final manifest = File('android/app/src/glitch/AndroidManifest.xml')
        .readAsStringSync();
    expect(manifest, contains('fullBackupContent="@xml/backup_glitch"'));
    expect(manifest, contains('dataExtractionRules="@xml/extraction_glitch"'));
    const rule = '<exclude domain="file" path="mihon-local" />';
    String rules(String name) =>
        File('android/app/src/glitch/res/xml/$name.xml').readAsStringSync();
    expect(rule.allMatches(rules('backup_glitch')), hasLength(1));
    expect(rule.allMatches(rules('extraction_glitch')), hasLength(2));
  });
}
