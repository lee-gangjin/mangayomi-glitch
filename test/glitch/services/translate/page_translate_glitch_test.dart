import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/services/translate/assistant_client_glitch.dart';
import 'package:mangayomi/services/upscale/remote_upscale_glitch.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'serve_glitch.dart';
import 'title_translate_fake_glitch.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

class _Global extends PageTranslateNotifierGlitch {
  _Global(this.value);
  final PageTranslateSettingGlitch value;
  @override
  Future<PageTranslateSettingGlitch> build() async => value;
}

void main() {
  TextLineGlitch line(double x, double y, double w, double h, String t) =>
      TextLineGlitch(Rect.fromLTWH(x, y, w, h), t);

  test('only a title setting turns translation on', () async {
    const global = PageTranslateSettingGlitch(
      enabled: true,
      source: 'ja',
      target: 'ko',
      ocr: 'assistant:nova',
    );
    const title = PageTranslateSettingGlitch(enabled: true, source: 'en');
    expect(
      titlePageTranslateGlitch(null, global).toFileJson(),
      global.copyWith(enabled: false).toFileJson(),
    );
    expect(titlePageTranslateGlitch(title, global), same(title));
    final container = ProviderContainer(
      overrides: [
        pageTranslateProviderGlitch.overrideWith(() => _Global(global)),
        pageTranslateOverrideProviderGlitch(1)
            .overrideWith(() => TitleTranslateFakeGlitch(1, null)),
        pageTranslateOverrideProviderGlitch(2)
            .overrideWith(() => TitleTranslateFakeGlitch(2, title)),
      ],
    );
    addTearDown(container.dispose);
    await container.read(pageTranslateProviderGlitch.future);
    await container.read(pageTranslateOverrideProviderGlitch(1).future);
    await container.read(pageTranslateOverrideProviderGlitch(2).future);
    final off = container
        .read(effectivePageTranslateProviderGlitch(1))
        .requireValue;
    expect(off.enabled, isFalse);
    expect(off.ocr, 'assistant:nova');
    expect(
      container.read(effectivePageTranslateProviderGlitch(2)).requireValue,
      same(title),
    );
    expect(
      container.read(effectivePageTranslateProviderGlitch(null)).requireValue,
      same(global),
    );
  });
  test('vertical columns merge right to left and join without spaces', () {
    final blocks = groupLinesGlitch([
      line(0.10, 0.10, 0.03, 0.20, 'い'),
      line(0.14, 0.11, 0.03, 0.18, 'あ'),
      line(0.60, 0.50, 0.03, 0.20, 'う'),
    ], lang: 'ja');
    expect(blocks, hasLength(2));
    expect(blocks.first.text, 'あい');
    expect(blocks.first.vertical, isTrue);
    expect(blocks.first.rect.right, closeTo(0.17, 1e-9));
    expect(blocks.first.rect.bottom, closeTo(0.30, 1e-9));
    expect(blocks.last.text, 'う');
  });

  test('horizontal lines merge top to bottom and join with spaces', () {
    final blocks = groupLinesGlitch([
      line(0.10, 0.22, 0.20, 0.04, 'second'),
      line(0.10, 0.17, 0.22, 0.04, 'first'),
      line(0.10, 0.60, 0.20, 0.04, 'far'),
    ], lang: 'en');
    expect(blocks.map((b) => b.text), ['first second', 'far']);
    expect(blocks.first.vertical, isFalse);
  });

  test('lines side by side without overlap stay apart', () {
    final blocks = groupLinesGlitch([
      line(0.10, 0.10, 0.20, 0.04, 'left'),
      line(0.50, 0.10, 0.20, 0.04, 'right'),
    ], lang: 'ko');
    expect(blocks, hasLength(2));
  });

  test('lines sharing a block keep their order and merge with neighbours', () {
    final blocks = groupLinesGlitch([
      TextLineGlitch(
        const Rect.fromLTWH(0.60, 0.10, 0.04, 0.04),
        'こ',
        block: 0,
      ),
      TextLineGlitch(
        const Rect.fromLTWH(0.60, 0.15, 0.04, 0.04),
        'ん',
        block: 0,
      ),
      TextLineGlitch(
        const Rect.fromLTWH(0.60, 0.20, 0.04, 0.04),
        'に',
        block: 0,
      ),
      TextLineGlitch(
        const Rect.fromLTWH(0.55, 0.10, 0.04, 0.04),
        'ち',
        block: 1,
      ),
      TextLineGlitch(
        const Rect.fromLTWH(0.55, 0.15, 0.04, 0.04),
        'は',
        block: 1,
      ),
      TextLineGlitch(
        const Rect.fromLTWH(0.55, 0.20, 0.04, 0.04),
        '！',
        block: 1,
      ),
    ], lang: 'ja');
    expect(blocks, hasLength(1));
    expect(blocks.single.text, 'こんにちは！');
    expect(blocks.single.vertical, isTrue);
  });

  test('vertical lines inside one block read right to left', () {
    final blocks = groupLinesGlitch([
      TextLineGlitch(
        const Rect.fromLTWH(0.50, 0.10, 0.04, 0.30),
        '控えておられる',
        block: 0,
      ),
      TextLineGlitch(
        const Rect.fromLTWH(0.55, 0.10, 0.04, 0.30),
        'もうすぐ婚礼を',
        block: 0,
      ),
      TextLineGlitch(
        const Rect.fromLTWH(0.60, 0.10, 0.04, 0.30),
        'シンシア様は',
        block: 0,
      ),
    ], lang: 'ja');
    expect(blocks.single.text, 'シンシア様はもうすぐ婚礼を控えておられる');
  });

  test('blocks never merge into a page sized box', () {
    final blocks = groupLinesGlitch([
      for (var i = 0; i < 12; i++)
        TextLineGlitch(Rect.fromLTWH(0.95 - i * 0.08, 0.05, 0.05, 0.9), 'x$i'),
    ], lang: 'ja');
    expect(blocks.length, greaterThan(1));
    for (final b in blocks) {
      expect(b.rect.width * b.rect.height, lessThan(0.25));
    }
  });

  test('translated block survives a json round trip', () {
    final block = TranslatedBlockGlitch(
      const Rect.fromLTWH(0.1, 0.2, 0.3, 0.4),
      '原文',
      '원문',
    );
    final copy = TranslatedBlockGlitch.fromJson(block.toJson());
    expect(copy.rect, block.rect);
    expect(copy.source, '原文');
    expect(copy.target, '원문');
  });

  test('joining a translation in flight replays its current stage', () async {
    final dir = Directory.systemTemp.createTempSync('glitch-translate-join');
    final paths = PathProviderPlatform.instance;
    final config = RemoteUpscaleConfigStoreGlitch.current;
    final http = HttpOverrides.current;
    HttpOverrides.global = null;
    PathProviderPlatform.instance = _Paths(dir.path);
    addTearDown(() {
      HttpOverrides.global = http;
      PathProviderPlatform.instance = paths;
      RemoteUpscaleConfigStoreGlitch.current = config;
      assistantClientResetGlitch();
      dir.deleteSync(recursive: true);
    });
    final page = File('${dir.path}/page.png')..writeAsBytesSync([1]);
    final release = Completer<void>();
    final server = await serveGlitch((request) async {
      await request.drain<void>();
      await release.future;
      request.response.write(jsonEncode({'blocks': []}));
      await request.response.close();
    });
    RemoteUpscaleConfigStoreGlitch.current = RemoteUpscaleConfigGlitch(
      url: 'http://127.0.0.1:${server.port}',
    );
    final first = <String>[];
    final second = <String>[];
    final a = translatePageGlitch(
      page.path,
      source: 'ja',
      target: 'ko',
      ocr: 'assistant:nova',
      onStage: first.add,
    );
    for (var i = 0; i < 500 && first.length < 2; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(first, ['recognize', 'assistant']);
    final b = translatePageGlitch(
      page.path,
      source: 'ja',
      target: 'ko',
      ocr: 'assistant:nova',
      onStage: second.add,
    );
    expect(second, ['assistant']);
    release.complete();
    expect(await a, isEmpty);
    expect(await b, isEmpty);
    expect(second, ['assistant', 'translate']);
  });

  test('page-v2 cache keys stay valid for reading and storing', () async {
    final dir = Directory.systemTemp.createTempSync('glitch-translate-key');
    addTearDown(() => dir.deleteSync(recursive: true));
    final previous = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Paths(dir.path);
    addTearDown(() => PathProviderPlatform.instance = previous);
    final page = File('${dir.path}/page.jpg')
      ..writeAsBytesSync(List.generate(100000, (i) => i % 251));
    final digest = await sha256.bind(page.openRead()).first;
    File key(String context) => File(
      '${dir.path}/glitch_translate/'
      '${sha256.convert(utf8.encode(jsonEncode(['page-v2', '$digest', 'ja', 'ko', PageTranslateSettingGlitch.ocrPlatform, context])))}.json',
    );
    final block = TranslatedBlockGlitch(
      const Rect.fromLTWH(0.1, 0.2, 0.3, 0.4),
      '原文',
      '원문',
    );
    key('')
      ..createSync(recursive: true)
      ..writeAsStringSync(jsonEncode([block.toJson()]));
    final read = await translatePageGlitch(
      page.path,
      source: 'ja',
      target: 'ko',
    );
    expect(read.single.target, '원문');
  });
}
