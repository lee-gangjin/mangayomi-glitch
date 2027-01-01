import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/cast/controller_glitch.dart';

class _Controller extends CastControllerGlitch {
  _Controller({super.preferencesFile});
  final commands = <Map<String, dynamic>>[];
  Completer<void>? sending;
  @override
  bool get connected => true;
  @override
  bool get loaded => content != null;
  @override
  Future<void> sendComicCommand(Map<String, dynamic> message) async {
    commands.add(message);
    if (message['type'] == 'SCROLL_BY') await sending?.future;
  }
}

CastContentGlitch comic(String owner) => CastContentGlitch.comic(
  owner: owner,
  title: 'Comic',
  pages: [() async => File('unused')],
  page: 0,
  onPage: (_) {},
  webtoon: true,
);

void main() {
  test(
    'touchpad choice survives reopening and corrupt preferences default safely',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'cast-preferences-',
      );
      final file = File('${directory.path}/remote.json');
      final first = _Controller(preferencesFile: () async => file);
      final second = _Controller(preferencesFile: () async => file);
      addTearDown(() async {
        first.dispose();
        second.dispose();
        await directory.delete(recursive: true);
      });
      await first.setTouchpad(true);
      await second.loadRemotePreferences();
      expect(second.touchpad, true);
      await second.setTouchpad(false);
      expect(await file.readAsString(), '{"touchpad":false}');
      await file.writeAsString('broken');
      final corrupt = _Controller(preferencesFile: () async => file);
      await corrupt.loadRemotePreferences();
      expect(corrupt.touchpad, false);
      corrupt.dispose();
    },
  );

  testWidgets(
    'drag batches deltas, serializes sends and cancels stale session work',
    (tester) async {
      final c = _Controller()
        ..content = comic('one')
        ..fitWidth = true
        ..touchpadSupported = true;
      addTearDown(c.dispose);
      c.sending = Completer<void>();
      for (var i = 0; i < 20; i++) {
        c.comicDrag(.01);
      }
      await tester.pump(const Duration(milliseconds: 34));
      expect(c.commands, hasLength(1));
      expect(c.commands.single['screens'], closeTo(.2, .0001));
      c.comicDrag(.3);
      await tester.pump(const Duration(milliseconds: 100));
      expect(c.commands, hasLength(1));
      c.sending!.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 34));
      expect(c.commands.last['screens'], .3);
      c.comicDrag(.4);
      c.stopOwner('one');
      await tester.pump(const Duration(milliseconds: 100));
      expect(c.connected, true);
      expect(c.content, null);
      expect(c.commands.where((v) => v['type'] == 'SCROLL_BY'), hasLength(2));
    },
  );

  test(
    'leaving a chapter restores its preview without ending the connection',
    () async {
      final c = _Controller();
      addTearDown(c.dispose);
      const preview = CastPreviewGlitch(
        key: 'one',
        title: 'Title',
        description: 'Description',
      );
      await c.preview(preview);
      await c.preview(preview);
      expect(c.commands, hasLength(1));
      c.content = comic('one');
      c.stopOwner('other');
      expect(c.content, isNotNull);
      c.stopOwner('one');
      await Future<void>.delayed(Duration.zero);
      expect(c.content, null);
      expect(c.connected, true);
      expect(c.commands.map((v) => v['type']), ['PREVIEW', 'STOP', 'PREVIEW']);
      expect(c.commands.last['title'], 'Title');
    },
  );

  test('a newer selection supersedes a preview before it can send', () async {
    final c = _Controller();
    addTearDown(c.dispose);
    final old = c.preview(
      const CastPreviewGlitch(key: 'old', title: 'Old', description: ''),
    );
    await c.preview(
      const CastPreviewGlitch(key: 'new', title: 'New', description: ''),
    );
    await old;
    expect(c.commands, hasLength(1));
    expect(c.commands.single['title'], 'New');
    c.content = comic('one');
    await c.preview(
      const CastPreviewGlitch(key: 'hidden', title: 'Hidden', description: ''),
    );
    expect(c.commands, hasLength(1));
  });

  CastContentGlitch chapter(
    String owner, {
    Future<bool> Function()? previous,
    Future<bool> Function()? next,
  }) => CastContentGlitch.comic(
    owner: owner,
    title: owner,
    pages: List.generate(
      3,
      (_) =>
          () async => File('unused'),
    ),
    page: 1,
    onPage: (_) {},
    previousChapter: previous,
    nextChapter: next,
  );

  Future<int> loadedPage(_Controller c, CastContentGlitch content) async {
    final loading = c.load(content).catchError((Object _) {});
    await Future<void>.delayed(Duration.zero);
    final page = content.page;
    await c.disconnect();
    await loading;
    c.commands.clear();
    return page;
  }

  test('a page turn past either end of a chapter opens the neighbour at the facing end', () async {
    final c = _Controller();
    addTearDown(c.dispose);
    final turns = <String>[];
    var accept = true;
    c.content = chapter(
      'two',
      previous: () async {
        turns.add('previous');
        return accept;
      },
      next: () async {
        turns.add('next');
        return accept;
      },
    );

    c.page = 1;
    await c.comicStep(1);
    expect(turns, isEmpty);
    expect(c.commands.single, {'type': 'PAGE', 'page': 2});

    c.page = 2;
    await c.comicStep(1);
    expect(turns, ['next']);
    expect(await loadedPage(c, chapter('three')), 0);
    expect(await loadedPage(c, chapter('three')), 1);

    c.content = chapter('two', previous: () async => accept);
    c.page = 0;
    await c.comicStep(-1);
    expect(await loadedPage(c, chapter('one')), 2);

    accept = false;
    c.content = chapter('two', previous: () async => accept);
    c.page = 0;
    await c.comicStep(-1);
    expect(await loadedPage(c, chapter('one')), 1);

    c.content = chapter('two');
    c.page = 2;
    await c.comicStep(1);
    expect(c.commands.single, {'type': 'PAGE', 'page': 2});
  });
}
