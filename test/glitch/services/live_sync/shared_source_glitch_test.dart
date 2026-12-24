import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/glitch/eval/mihon/source_glitch.dart';
import 'package:mangayomi/glitch/models/live_sync_record_glitch.dart';
import 'package:mangayomi/glitch/models/sync_chapter_alias_glitch.dart';
import 'package:mangayomi/glitch/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/account_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/apply_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/codec_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/outbox_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/shared_source_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/title_settings_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/unsynced_glitch.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/update.dart';

const _shared = '8341594492961776810';
final _key = 'mihon-$_shared'.hashCode;

class _ServerGlitch {
  final states = <String, Map<String, dynamic>>{};
  final seen = <String>{};
  var revision = 0;

  List<Map<String, dynamic>> accept(List<Map<String, dynamic>> mutations) {
    final touched = <String, Map<String, dynamic>>{};
    for (final m in mutations) {
      final key = liveSyncIdentityKeyGlitch(liveSyncMapGlitch(m['entity']));
      final state = states.putIfAbsent(
        key,
        () => {
          'id': 'state-${states.length}',
          'entity': m['entity'],
          'revision': '0',
          'generation': '1',
          'read_generation': '1',
          'lifecycle_revision': '0',
          if (m['entity']['kind'] == 'chapter') 'work_generation': '1',
          'deleted': false,
          'fields': <String, dynamic>{},
        },
      );
      touched[key] = state;
      if (!seen.add(m['id'] as String)) continue;
      final fields = state['fields'] as Map;
      if (m['field'] == 'lifecycle') {
        if (m['base_revision'] != state['lifecycle_revision']) continue;
        state['deleted'] = m['operation'] == 'delete';
        state['lifecycle_revision'] = state['revision'] = '${++revision}';
        continue;
      }
      if (m['base_revision'] !=
          (liveSyncMapGlitch(fields[m['field']])['revision'] ?? '0')) {
        continue;
      }
      state['revision'] = '${++revision}';
      fields[m['field']] = {'revision': '$revision', 'value': m['value']};
    }
    return copies(touched.values);
  }

  final sent = <String>[];
  Future<Map<String, dynamic>> call(Map<String, dynamic> body) async {
    final mutations = <Map<String, dynamic>>[
      for (final group in body['groups'] as List)
        for (final change in group['changes'] as List)
          {...liveSyncMapGlitch(group)..remove('changes'), ...change as Map},
    ];
    sent.addAll([
      for (final m in mutations)
        '${m['entity']['kind']} ${m['entity']['url']} ${m['field']}',
    ]);
    final touched = accept(mutations);
    return {
      'id': body['id'],
      'sequence': body['sequence'],
      'states': touched,
      'acks': [
        for (final m in mutations)
          {
            'id': m['id'],
            'status': 'accepted',
            'state_id':
                states[liveSyncIdentityKeyGlitch(
                  liveSyncMapGlitch(m['entity']),
                )]!['id'],
            'revision': '$revision',
          },
      ],
    };
  }

  Map<String, dynamic> change(String key, String field, Object? value) {
    final state = states[key]!;
    state['revision'] = '${++revision}';
    (state['fields'] as Map)[field] = {'revision': '$revision', 'value': value};
    return copies([state]).single;
  }

  List<Map<String, dynamic>> copies(Iterable<Map<String, dynamic>> list) =>
      (jsonDecode(jsonEncode(list.toList())) as List).cast();
}

class _DeviceGlitch {
  _DeviceGlitch(this.db, this.directory, String name)
    : journal = LiveSyncJournalGlitch(
        db,
        jsonEncode(['https://sync.example', 'account', name]),
      ) {
    LiveSyncJournalGlitch.active[db] = journal;
    db.writeTxnSync(() {
      db.settings.putSync(Settings());
      journal.records.putSync(journal.row('control', 'cursor', '1'));
    });
  }
  final Isar db;
  final Directory directory;
  final LiveSyncJournalGlitch journal;

  Source install(ItemType type, [String? repo]) {
    final listing =
        Source(
            id: _key,
            name: 'MyReadingManga',
            lang: 'ko',
            baseUrl: 'https://myreadingmanga.info',
            itemType: type,
            repo: Repo(
              jsonUrl: repo ?? 'https://example.org/${type.name}/index.json',
            ),
            version: '1.0',
          )
          ..sourceCodeLanguage = SourceCodeLanguage.mihon
          ..isAdded = true;
    preserveMihonIdGlitch(listing, _shared);
    final source = localMihonListingGlitch(listing, db.sources.getSync);
    db.writeTxnSync(() {
      db.sources.putSync(source);
      LiveSyncApplyGlitch(journal).remember(source);
    });
    return source;
  }

  Manga work(Source source, String name, String link) {
    final manga = Manga(
      source: source.name,
      author: '',
      artist: '',
      genre: [],
      imageUrl: '',
      lang: 'ko',
      link: link,
      name: name,
      status: Status.unknown,
      description: '',
      sourceId: source.id,
      itemType: source.itemType,
      favorite: true,
      dateAdded: 1766275200000,
    );
    db.writeTxnSync(() => db.mangas.liveGlitch.putSync(manga));
    return manga;
  }

  Chapter chapter(Manga manga, String name, String url, String page) {
    final chapter = Chapter(
      mangaId: manga.id,
      name: name,
      url: url,
      lastPageRead: page,
    );
    db.writeTxnSync(() => db.chapters.liveGlitch.putSync(chapter));
    return chapter;
  }

  final blocked = <String>{};
  List<Map<String, dynamic>> push() {
    final sent = <Map<String, dynamic>>[];
    db.writeTxnSync(() {
      for (final row
          in journal.records
              .where()
              .scopeKindEqualTo(journal.scope, 'outbox')
              .findAllSync()) {
        try {
          sent.addAll(
            (LiveSyncCodecGlitch(journal).prepare(row)['mutations'] as List)
                .cast(),
          );
        } on LiveSyncErrorGlitch catch (error) {
          expect(error.code, 'identity_conflict');
          blocked.add(row.entity);
        }
        journal.records.deleteSync(row.id);
      }
    });
    return sent;
  }

  List<bool> receive(List<Map<String, dynamic>> states) {
    app.isar = db;
    final apply = LiveSyncApplyGlitch(journal);
    final sorted = [...states]
      ..sort(
        (a, b) => '${b['entity']['kind']}'.compareTo('${a['entity']['kind']}'),
      );
    final results = <bool>[];
    db.writeTxnSync(
      () => apply.batch(() {
        for (final state in sorted) {
          apply.stage(state);
          results.add(apply.apply(state, reading: false));
        }
      }),
    );
    return results;
  }

  Manga named(String name) =>
      db.mangas.filter().nameEqualTo(name).findAllSync().single;
  Chapter chapterNamed(String name) =>
      db.chapters.filter().nameEqualTo(name).findAllSync().single;
}

void main() {
  final devices = <_DeviceGlitch>[];
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    try {
      await Isar.initializeIsarCore(download: true);
    } finally {
      HttpOverrides.global = overrides;
    }
  });
  tearDown(() async {
    for (final device in devices) {
      LiveSyncJournalGlitch.active.remove(device.db);
      await device.db.close(deleteFromDisk: true);
      device.directory.deleteSync(recursive: true);
    }
    devices.clear();
  });

  Future<_DeviceGlitch> device(String name) async {
    final directory = Directory.systemTemp.createTempSync('live_sync_shared');
    final db = await Isar.open(
      [
        LiveSyncRecordGlitchSchema,
        MangaSchema,
        ChapterSchema,
        DownloadSchema,
        CategorySchema,
        HistorySchema,
        SettingsSchema,
        SourceSchema,
        UpdateSchema,
        SyncChapterAliasGlitchSchema,
      ],
      directory: directory.path,
      name: name,
    );
    final result = _DeviceGlitch(db, directory, name);
    devices.add(result);
    app.isar = db;
    return result;
  }

  List<String> keys(_ServerGlitch server, String kind) => [
    for (final state in server.states.values)
      if (state['entity']['kind'] == kind) jsonEncode(state['entity']),
  ];

  for (final first in [ItemType.manga, ItemType.anime]) {
    final second = first == ItemType.manga ? ItemType.anime : ItemType.manga;
    test(
      'a library made before the second ${second.name} install keeps its '
      'keys, and a device that installed in the other order joins it',
      () async {
        final server = _ServerGlitch();
        final a = await device('a');
        final own = a.install(first);
        expect(own.id, _key);
        final title = a.work(own, '먼저', '/first/1/');
        a.chapter(title, '1화', '/first/1/c1', '4');
        final before = server.accept(a.push());
        a.receive(before);
        final works = keys(server, 'work'), chapters = keys(server, 'chapter');
        expect(jsonDecode(jsonDecode(works.single)['source_key'])[2], '$_key');

        final other = a.install(second);
        expect(other.id, isNot(_key));
        expect(a.push(), isEmpty);
        final late = a.work(other, '나중', '/second/1/');
        a.chapter(late, '1화 나중', '/second/1/c1', '2');
        expect(
          jsonDecode(
            titleSettingIdentitiesGlitch(a.journal, [
                  late.id!,
                ])[late.id]!.single['source_key']
                as String,
          )[2],
          '$_key',
        );
        a.receive(server.accept(a.push()));
        expect(keys(server, 'work'), hasLength(2));
        expect(keys(server, 'work'), contains(works.single));
        expect(keys(server, 'chapter'), contains(chapters.single));
        for (final key in keys(server, 'work')) {
          expect(jsonDecode(jsonDecode(key)['source_key'])[2], '$_key');
        }
        for (final state in server.states.values) {
          if (state['entity']['kind'] == 'work') {
            expect(state['fields']['metadata']['value']['source_id'], '$_key');
          }
        }

        final b = await device('b');
        final reversed = b.install(second);
        final moved = b.install(first);
        expect(reversed.id, _key);
        expect(moved.id, isNot(_key));
        final copy = b.work(moved, '먼저', '/first/1/');
        b.db.writeTxnSync(
          () => b.journal.records.deleteAllSync(
            b.journal.records
                .where()
                .scopeKindEqualTo(b.journal.scope, 'outbox')
                .idProperty()
                .findAllSync(),
          ),
        );
        expect(
          b.receive(server.copies(server.states.values)),
          everyElement(isTrue),
        );
        expect(b.named('먼저').id, copy.id);
        expect(b.named('먼저').sourceId, moved.id);
        expect(b.named('먼저').itemType, first);
        expect(b.named('나중').sourceId, reversed.id);
        expect(b.named('나중').itemType, second);
        expect(b.chapterNamed('1화').mangaId, b.named('먼저').id);
        expect(b.chapterNamed('1화').lastPageRead, '4');
        expect(b.push(), isEmpty);

        final read = b.chapterNamed('1화');
        b.db.writeTxnSync(
          () => b.db.chapters.liveGlitch.putSync(read..lastPageRead = '9'),
        );
        final added = b.work(moved, '새 작품', '/first/2/');
        b.chapter(added, '새 1화', '/first/2/c1', '3');
        final changed = server.accept(b.push());
        expect(keys(server, 'work'), hasLength(3));
        expect(keys(server, 'chapter'), hasLength(3));
        b.receive(changed);
        expect(a.receive(changed), everyElement(isTrue));
        expect(a.chapterNamed('1화').lastPageRead, '9');
        expect(a.named('새 작품').sourceId, own.id);
        expect(a.chapterNamed('새 1화').lastPageRead, '3');
        expect(a.db.mangas.countSync(), 3);
        expect(b.db.mangas.countSync(), 3);
        expect(a.db.chapters.countSync(), 3);
        expect(b.db.chapters.countSync(), 3);
        expect(a.push(), isEmpty);
        expect(b.push(), isEmpty);

        final c = await device('c');
        expect(
          c.receive(server.copies(server.states.values)),
          everyElement(isTrue),
        );
        expect(c.named('먼저').sourceId, _key);
        expect(c.named('나중').sourceId, _key);
        final taken = c.install(second);
        c.db.writeTxnSync(() => liveSyncRelinkSharedSourcesGlitch(c.journal));
        expect(c.named('먼저').sourceId, _key);
        final behind = c.install(first);
        expect(taken.id, _key);
        c.db.writeTxnSync(() => liveSyncRelinkSharedSourcesGlitch(c.journal));
        expect(c.named('먼저').sourceId, behind.id);
        expect(c.named('새 작품').sourceId, behind.id);
        expect(c.named('나중').sourceId, _key);
        expect(c.chapterNamed('1화').mangaId, c.named('먼저').id);
        expect(c.chapterNamed('1화').lastPageRead, '9');
        expect(c.push(), isEmpty);
        final again = c.chapterNamed('새 1화');
        c.db.writeTxnSync(
          () => c.db.chapters.liveGlitch.putSync(again..lastPageRead = '6'),
        );
        final sent = c.push();
        expect(sent.map((m) => m['field']), ['progress']);
        server.accept(sent);
        expect(keys(server, 'work'), hasLength(3));
        expect(keys(server, 'chapter'), hasLength(3));
      },
    );
  }

  test('one address on both media of a shared source stays two works when the '
      'catalogues differ', () async {
    final server = _ServerGlitch();
    final a = await device('a');
    final am = a.install(ItemType.manga), av = a.install(ItemType.anime);
    final m = a.work(am, '만화', '/same/1/'), v = a.work(av, '영상', '/same/1/');
    a.chapter(m, '만화 1화', '/same/1/c1', '7');
    a.chapter(v, '영상 1화', '/same/1/c1', '3');
    final ids = titleSettingIdentitiesGlitch(a.journal);
    expect({
      ids[m.id]!.single['source_key'],
      ids[v.id]!.single['source_key'],
    }, hasLength(2));
    a.receive(server.accept(a.push()));
    expect(a.blocked, isEmpty);
    expect(keys(server, 'work'), hasLength(2));
    expect(keys(server, 'chapter'), hasLength(2));

    final b = await device('b');
    b.install(ItemType.anime);
    b.install(ItemType.manga);
    final c = await device('c');
    void same(_DeviceGlitch d, String manga, String anime, bool kept) {
      expect(d.db.mangas.countSync(), 2);
      expect(d.db.chapters.countSync(), 2);
      expect(d.named('만화').itemType, ItemType.manga);
      expect(d.named('영상').itemType, ItemType.anime);
      expect(d.named('만화').favorite, true);
      expect(d.named('영상').favorite, kept);
      expect(d.chapterNamed('만화 1화').mangaId, d.named('만화').id);
      expect(d.chapterNamed('영상 1화').mangaId, d.named('영상').id);
      expect(d.chapterNamed('만화 1화').lastPageRead, manga);
      expect(d.chapterNamed('영상 1화').lastPageRead, anime);
    }

    for (final d in [b, c]) {
      expect(
        d.receive(server.copies(server.states.values)),
        everyElement(isTrue),
      );
      same(d, '7', '3', true);
      expect(d.push(), isEmpty);
    }

    a.db.writeTxnSync(
      () => a.db.chapters.liveGlitch.putSync(
        a.chapterNamed('만화 1화')..lastPageRead = '9',
      ),
    );
    b.db.writeTxnSync(() {
      b.db.chapters.liveGlitch.putSync(
        b.chapterNamed('영상 1화')..lastPageRead = '8',
      );
      b.db.mangas.liveGlitch.putSync(b.named('영상')..favorite = false);
    });
    final fromA = a.push(), fromB = b.push();
    expect(fromA.map((m) => m['field']), ['progress']);
    expect(fromB.map((m) => m['field']).toSet(), {'progress', 'favorite'});
    final changed = [...server.accept(fromA), ...server.accept(fromB)];
    for (var round = 0; round < 3; round++) {
      for (final d in [a, b, c]) {
        expect(d.receive(server.copies(changed)), everyElement(isTrue));
        same(d, '9', '8', false);
        expect(d.push(), isEmpty);
        expect(d.blocked, isEmpty);
      }
    }
    expect(keys(server, 'work'), hasLength(2));
    expect(keys(server, 'chapter'), hasLength(2));
  });

  test('one key for both media keeps the first work on the server and the '
      'other on the device', () async {
    const both = 'https://example.org/both/index.json';
    final server = _ServerGlitch();
    final a = await device('a');
    final am = a.install(ItemType.manga, both);
    final av = a.install(ItemType.anime, both);
    final m = a.work(am, '만화', '/same/1/'), v = a.work(av, '영상', '/same/1/');
    a.chapter(m, '만화 1화', '/same/1/c1', '7');
    final episode = a.chapter(v, '영상 1화', '/same/1/c1', '3');
    void local(_DeviceGlitch d, String name, String page) {
      expect(d.named(name).itemType, ItemType.anime);
      expect(d.named(name).favorite, true);
      expect(d.chapterNamed('$name 1화').mangaId, d.named(name).id);
      expect(d.chapterNamed('$name 1화').lastPageRead, page);
    }

    void held(String page) {
      expect(keys(server, 'work'), hasLength(1));
      expect(keys(server, 'chapter'), hasLength(1));
      for (final state in server.states.values) {
        final fields = state['fields'] as Map;
        if (state['entity']['kind'] == 'work') {
          expect(fields['metadata']['value']['item_type'], 'manga');
          expect(fields['metadata']['value']['name'], '만화');
        } else {
          expect(fields['progress']['value']['kind'], 'page');
          expect(fields['progress']['value']['position'], int.parse(page));
        }
      }
    }

    a.receive(server.accept(a.push()));
    expect(a.blocked, {'work/${v.id}', 'chapter/${episode.id}'});
    held('7');
    local(a, '영상', '3');
    expect(a.named('영상').sourceId, av.id);
    expect(a.chapterNamed('만화 1화').lastPageRead, '7');
    expect(titleSettingIdentitiesGlitch(a.journal).keys, [m.id]);

    a.blocked.clear();
    a.db.writeTxnSync(() {
      a.db.chapters.liveGlitch.putSync(episode..lastPageRead = '4');
      a.db.chapters.liveGlitch.putSync(
        a.chapterNamed('만화 1화')..lastPageRead = '8',
      );
    });
    final next = a.push();
    expect(next.map((m) => m['field']), ['progress']);
    expect(a.blocked, contains('chapter/${episode.id}'));
    final states = server.accept(next);
    a.receive(states);
    held('8');
    local(a, '영상', '4');

    for (final first in [true, false]) {
      final b = await device(first ? 'b' : 'c');
      final bv = b.install(ItemType.anime, both);
      b.install(ItemType.manga, both);
      b.chapter(b.work(bv, '녹화', '/same/1/'), '녹화 1화', '/same/1/c1', '5');
      if (first) server.accept(b.push());
      held('8');
      expect(
        b.receive(server.copies(server.states.values)),
        everyElement(isTrue),
      );
      local(b, '녹화', '5');
      expect(b.named('만화').itemType, ItemType.manga);
      expect(b.chapterNamed('만화 1화').lastPageRead, '8');
      expect(b.db.mangas.countSync(), 2);
      expect(b.db.chapters.countSync(), 2);
      b.blocked.clear();
      b.db.writeTxnSync(
        () => b.db.chapters.liveGlitch.putSync(
          b.chapterNamed('녹화 1화')..lastPageRead = '6',
        ),
      );
      for (var round = 0; round < 3; round++) {
        expect(b.push(), isEmpty);
      }
      expect(b.blocked, isNotEmpty);
      held('8');
      local(b, '녹화', '6');
    }

    final key = server.states.keys.firstWhere((k) => k.contains('"work"'));
    a.receive([
      server.change(key, 'metadata', {
        'name': '뒤바뀜',
        'item_type': 'anime',
        'source_id': '$_key',
      }),
    ]);
    expect(a.db.mangas.countSync(), 2);
    expect(a.named('뒤바뀜').id, v.id);
    expect(a.named('뒤바뀜').itemType, ItemType.anime);
    expect(a.chapterNamed('영상 1화').mangaId, v.id);
    expect(a.chapterNamed('영상 1화').lastPageRead, '4');
    expect(a.named('만화').id, m.id);
    expect(a.named('만화').itemType, ItemType.manga);
    expect(a.chapterNamed('만화 1화').lastPageRead, '8');
    a.blocked.clear();
    a.db.writeTxnSync(
      () => a.db.mangas.liveGlitch.putSync(a.named('만화')..favorite = false),
    );
    expect(a.push(), isEmpty);
    expect(a.blocked, {'work/${m.id}'});

    a.receive([
      server.change(key, 'metadata', {'name': '이름만'}),
    ]);
    expect(a.db.mangas.countSync(), 2);
    expect(a.named('이름만').id, v.id);
    expect(a.named('이름만').itemType, ItemType.anime);
    expect(a.named('만화').id, m.id);
    expect(a.chapterNamed('만화 1화').lastPageRead, '8');
  });

  test('a new work on a Mihon source goes up before its chapters', () async {
    final a = await device('a');
    final shared = a.install(ItemType.manga);
    final plain = Source(
      id: 5,
      name: 'plain',
      lang: 'ko',
      repo: Repo(jsonUrl: 'https://example.org/plain.json'),
    );
    a.db.writeTxnSync(() {
      a.db.sources.putSync(plain);
      LiveSyncApplyGlitch(a.journal).remember(plain);
      a.journal.records.putSync(a.journal.row('control', 'sync_protocol', 3));
    });
    a.chapter(a.work(shared, '새 작품', '/new/1/'), '1화', '/new/1/c1', '2');
    a.chapter(a.work(plain, '평범', '/plain/1/'), '1화', '/plain/1/c1', '2');
    final sent = <String>[];
    final outbox = LiveSyncOutboxGlitch(a.journal, (body) async {
      for (final group in body['groups'] as List) {
        final entity = group['entity'] as Map;
        sent.add('${entity['kind']} ${entity['url']}');
      }
      throw const LiveSyncErrorGlitch('offline');
    });
    await expectLater(outbox.push(), throwsA(isA<LiveSyncErrorGlitch>()));
    expect(sent.toSet(), {
      'work /new/1/',
      'work /plain/1/',
      'chapter /plain/1/c1',
    });
  });

  test('removing one chapter alone sends nothing', () async {
    final server = _ServerGlitch();
    final a = await device('a');
    final work = a.work(a.install(ItemType.manga), '작품', '/one/1/');
    final chapter = a.chapter(work, '1화', '/one/1/c1', '2');
    a.receive(server.accept(a.push()));
    a.db.writeTxnSync(() => a.db.chapters.liveGlitch.deleteSync(chapter.id!));
    expect(a.push(), isEmpty);
    expect(keys(server, 'chapter'), hasLength(1));
    expect(server.states.values.map((state) => state['deleted']), [
      false,
      false,
    ]);
  });

  test(
    'a chapter waits while the metadata of its work names no source',
    () async {
      final server = _ServerGlitch();
      final a = await device('a');
      final work = a.work(a.install(ItemType.anime), '영상', '/one/1/');
      a.chapter(work, '1화', '/one/1/c1', '3');
      a.receive(server.accept(a.push()));
      final key = server.states.keys.firstWhere((k) => k.contains('"work"'));
      final whole = Map<String, dynamic>.from(
        server.states[key]!['fields']['metadata']['value'] as Map,
      );
      server.change(key, 'metadata', {'name': '이름만'});
      final b = await device('b');
      expect(b.receive(server.copies(server.states.values)), [true, false]);
      expect(b.db.chapters.countSync(), 0);
      server.change(key, 'metadata', whole..remove('item_type'));
      expect(
        b.receive(server.copies(server.states.values)),
        everyElement(isTrue),
      );
      expect(b.chapterNamed('1화').lastPageRead, '3');
    },
  );

  for (final (evidence, both) in [
    ('same', true),
    ('other', true),
    ('none', true),
    ('none', false),
  ]) {
    test('a new chapter and its history on a work of unknown kind, '
        '${both ? 'both kinds' : 'one kind'} installed, then $evidence '
        'evidence', () async {
      final server = _ServerGlitch();
      const repo = 'https://example.org/both.json';
      final p = await device('p');
      p.chapter(
        p.work(p.install(ItemType.manga, repo), '서버 작품', '/same/1/'),
        '1화',
        '/same/1/c1',
        '7',
      );
      p.receive(server.accept(p.push()));
      final key = server.states.keys.firstWhere((k) => k.contains('"work"'));
      final whole = Map<String, dynamic>.from(
        server.states[key]!['fields']['metadata']['value'] as Map,
      );
      server.change(key, 'metadata', {...whole}..remove('item_type'));

      final a = await device('a');
      final source = a.install(ItemType.manga, repo);
      if (both) a.install(ItemType.anime, repo);
      final plain = Source(
        id: 5,
        name: 'plain',
        lang: 'ko',
        repo: Repo(jsonUrl: 'https://example.org/plain.json'),
      );
      a.db.writeTxnSync(() {
        a.db.sources.putSync(plain);
        LiveSyncApplyGlitch(a.journal).remember(plain);
        a.journal.records.putSync(a.journal.row('control', 'sync_protocol', 3));
      });
      a.work(source, '내 작품', '/same/1/');
      a.push();
      expect(
        a.receive(server.copies(server.states.values)),
        everyElement(isTrue),
      );
      expect(a.db.mangas.countSync(), 1);
      final work = a.named('서버 작품');
      expect(a.db.chapters.countSync(), 1);

      final added = a.chapter(work, '2화', '/same/1/c2', '1');
      a.db.writeTxnSync(
        () => a.db.historys.liveGlitch.putSync(
          History(
            itemType: ItemType.manga,
            chapterId: added.id,
            mangaId: work.id,
            date: '42',
          ),
        ),
      );
      a.chapter(a.work(plain, '평범', '/plain/1/'), '1화', '/plain/1/c1', '2');
      final outbox = LiveSyncOutboxGlitch(a.journal, server.call);
      List<String> parked() {
        a.db.writeTxnSync(() {
          for (final row
              in a.journal.records
                  .where()
                  .scopeKindEqualTo(a.journal.scope, 'conflict')
                  .findAllSync()) {
            row.kind = 'excluded';
            row.key = a.journal.recordKey('excluded', row.entity);
            a.journal.records.putSync(row);
          }
        });
        return [
          for (final row
              in a.journal.records
                  .where()
                  .scopeKindEqualTo(a.journal.scope, 'excluded')
                  .findAllSync())
            [
              '${jsonDecode(row.data)['local']}'.split('/').first,
              jsonDecode(row.data)['reason'],
            ].join(' '),
        ]..sort();
      }

      Future<void> drain() async {
        for (var round = 0; round < 30 && await outbox.push(); round++) {}
        a.db.writeTxnSync(
          () => liveSyncRetryKnownMediaGlitch(
            a.journal,
            (key) => key.startsWith('chapter/')
                ? a.db.chapters.getSync(int.parse(key.substring(8)))
                : a.db.historys.getSync(int.parse(key.split('/').last)),
          ),
        );
        for (var round = 0; round < 30 && await outbox.push(); round++) {}
      }

      Iterable<String> to(String chapter) =>
          server.sent.where((sent) => sent.startsWith('chapter $chapter '));
      await drain();
      expect(to('/plain/1/c1'), isNotEmpty);
      if (!both) {
        expect(to('/same/1/c2'), isNotEmpty);
        expect(parked(), isEmpty);
        return;
      }
      expect(to('/same/1/c2'), isEmpty);
      expect(parked(), ['chapter media_unknown', 'history media_unknown']);
      final quiet = server.sent.length;
      await drain();
      expect(server.sent, hasLength(quiet));
      expect(a.chapterNamed('2화').lastPageRead, '1');
      expect(a.db.historys.countSync(), 1);
      if (evidence == 'none') return;

      server.change(key, 'metadata', {
        ...whole,
        'item_type': evidence == 'same' ? 'manga' : 'anime',
      });
      a.receive(server.copies(server.states.values));
      parked();
      await drain();
      await drain();
      expect(a.chapterNamed('2화').lastPageRead, '1');
      expect(a.db.historys.countSync(), 1);
      if (evidence == 'same') {
        expect(to('/same/1/c2'), isNotEmpty);
        expect(to('/same/1/c2').toSet(), hasLength(to('/same/1/c2').length));
        expect(parked(), isEmpty);
        expect(keys(server, 'chapter'), hasLength(3));
      } else {
        expect(server.sent, hasLength(quiet));
        expect(parked(), [
          'chapter identity_conflict',
          'history identity_conflict',
        ]);
        expect(keys(server, 'chapter'), hasLength(2));
      }
    });
  }
}
