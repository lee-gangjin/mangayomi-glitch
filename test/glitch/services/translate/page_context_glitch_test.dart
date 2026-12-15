import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/repositories/page_translation_cache_glitch.dart';
import 'package:mangayomi/glitch/services/isolate_service_glitch.dart';
import 'package:mangayomi/glitch/services/translate/page_context_glitch.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late PathProviderPlatform old;
  late PageContextGlitch context;
  late GlitchRequestCancellation cancellation;
  var calls = 0;
  const snapshot = {
    'character_profiles': 'Mina',
    'speech_style': 'polite',
    'past_story': 'arrived',
  };
  final inputs = <Object?>[];
  Future<Map<String, String>> summarize(
    Map<String, String>? previous,
    List<Map<String, String>> pairs,
  ) async {
    calls++;
    inputs.add([previous, pairs]);
    return {...snapshot, 'past_story': 'batch $calls'};
  }

  Future<void> record(int page, {PageSummaryGlitch? generate}) =>
      context.record(
        page,
        ['source $page'],
        ['target $page'],
        generate ?? summarize,
        cancellation,
      );
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('context594');
    old = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Paths(directory.path);
    context = PageContextGlitch(
      'series:chapter:ja:ko:model',
      '1:2',
      pageTranslationCacheGlitch.version('1:2'),
    );
    cancellation = GlitchRequestCancellation();
    calls = 0;
    inputs.clear();
  });
  tearDown(() async {
    PathProviderPlatform.instance = old;
    await directory.delete(recursive: true);
  });

  test(
    'legacy evidence hashes survive gaps, resume and a middle edit',
    () async {
      await record(0);
      await record(2);
      final file = Directory('${directory.path}/glitch_translate')
          .listSync()
          .whereType<File>()
          .single;
      final state = jsonDecode(await file.readAsString()) as Map;
      final snapshots = state['snapshots'] as List;
      snapshots.first['evidence'] = [0];
      snapshots.last['evidence'] = [0, 2];
      final hash = sha256
          .convert(utf8.encode(jsonEncode(snapshots.last)))
          .toString();
      await file.writeAsString(jsonEncode(state));
      expect(await context.evidenceBefore(3), hash);
      await record(3);
      final saved = jsonDecode(await file.readAsString())['snapshots'] as List;
      expect(saved.last['basedOn'], hash);
      expect(saved.last['evidence'], [
        [0, 0],
        [2, 3],
      ]);
      expect(await context.evidenceBefore(3), hash);
      await context.prepare(2, ['changed'], cancellation);
      expect(await context.before(4), await context.before(1));
      await record(1);
      expect(
        jsonDecode(await file.readAsString())['snapshots'].last['evidence'],
        [
          [0, 1],
        ],
      );
    },
  );

  test('non-object cache roots are discarded and regenerated', () async {
    await record(0);
    final file = Directory('${directory.path}/glitch_translate')
        .listSync()
        .whereType<File>()
        .single;
    for (final contents in ['[]', 'null', '"invalid"']) {
      await file.writeAsString(contents);
      expect(await context.before(1), isNull);
      expect(await context.previous(1), isNull);
      await record(0);
      expect(await context.before(1), isNotNull);
    }
  });

  test(
    'previous selects the nearest earlier nonempty pair in any key order',
    () async {
      await record(0);
      final file = Directory('${directory.path}/glitch_translate')
          .listSync()
          .whereType<File>()
          .single;
      final state = jsonDecode(await file.readAsString()) as Map;
      state['pending'] = {
        '8': {'text': 'future', 'translation': 'future'},
        '3': {'text': 'nearest', 'translation': 'nearest target'},
        '1': {'text': 'older', 'translation': 'older target'},
        '4': null,
      };
      await file.writeAsString(jsonEncode(state));
      expect(await context.previous(5), (
        source: 'nearest',
        target: 'nearest target',
      ));
      expect(await context.previous(3), (
        source: 'older',
        target: 'older target',
      ));
      expect(await context.previous(1), isNull);
    },
  );

  test(
    'each successful page updates once and only earlier evidence is used',
    () async {
      await record(0);
      expect(calls, 1);
      expect(await context.before(0), isNull);
      expect((await context.before(1))!['past_story'], 'batch 1');
      await record(0);
      await record(2);
      await record(1);
      expect(calls, 3);
      expect(
        (inputs.last as List).first,
        containsPair('past_story', 'batch 1'),
      );
      expect((await context.before(2))!['past_story'], 'batch 3');
      final reopened = PageContextGlitch(context.scope, '1:2', context.version);
      await reopened.record(
        2,
        ['source 2'],
        ['target 2'],
        summarize,
        cancellation,
      );
      expect(calls, 4);
      await reopened.record(
        2,
        ['source 2'],
        ['target 2'],
        summarize,
        cancellation,
      );
      expect(calls, 4);
      expect(
        await PageContextGlitch(
          'other-scope',
          '1:2',
          context.version,
        ).before(9),
        isNull,
      );
    },
  );

  test('next chapter inherits the nearest earlier summary', () async {
    final two = PageContextGlitch('two', '1:3', 0, priorChapter: context);
    final three = PageContextGlitch('three', '1:4', 0, priorChapter: two);
    expect(await three.before(0), isNull);
    await record(0);
    expect((await two.before(0))!['past_story'], 'batch 1');
    expect((await three.before(0))!['past_story'], 'batch 1');
    await record(2);
    expect((await three.before(0))!['past_story'], 'batch 2');
    await two.record(0, ['source'], ['target'], summarize, cancellation);
    expect((await three.before(0))!['past_story'], 'batch 3');
    expect((await two.before(0))!['past_story'], 'batch 2');
    expect(await context.before(0), isNull);
    await three.record(0, ['source'], ['target'], summarize, cancellation);
    expect((await three.before(1))!['past_story'], 'batch 4');
    await record(1);
    expect((await two.before(0))!['past_story'], 'batch 2');
    await two.prepare(0, ['changed'], cancellation);
    expect((await three.before(1))!['past_story'], 'batch 2');
  });

  test('failed or cancelled summary keeps valid previous evidence', () async {
    await record(0);
    await expectLater(
      record(
        1,
        generate: (_, _) async {
          throw const FormatException('failure');
        },
      ),
      throwsFormatException,
    );
    expect((await context.before(2))!['past_story'], 'batch 1');
    final started = Completer<void>();
    final release = Completer<void>();
    final work = record(
      2,
      generate: (_, _) async {
        started.complete();
        await release.future;
        return snapshot;
      },
    );
    await started.future;
    cancellation.cancel();
    release.complete();
    await expectLater(work, throwsA(isA<GlitchRequestCancelled>()));
    expect((await context.before(3))!['past_story'], 'batch 1');
  });

  test('UTF8 snapshot and evidence budgets are enforced', () async {
    expect(
      () => pageSnapshotGlitch({...snapshot, 'speech_style': '한' * 1366}),
      throwsFormatException,
    );
    expect(
      () => pageSnapshotGlitch({...snapshot, 'extra': ''}),
      throwsFormatException,
    );
    await expectLater(
      context.record(0, ['한' * 11000], ['번역'], summarize, cancellation),
      throwsFormatException,
    );
    expect(calls, 0);
    expect(await context.before(1), isNull);
  });
  test('forward jumps never use a later snapshot for skipped pages', () async {
    for (final page in [0, 23, 51]) {
      await record(page);
    }
    final reopened = PageContextGlitch(context.scope, '1:2', context.version);
    for (final page in [21, 22, 23, 24, 25, 51, 52, 0, 1]) {
      expect(
        (await reopened.before(page))?['past_story'],
        page == 0
            ? null
            : page <= 23
            ? 'batch 1'
            : page <= 51
            ? 'batch 2'
            : 'batch 3',
      );
    }
    expect(calls, 3);
  });
  test('large summaries survive 60 pages, jumps and disk reload without generation', () async {
    final large = {
      'character_profiles': '인물' * 600,
      'speech_style': '말투' * 300,
      'past_story': '사건' * 400,
    };
    for (var page = 0; page < 60; page++) {
      await record(page, generate: (_, _) async => large);
    }
    final file = Directory('${directory.path}/glitch_translate')
        .listSync()
        .whereType<File>()
        .single;
    expect(await file.length(), greaterThan(65536));
    final reopened = PageContextGlitch(context.scope, '1:2', context.version);
    for (final page in [21, 22, 23, 24, 25, 51, 59, 1, 0, 59]) {
      expect(await reopened.before(page), page == 0 ? null : large);
    }
    expect(calls, 0);
    await expectLater(
      record(
        60,
        generate: (_, _) async => {...large, 'past_story': '한' * 1366},
      ),
      throwsFormatException,
    );
    expect(await reopened.before(61), large);
    expect(
      (jsonDecode(await file.readAsString()) as Map)['snapshots'],
      hasLength(60),
    );
  });
  test('empty pages need no generation; changed source invalidates the inherited summary', () async {
    context = PageContextGlitch(
      'empty-complete',
      '1:2',
      context.version,
      pageCount: 2,
    );
    await record(0);
    await context.record(1, [], [], summarize, cancellation);
    expect(calls, 1);
    final next = PageContextGlitch(
      'next-empty',
      '1:3',
      0,
      priorChapter: context,
    );
    expect(await next.before(0), isNotNull);
    await context.prepare(0, ['changed'], cancellation);
    expect(await next.before(0), isNull);
    expect(await context.before(2), isNull);
  });

  test('changed prior chapter invalidates dependent snapshots', () async {
    context = PageContextGlitch(
      'prior-change',
      '1:2',
      context.version,
      pageCount: 1,
    );
    await record(0);
    final next = PageContextGlitch(
      'dependent',
      '1:3',
      0,
      priorChapter: context,
      pageCount: 1,
    );
    await next.record(0, ['source'], ['target'], summarize, cancellation);
    expect((await next.before(1))!['past_story'], 'batch 2');
    await context.prepare(0, ['changed'], cancellation);
    expect(await next.before(1), isNull);
    await context.record(0, ['changed'], ['target'], summarize, cancellation);
    expect((await next.before(1))!['past_story'], 'batch 3');
  });
  test(
    'previous is the last nonblank bubble and survives empty pages',
    () async {
      await context.record(
        0,
        ['first', 'last', '  '],
        ['one', 'two', '  '],
        summarize,
        cancellation,
      );
      expect(await context.previous(0), isNull);
      expect(await context.previous(1), (source: 'last', target: 'two'));
      await context.record(1, [], [], summarize, cancellation);
      expect(await context.previous(2), (source: 'last', target: 'two'));
      expect(calls, 1);
      final saved = await context.before(2);
      await context.record(1, [], [], summarize, cancellation);
      expect(await context.before(2), saved);
      expect(calls, 1);
    },
  );
}
