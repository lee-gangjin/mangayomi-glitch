import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_qjs/flutter_qjs.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:mangayomi/eval/dart/bridge/http.dart';
import 'package:mangayomi/eval/javascript/http.dart' as js;
import 'package:mangayomi/eval/lnreader/http.dart' as lnreader;
import 'package:mangayomi/glitch/eval/response_text_glitch.dart';

import 'mihon/native_library_glitch.dart';

const _title = [0xc7, 0xf7, 0xc5, 0xeb, 0xc1, 0xf6, 0xbb, 0xf3, 0x8c, 0x63];

void main() {
  final library = File(
    'rust/target/debug/librust_lib_mangayomi.${Platform.isMacOS ? 'dylib' : 'so'}',
  );
  final skip = library.existsSync()
      ? null
      : 'Build the Rust crate first: cargo build --lib in rust/';

  String? read(List<int> bytes, [String? type]) =>
      foreignTextGlitch(Uint8List.fromList(bytes), {'content-type': ?type});

  test('leaves every body Dart already reads alone', () {
    final page = utf8.encode('<meta charset=euc-kr>한글');
    expect(read(page, 'text/html; charset=utf-8'), isNull);
    expect(read(page, 'text/html; charset=ISO-8859-1'), isNull);
    expect(read(page, 'application/json'), isNull);
    expect(read(page, 'image/png'), isNull);
    expect(read(utf8.encode('<meta charset="utf-8">한글'), 'text/html'), isNull);
    expect(read(_title, 'text/html'), isNull);
    expect(read([], 'text/html; charset=euc-kr'), isNull);
  });

  test('reads utf8 without the Rust library', () {
    expect(read(utf8.encode('한글'), 'text/html; charset=UTF8'), '한글');
  });

  group('native', skip: skip, () {
    setUpAll(() => loadNativeLibraryGlitch(library.absolute.path));

    test('reads the charset of the header, then of the page', () {
      expect(read(_title, 'text/html; charset=EUC-KR'), '혈통지상똠');
      expect(read(_title, 'text/plain;charset="cp949"'), '혈통지상똠');
      expect(read(_title, 'text/html; charset=ks_c_5601-1987'), '혈통지상똠');
      expect(
        read([
          ...ascii.encode(
            '<META http-equiv="Content-Type" content="text/html; charset=euc-kr">',
          ),
          ..._title,
        ], 'text/html'),
        endsWith('>혈통지상똠'),
      );
      expect(read([0x82, 0xa0], 'text/html; charset=Shift_JIS'), 'あ');
      expect(read(_title, 'text/html; charset=x-unknown'), isNull);
      expect(read([0x61, 0xc7], 'text/html; charset=euc-kr'), 'a\ufffd');
    });

    test('extension workers read it without starting RustLib', () async {
      final text = await Isolate.run(
        () => foreignTextGlitch(Uint8List.fromList(_title), {
          'content-type': 'text/html; charset=euc-kr',
        }),
      );
      expect(text, '혈통지상똠');
    });

    test('Dart sources get Korean text', () async {
      final response = Response.bytes(
        _title,
        200,
        headers: {'content-type': 'text/html; charset=euc-kr'},
      );
      final read = HttpBridge().responseBridgedClass.getters['body']!;
      expect(read(null, response), '혈통지상똠');
      final client = MockClient((_) async => response);
      final url = Uri.parse('https://example.org/');
      expect(await client.readTextGlitch(url), '혈통지상똠');
    });

    for (final (name, start, call) in [
      (
        'JavaScript',
        (r) => js.JsHttpClient(r).init(),
        'new Client({useDartHttpClient: true}).get(URL)',
      ),
      (
        'JavaScript with JSON',
        (r) => js.JsHttpClient(r).init(),
        'new Client({useDartHttpClient: true}).post(URL, {"content-type": "application/json"}, {})',
      ),
      ('LNReader', (r) => lnreader.JsHttpClient(r).init(), 'fetchApi(URL)'),
    ] as List<(String, void Function(JavascriptRuntime), String)>) {
      test('$name sources get Korean text', () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        server.listen((request) {
          request.response.headers.set(
            'content-type',
            'text/html; charset=euc-kr',
          );
          request.response.add(_title);
          request.response.close();
        });
        final runtime = getJavascriptRuntime();
        start(runtime);
        final url = jsonEncode('http://127.0.0.1:${server.port}/');
        final result = await runtime.handlePromise(
          await runtime.evaluateAsync(
            '(async () => (await ${call.replaceFirst('URL', url)}).body)()',
          ),
        );
        expect(result.isError, isFalse, reason: result.stringResult);
        expect(result.stringResult, '혈통지상똠');
      });
    }
  });
}
