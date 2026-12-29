@TestOn('!windows')
library;

import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/eval/model/m_pages.dart';
import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/glitch/services/http/webview_fetch_glitch.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/video.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/http/m_client.dart' show cfPort;
import 'package:mangayomi/services/isolate_service.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'native_library_glitch.dart';

const _fixtures = 'test/glitch/eval/mihon/fixtures/cookies';

class _Paths extends PathProviderPlatform {
  _Paths(this.root);
  final String root;
  @override
  Future<String?> getApplicationSupportPath() async => root;
  @override
  Future<String?> getApplicationDocumentsPath() async => root;
}

Future<void> _open(String root) async {
  PathProviderPlatform.instance = _Paths(root);
  await Isar.initializeIsarCore(
    libraries: {
      Abi.current(): ?Platform.environment['MIHON_TEST_ISAR_LIBRARY'],
    },
    download: true,
  );
  isar = await Isar.open(
    [
      ChapterSchema,
      MangaSchema,
      SourceSchema,
      SourcePreferenceSchema,
      SourcePreferenceStringValueSchema,
      SettingsSchema,
    ],
    directory: root,
    name: 'mangayomiDb',
  );
}

void Function(dynamic) _worker(String root) => (dynamic data) async {
  final requests = ReceivePort();
  await _open(root);
  (data.sendPort as SendPort).send(requests.sendPort);
  requests.listen((message) async {
    if (message is! Map<String, dynamic>) return requests.close();
    final reply = message['responsePort'] as SendPort;
    try {
      reply.send(<String, dynamic>{
        'success': true,
        'data': await glitchHandleWorkerRequest(message),
      });
    } catch (error) {
      reply.send(<String, dynamic>{'success': false, 'error': '$error'});
    }
  });
};

/// Stands in for the Rust library: records each request and answers from a file.
String _recorder(String root) {
  final code = File('$root/recorder.c')
    ..writeAsStringSync('''
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
uint64_t glitch_mihon_begin(void) { return 1; }
void glitch_mihon_end(uint64_t token) {}
void glitch_mihon_free(char *text) { free(text); }
const uint8_t *glitch_mihon_picture(uint64_t token, size_t *size) { return 0; }
char *glitch_mihon_request(uint64_t token, const char *request, const char *apk) {
  FILE *log = fopen("$root/requests", "a");
  fprintf(log, "%s\\n", request);
  fclose(log);
  char *reply = calloc(1, 65536);
  FILE *file = fopen("$root/reply", "r");
  fread(reply, 1, 65535, file);
  fclose(file);
  return reply;
}
''');
  final out = '$root/librust_lib_mangayomi.so';
  final built = Process.runSync('cc', [
    '-shared',
    '-fPIC',
    if (Platform.isLinux) '-Wl,-soname,librust_lib_mangayomi.so',
    code.path,
    '-o',
    out,
  ]);
  expect(built.exitCode, 0, reason: '${built.stderr}');
  return out;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final library = Platform.environment['MIHON_TEST_LIBRARY'];
  late Directory root;
  late GetIsolateServiceGlitch pool;
  late Source source;

  setUpAll(() async {
    root = Directory.systemTemp.createTempSync('mihon-worker');
    loadNativeLibraryGlitch(library ?? _recorder(root.path));
    await _open(root.path);
    cfPort = 43210;
    webviewFetchKeyGlitch = 'relay-key';
    source = Source(
      id: 1,
      name: 'Cookie fixture',
      lang: 'en',
      baseUrl: 'https://example.org',
      version: '1',
      sourceCode: base64Encode(
        File('$_fixtures/cookies.apk').readAsBytesSync(),
      ),
    )..sourceCodeLanguage = SourceCodeLanguage.mihon;
    pool = GetIsolateServiceGlitch(
      poolSize: 1,
      handshakeTimeout: const Duration(seconds: 20),
      entryPoint: _worker(root.path),
    );
  });

  tearDownAll(() async {
    await pool.stop();
    await isar.close(deleteFromDisk: true);
    root.deleteSync(recursive: true);
  });

  Future<void> hold(Map<String, String> cookies) => settingsRepository.update(
    (s) => s.cookiesList = [
      for (final MapEntry(:key, :value) in cookies.entries)
        MCookie(host: key, cookie: value),
    ],
  );

  Future<Map<String?, String?>> held() async => {
    for (final entry in settingsRepository.current.cookiesList ?? <MCookie>[])
      entry.host: entry.cookie,
  };

  Future<MPages> popular() =>
      pool.get<MPages>(source: source, serviceType: 'getPopular', page: 1);

  test('every listing request carries the webview relay and the '
      'cookies kept so far', () async {
    final log = File('${root.path}/requests');
    void answer(List<List<String>> cookies) => File('${root.path}/reply')
        .writeAsStringSync(
          jsonEncode({
            'result': {'mangas': <Object>[], 'hasNextPage': false},
            'cookies': cookies,
          }),
        );
    await hold({'=example.org': 'login=1'});
    answer([
      ['=example.org', 'login=1; saved=1'],
    ]);
    await popular();
    expect(await held(), {'=example.org': 'login=1; saved=1'});
    answer([]);
    await pool.get<MPages>(
      source: source,
      serviceType: 'getLatestUpdates',
      page: 1,
    );
    await pool.get<MPages>(
      source: source,
      serviceType: 'search',
      page: 1,
      query: 'a',
      filterList: const [],
    );
    await hold({'=example.org': 'login=2'});
    await popular();

    final sent = log.readAsLinesSync().map((e) => jsonDecode(e) as Map);
    expect(sent.map((e) => e['method']), [
      'getPopularManga',
      'getLatestManga',
      'getSearchManga',
      'getPopularManga',
    ]);
    expect(sent.map((e) => e['webview']), everyElement([43210, 'relay-key']));
    expect(sent.map((e) => (e['cookies'] as List).single[1]), [
      'login=1',
      'login=1; saved=1',
      'login=1; saved=1',
      'login=2',
    ]);
  }, skip: library != null);

  test('an extension reads and keeps the cookies of its own site', () async {
    await hold({
      '=example.org': 'login=1; stale=1',
      '=elsewhere.net': 'other=1',
    });
    Future<List<String>> seen() async =>
        (await popular()).list.single.name!.split('|');
    expect(await seen(), [
      'login=1; stale=1',
      '1',
      'login=1; saved=1',
      'absent',
    ]);
    expect(await held(), {
      '=example.org': 'login=1; saved=1',
      '=elsewhere.net': 'other=1',
    });
    expect((await seen()).first, 'login=1; saved=1');
    await hold({'=example.org': 'login=2'});
    expect((await seen()).first, 'login=2');
  }, skip: library == null);

  test(
    'video extraction keeps resolved addresses and per-video headers',
    () async {
      await hold({'=example.org': 'login=fixture'});
      File('${root.path}/reply').writeAsStringSync(
        jsonEncode({
          'result': [
            {
              'url': 'https://example.org/watch',
              'videoUrl': 'https://example.org/file.mp4?token=fixture',
              'quality': '720p',
              'headers': {'Referer': 'fixture', 'Cookie': 'login=fixture'},
            },
            {
              'url': 'https://example.org/index.m3u8',
              'videoUrl': 'null',
              'quality': 'HLS',
              'headers': {
                'namesAndValues\$okhttp': [
                  'Referer',
                  'fixture',
                  'Cookie',
                  'login=fixture',
                ],
              },
            },
          ],
          'cookies': [],
        }),
      );
      final videos = await pool.get<List<Video>>(
        source: source,
        serviceType: 'getVideoList',
        url: 'https://example.org/episode',
      );
      expect(videos.map((v) => v.url), [
        'https://example.org/file.mp4?token=fixture',
        'https://example.org/index.m3u8',
      ]);
      expect(videos.first.originalUrl, 'https://example.org/watch');
      expect(
        videos.map((v) => v.headers),
        everyElement({'Referer': 'fixture', 'Cookie': 'login=fixture'}),
      );
      final sent = jsonDecode(
        File('${root.path}/requests').readAsLinesSync().last,
      ) as Map;
      expect(sent['method'], 'getVideoList');
      expect((sent['cookies'] as List).single[1], 'login=fixture');
    },
    skip: library != null,
  );
}
