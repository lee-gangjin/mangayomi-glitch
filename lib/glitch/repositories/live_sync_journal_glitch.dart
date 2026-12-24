import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:isar_community/isar.dart';
import 'package:mangayomi/glitch/eval/mihon/source_glitch.dart';
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/glitch/models/live_sync_record_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/e2ee_journal_glitch.dart';
import 'package:mangayomi/glitch/utils/custom_cover_glitch.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/glitch/repositories/title_settings_files_glitch.dart';

String liveSyncIDGlitch() {
  final random = Random.secure();
  return base64UrlEncode(List.generate(24, (_) => random.nextInt(256)))
      .replaceAll('=', '');
}

class LiveSyncSettingsGlitch {
  const LiveSyncSettingsGlitch(this.values);
  final Map<String, dynamic> values;
}

class LiveSyncJournalGlitch {
  LiveSyncJournalGlitch(this.db, this.scope);
  final Isar db;
  final String scope;
  static final active = <Isar, LiveSyncJournalGlitch>{};
  bool applying = false;
  bool seeding = false;
  IsarCollection<LiveSyncRecordGlitch> get records => db.liveSyncRecordGlitchs;
  String recordKey(String kind, String entity) =>
      jsonEncode([scope, kind, entity]);

  LiveSyncRecordGlitch? getSync(String kind, String entity) =>
      records.getByKeySync(recordKey(kind, entity));
  Future<LiveSyncRecordGlitch?> get(String kind, String entity) =>
      records.getByKey(recordKey(kind, entity));
  LiveSyncRecordGlitch row(String kind, String entity, Object data) =>
      LiveSyncRecordGlitch()
        ..key = recordKey(kind, entity)
        ..scope = scope
        ..kind = kind
        ..entity = entity
        ..data = jsonEncode(data);

  static String? entity(Object value) => switch (value) {
    Manga m when m.isLocalArchive != true => 'work/${m.id}',
    Chapter c when (c.archivePath ?? '').isEmpty => 'chapter/${c.id}',
    Category c => 'category/${c.id}',
    History h => 'history/${h.id}',
    Settings _ => 'settings/reader',
    LiveSyncSettingsGlitch _ => 'settings/glitch',
    Source s => 'source/${s.id}',
    _ => null,
  };

  static Map<String, dynamic> value(Object object) => switch (object) {
    Manga m => {
      'id': m.id,
      'name': m.name,
      'link': m.link,
      'imageUrl': m.imageUrl,
      'description': m.description,
      'author': m.author,
      'artist': m.artist,
      'status': m.status.index,
      'itemType': m.itemType.index,
      'genre': m.genre,
      'favorite': m.favorite ?? false,
      'source': m.source,
      'lang': m.lang,
      'sourceId': m.sourceId,
      'dateAdded': m.dateAdded,
      'categories': m.categories ?? <int>[],
      'lastRead': m.lastRead,
      'cover': liveSyncCoverHashGlitch(m.customCoverImage),
    },
    Chapter c => {
      'id': c.id,
      'mangaId': c.mangaId,
      'name': c.name,
      'url': c.url,
      'dateUpload': c.dateUpload,
      'scanlator': c.scanlator,
      'isBookmarked': c.isBookmarked ?? false,
      'isRead': c.isRead ?? false,
      'lastPageRead': c.lastPageRead ?? '',
      'duration': c.duration,
      'thumbnailUrl': c.thumbnailUrl,
      'description': c.description,
    },
    Category c => {
      'id': c.id,
      'name': c.name,
      'forItemType': c.forItemType.index,
      'pos': c.pos,
      'hide': c.hide,
      'shouldUpdate': c.shouldUpdate,
    },
    History h => {
      'id': h.id,
      'mangaId': h.mangaId,
      'chapterId': h.chapterId,
      'date': h.date,
      'itemType': h.itemType.index,
      'readingTimeSeconds': h.readingTimeSeconds,
    },
    LiveSyncSettingsGlitch s => s.values,
    Settings s => {
      'defaultReaderMode': s.defaultReaderMode.index,
      'scaleType': s.scaleType.index,
      'showPagesNumber': s.showPagesNumber,
    },
    Source s => {
      'id': s.id,
      'lang': s.lang,
      'name': s.name,
      'repo': s.repo?.jsonUrl,
      'language': s.sourceCodeLanguage.name,
      if (catalogIdGlitch(s) != s.id) 'catalog': catalogIdGlitch(s),
    },
    _ => throw ArgumentError('Unsupported sync entity'),
  };

  List<(String, int)> dependencies(Object object) => switch (object) {
    Manga m => [
      if (m.sourceId != null) ('source', m.sourceId!),
      for (final id in m.categories ?? <int>[]) ('category', id),
    ],
    Chapter c => [if (c.mangaId != null) ('work', c.mangaId!)],
    History h => [if (h.chapterId != null) ('chapter', h.chapterId!)],
    _ => [],
  };
  IsarCollection<dynamic> _collection(String kind) => switch (kind) {
    'work' => db.mangas,
    'chapter' => db.chapters,
    'source' => db.sources,
    'category' => db.categorys,
    _ => throw ArgumentError(kind),
  };

  bool get clientSettings =>
      getSync('control', 'client_settings')?.data == 'true';

  bool get groupedReaderSettings =>
      getSync('control', 'grouped_reader_settings')?.data == 'true';

  bool get lenientIdentities =>
      getSync('control', 'lenient_identity')?.data == 'true';

  bool _localArchive(Object object) {
    final chapter = switch (object) {
      Chapter c => c,
      History h => db.chapters.getSync(h.chapterId ?? -1),
      _ => null,
    };
    final mangaId =
        chapter?.mangaId ?? (object is History ? object.mangaId : null);
    return (chapter?.archivePath ?? '').isNotEmpty ||
        (mangaId != null &&
            db.mangas
                    .where()
                    .idEqualTo(mangaId)
                    .isLocalArchiveProperty()
                    .findFirstSync() ==
                true);
  }

  void captureSync(Object object, {bool deleted = false, bool force = false}) {
    if (_localArchive(object)) return;
    final key = entity(object);
    if (key == null ||
        applying ||
        (object is Settings && groupedReaderSettings)) {
      return;
    }
    captureDependenciesSync(object);
    final previous = getSync('local', key);
    final remote = getSync(
      'remote',
      object is History ? 'chapter/${object.chapterId}' : key,
    );
    final parentId = object is Chapter
        ? object.mangaId
        : object is History
        ? object.mangaId
        : null;
    final parent = parentId == null
        ? null
        : getSync('remote', 'work/$parentId');
    final workGeneration = parent == null
        ? null
        : jsonDecode(parent.data)['generation'] as String?;
    final tail = previous == null
        ? null
        : jsonDecode(previous.data)['tail'] as String?;
    final pending = tail == null ? null : getSync('outbox', tail);
    final changes = _capture(
      key,
      object,
      previous,
      remote,
      deleted,
      pending,
      workGeneration,
      force,
    );
    for (final record in changes) {
      records.putSync(record);
    }
  }

  void captureDependenciesSync(Object object) {
    for (final (kind, id) in dependencies(object)) {
      final key = '$kind/$id';
      final upload =
          kind != 'source' &&
          getSync('server', key) == null &&
          getSync('remote', key) == null &&
          records
              .where()
              .entityEqualTo(key)
              .filter()
              .scopeEqualTo(scope)
              .kindEqualTo('outbox')
              .isEmptySync();
      if (getSync('local', key) == null || upload) {
        final dependency = _collection(kind).getSync(id);
        if (dependency is Manga &&
            (dependency.sourceId == null ||
                db.sources.getSync(dependency.sourceId!) == null)) {
          continue;
        }
        if (dependency == null) continue;
        final previous = getSync('local', key);
        final remembered = previous == null ? null : jsonDecode(previous.data);
        final tail = remembered?['tail'] as String?;
        if (upload &&
            tail != null &&
            (getSync('conflict', recordKey('outbox', tail)) != null ||
                getSync('excluded', recordKey('outbox', tail)) != null) &&
            jsonEncode(remembered['value']) == jsonEncode(value(dependency))) {
          continue;
        }
        captureSync(dependency, force: upload);
      }
    }
  }

  Future<void> capture(
    Object object, {
    bool deleted = false,
    bool force = false,
  }) async {
    final key = entity(object);
    if (key == null || applying) return;
    for (final (kind, id) in dependencies(object)) {
      final dependencyKey = '$kind/$id';
      final upload =
          kind != 'source' &&
          await get('server', dependencyKey) == null &&
          await get('remote', dependencyKey) == null &&
          await records
              .where()
              .entityEqualTo(dependencyKey)
              .filter()
              .scopeEqualTo(scope)
              .kindEqualTo('outbox')
              .isEmpty();
      if (await get('local', dependencyKey) == null || upload) {
        final dependency = await _collection(kind).get(id);
        if (dependency is Manga &&
            (dependency.sourceId == null ||
                await db.sources.get(dependency.sourceId!) == null)) {
          continue;
        }
        if (dependency == null) continue;
        final previous = await get('local', dependencyKey);
        final remembered = previous == null ? null : jsonDecode(previous.data);
        final tail = remembered?['tail'] as String?;
        if (upload &&
            tail != null &&
            (await get('conflict', recordKey('outbox', tail)) != null ||
                await get('excluded', recordKey('outbox', tail)) != null) &&
            jsonEncode(remembered['value']) == jsonEncode(value(dependency))) {
          continue;
        }
        await capture(dependency, force: upload);
      }
    }
    final previous = await get('local', key);
    final remote = await get(
      'remote',
      object is History ? 'chapter/${object.chapterId}' : key,
    );
    final parentId = object is Chapter
        ? object.mangaId
        : object is History
        ? object.mangaId
        : null;
    final parent = parentId == null
        ? null
        : await get('remote', 'work/$parentId');
    final workGeneration = parent == null
        ? null
        : jsonDecode(parent.data)['generation'] as String?;
    final tail = previous == null
        ? null
        : jsonDecode(previous.data)['tail'] as String?;
    final pending = tail == null ? null : await get('outbox', tail);
    for (final record in _capture(
      key,
      object,
      previous,
      remote,
      deleted,
      pending,
      workGeneration,
      force,
    )) {
      await records.put(record);
    }
  }

  List<LiveSyncRecordGlitch> _capture(
    String key,
    Object object,
    LiveSyncRecordGlitch? previous,
    LiveSyncRecordGlitch? remote,
    bool deleted,
    LiveSyncRecordGlitch? pending,
    String? workGeneration,
    bool force,
  ) {
    final before = previous == null
        ? <String, dynamic>{}
        : jsonDecode(previous.data) as Map<String, dynamic>;
    final after = value(object);
    final replaced =
        before['deleted'] == true &&
        !deleted &&
        ((object is Chapter &&
                (before['value']?['mangaId'] != after['mangaId'] ||
                    before['value']?['url'] != after['url'])) ||
            (object is Manga &&
                (before['value']?['sourceId'] != after['sourceId'] ||
                    before['value']?['link'] != after['link'])));
    if (!force &&
        jsonEncode(before['value']) == jsonEncode(after) &&
        before['deleted'] == deleted) {
      return [];
    }
    if (!deleted &&
        pending != null &&
        !pending.sealed &&
        (object is Chapter ||
            object is History ||
            object is Manga ||
            object is LiveSyncSettingsGlitch) &&
        before['deleted'] != true) {
      final previousValue = Map<String, dynamic>.from(before['value'] as Map);
      final changed = after.keys.where(
        (name) => jsonEncode(after[name]) != jsonEncode(previousValue[name]),
      );
      if (object is LiveSyncSettingsGlitch ||
          (object is Chapter &&
              changed.every(
                (name) =>
                    name == 'lastPageRead' ||
                    name == 'duration' ||
                    name == 'updatedAt',
              )) ||
          (object is History &&
              changed.every(
                (name) =>
                    name == 'date' ||
                    name == 'readingTimeSeconds' ||
                    name == 'updatedAt',
              )) ||
          (object is Manga && changed.every((name) => name == 'lastRead'))) {
        final data = Map<String, dynamic>.from(jsonDecode(pending.data) as Map);
        if (data['deleted'] != true &&
            (object is LiveSyncSettingsGlitch ||
                object is Manga ||
                data['work_generation'] == (workGeneration ?? '1'))) {
          final archived =
              object is LiveSyncSettingsGlitch &&
                  pending.data.contains('client.e2ee.')
              ? E2eeJournalGlitch(this).pendingSettings(data).toList()
              : const <LiveSyncRecordGlitch>[];
          if (force && object is LiveSyncSettingsGlitch) data['before'] = null;
          data['after'] = after;
          pending.data = jsonEncode(data);
          pending.urgent = pending.urgent || !seeding;
          previous!.data = jsonEncode({...before, 'value': after});
          return [...archived, pending, previous];
        }
      }
    }
    final id = liveSyncIDGlitch();
    final local = row('local', key, {
      'value': after,
      'deleted': deleted,
      'tail': object is Source ? null : id,
      'identity': replaced
          ? liveSyncIDGlitch()
          : before['identity'] ?? liveSyncIDGlitch(),
    });
    if (previous != null) local.id = previous.id;
    if (object is Source) return [local];
    if (deleted && object is Chapter) {
      local.data = jsonEncode({...jsonDecode(local.data), 'tail': null});
      return [local];
    }
    final intent =
        row('outbox', key, {
            'id': id,
            'before': force || replaced ? null : before['value'],
            'after': after,
            'deleted': deleted,
            'predecessor':
                force ||
                    replaced ||
                    (object is History &&
                        before['value']?['chapterId'] != object.chapterId)
                ? null
                : before['tail'],
            'basis': remote == null ? null : jsonDecode(remote.data),
            if (replaced) 'reset_identity': true,
            if ((object is Chapter ||
                    (object is Manga &&
                        after['favorite'] == true &&
                        (replaced || before['value']?['favorite'] != true))) &&
                !seeding &&
                remote != null &&
                jsonDecode(remote.data)['deleted'] == true)
              'readd': true,
            if (object is Chapter || object is History)
              'work_generation': workGeneration ?? '1',
          })
          ..key = recordKey('outbox', id)
          ..urgent =
              !seeding &&
              (object is History ||
                  object is Chapter && (object.lastPageRead ?? '').isNotEmpty);
    return [intent, local];
  }
}

extension LiveSyncWritesGlitch<T> on IsarCollection<T> {
  LiveSyncCollectionGlitch<T> get liveGlitch => LiveSyncCollectionGlitch(this);
}

class LiveSyncCollectionGlitch<T> {
  LiveSyncCollectionGlitch(this.collection);
  final IsarCollection<T> collection;
  LiveSyncJournalGlitch? get journal =>
      LiveSyncJournalGlitch.active[collection.isar];

  int putSync(T value) {
    final id = collection.putSync(value);
    journal?.captureSync(value as Object);
    return id;
  }

  Future<int> put(T value) async {
    final id = await collection.put(value);
    await journal?.capture(value as Object);
    return id;
  }

  List<int> putAllSync(List<T> values) {
    final ids = collection.putAllSync(values);
    final active = journal;
    if (active != null) {
      for (final value in values) {
        active.captureSync(value as Object);
      }
    }
    return ids;
  }

  Future<List<int>> putAll(List<T> values) async {
    final ids = await collection.putAll(values);
    final active = journal;
    if (active != null) {
      for (final value in values) {
        await active.capture(value as Object);
      }
    }
    return ids;
  }

  bool deleteSync(int id) {
    final active = journal;
    if (active != null) {
      final old = collection.getSync(id);
      if (old != null) active.captureSync(old as Object, deleted: true);
    }
    _wipeTitleGlitch(id);
    return collection.deleteSync(id);
  }

  void _wipeTitleGlitch(int id) {
    if (collection is IsarCollection<Manga>) {
      unawaited(wipeTitleSettingsGlitch(id).catchError((_) {}));
    }
  }

  Future<bool> delete(int id) async {
    final active = journal;
    if (active != null) {
      final old = await collection.get(id);
      if (old != null) await active.capture(old as Object, deleted: true);
    }
    _wipeTitleGlitch(id);
    return collection.delete(id);
  }

  int deleteAllSync(List<int> ids) {
    if (journal == null) {
      ids.forEach(_wipeTitleGlitch);
      return collection.deleteAllSync(ids);
    }
    return ids.where(deleteSync).length;
  }

  Future<int> deleteAll(List<int> ids) async {
    if (journal == null) {
      ids.forEach(_wipeTitleGlitch);
      return collection.deleteAll(ids);
    }
    var count = 0;
    for (final id in ids) {
      if (await delete(id)) count++;
    }
    return count;
  }

  void clearSync() {
    final active = journal;
    if (active != null) {
      for (final object in collection.where().findAllSync()) {
        active.captureSync(object as Object, deleted: true);
      }
    }
    collection.clearSync();
  }

  Future<void> clear() async {
    final active = journal;
    if (active != null) {
      for (final object in await collection.where().findAll()) {
        await active.capture(object as Object, deleted: true);
      }
    }
    await collection.clear();
  }
}
