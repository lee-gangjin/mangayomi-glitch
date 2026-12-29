import 'package:mangayomi/glitch/models/source_read_progress_glitch.dart';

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

  void captureSync(Object object, {bool deleted = false, bool force = false}) =>
      captureAllSync([object], deleted: deleted, force: force);

  Future<void> capture(
    Object object, {
    bool deleted = false,
    bool force = false,
  }) => captureAll([object], deleted: deleted, force: force);

  void captureAllSync(
    List<Object> objects, {
    bool deleted = false,
    bool force = false,
  }) {
    for (final step in _steps(objects, deleted, force)) {
      step.runSync();
    }
  }

  Future<void> captureAll(
    List<Object> objects, {
    bool deleted = false,
    bool force = false,
  }) async {
    for (final step in _steps(objects, deleted, force)) {
      await step.run();
    }
  }

  void captureDependenciesSync(Object object) {
    for (final step in _dependencySteps([object])) {
      step.runSync();
    }
  }

  _StepGlitch<List<LiveSyncRecordGlitch?>> _read(List<String> keys) =>
      _StepGlitch(
        () => records.getAllByKeySync(keys),
        () => records.getAllByKey(keys),
      );

  Iterable<_StepGlitch<Object?>> _synced(
    List<Object> objects,
    List<Object> kept,
  ) sync* {
    final archives = <int, bool>{};
    for (final object in objects) {
      var chapter = object is Chapter ? object : null;
      if (object is History) {
        final id = object.chapterId ?? -1;
        final read = _StepGlitch(
          () => db.chapters.getSync(id),
          () => db.chapters.get(id),
        );
        yield read;
        chapter = read.value;
      }
      if ((chapter?.archivePath ?? '').isNotEmpty) continue;
      final mangaId =
          chapter?.mangaId ?? (object is History ? object.mangaId : null);
      if (mangaId != null) {
        if (!archives.containsKey(mangaId)) {
          final query = db.mangas
              .where()
              .idEqualTo(mangaId)
              .isLocalArchiveProperty();
          final read = _StepGlitch(query.findFirstSync, query.findFirst);
          yield read;
          archives[mangaId] = read.value == true;
        }
        if (archives[mangaId]!) continue;
      }
      if (entity(object) == null || applying) continue;
      if (object is Settings) {
        final grouped = _read([
          recordKey('control', 'grouped_reader_settings'),
        ]);
        yield grouped;
        if (grouped.value.single?.data == 'true') continue;
      }
      kept.add(object);
    }
  }

  Iterable<_StepGlitch<Object?>> _dependencySteps(List<Object> objects) sync* {
    final checked = <String>{};
    for (final object in objects) {
      for (final (kind, id) in dependencies(object)) {
        final key = '$kind/$id';
        if (!checked.add(key)) continue;
        final known = _read([
          for (final state in const ['server', 'remote', 'local'])
            recordKey(state, key),
        ]);
        yield known;
        var upload =
            kind != 'source' &&
            known.value[0] == null &&
            known.value[1] == null;
        if (upload) {
          final query = records
              .where()
              .entityEqualTo(key)
              .filter()
              .scopeEqualTo(scope)
              .kindEqualTo('outbox');
          final unsent = _StepGlitch(query.isEmptySync, query.isEmpty);
          yield unsent;
          upload = unsent.value;
        }
        final previous = known.value[2];
        if (previous != null && !upload) continue;
        final found = _StepGlitch<Object?>(
          () => _collection(kind).getSync(id),
          () => _collection(kind).get(id),
        );
        yield found;
        final dependency = found.value;
        if (dependency == null) continue;
        if (dependency is Manga) {
          final sourceId = dependency.sourceId;
          if (sourceId == null) continue;
          final source = _StepGlitch(
            () => db.sources.getSync(sourceId),
            () => db.sources.get(sourceId),
          );
          yield source;
          if (source.value == null) continue;
        }
        final remembered = previous == null ? null : jsonDecode(previous.data);
        final tail = remembered?['tail'] as String?;
        if (upload &&
            tail != null &&
            jsonEncode(remembered['value']) == jsonEncode(value(dependency))) {
          final parked = _read([
            for (final state in const ['conflict', 'excluded'])
              recordKey(state, recordKey('outbox', tail)),
          ]);
          yield parked;
          if (parked.value.any((record) => record != null)) continue;
        }
        yield* _steps([dependency], false, upload);
      }
    }
  }

  Iterable<_StepGlitch<Object?>> _steps(
    List<Object> objects,
    bool deleted,
    bool force,
  ) sync* {
    final kept = <Object>[];
    yield* _synced(objects, kept);
    yield* _dependencySteps(kept);
    final generations = <int, String?>{};
    for (var start = 0; start < kept.length;) {
      final keys = <String>{};
      var end = start;
      while (end < kept.length && keys.add(entity(kept[end])!)) {
        end++;
      }
      final batch = kept.sublist(start, end);
      start = end;
      final parents = [
        for (final object in batch)
          switch (object) {
            Chapter c => c.mangaId,
            History h => h.mangaId,
            _ => null,
          },
      ];
      final unknown = {
        for (final id in parents)
          if (id != null && !generations.containsKey(id)) id,
      }.toList();
      final known = _read([
        for (final key in keys) recordKey('local', key),
        for (final object in batch)
          recordKey(
            'remote',
            object is History ? 'chapter/${object.chapterId}' : entity(object)!,
          ),
        for (final id in unknown) recordKey('remote', 'work/$id'),
      ]);
      yield known;
      for (final (index, id) in unknown.indexed) {
        final parent = known.value[batch.length * 2 + index];
        generations[id] = parent == null
            ? null
            : jsonDecode(parent.data)['generation'] as String?;
      }
      final tails = [
        for (final previous in known.value.take(batch.length))
          previous == null
              ? null
              : jsonDecode(previous.data)['tail'] as String?,
      ];
      final sent = _read([
        for (final tail in tails)
          if (tail != null) recordKey('outbox', tail),
      ]);
      yield sent;
      final pending = sent.value.iterator;
      final changes = [
        for (final (index, object) in batch.indexed)
          ..._capture(
            entity(object)!,
            object,
            known.value[index],
            known.value[batch.length + index],
            deleted,
            tails[index] != null && pending.moveNext() ? pending.current : null,
            generations[parents[index]],
            force,
          ),
      ];
      if (changes.isEmpty) continue;
      yield _StepGlitch(
        () => records.putAllSync(changes),
        () => records.putAll(changes),
      );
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

class _StepGlitch<T> {
  _StepGlitch(this.sync, this.async);
  final T Function() sync;
  final Future<T> Function() async;
  late T value;
  void runSync() => value = sync();
  Future<void> run() async => value = await async();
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
    if (value is Chapter) {
      stampChapterReadGlitch(
        value,
        collection.getSync(collection.schema.getId(value)),
      );
    }
    final id = collection.putSync(value);
    journal?.captureSync(value as Object);
    return id;
  }

  Future<int> put(T value) async {
    if (value is Chapter) {
      stampChapterReadGlitch(
        value,
        await collection.get(collection.schema.getId(value)),
      );
    }
    final id = await collection.put(value);
    await journal?.capture(value as Object);
    return id;
  }

  List<int> putAllSync(List<T> values) {
    if (values is List<Chapter>) {
      final before = collection.getAllSync(
        values.map(collection.schema.getId).toList(),
      );
      for (var i = 0; i < values.length; i++) {
        stampChapterReadGlitch(values[i], before[i]);
      }
    }
    final ids = collection.putAllSync(values);
    final active = journal;
    if (active != null) {
      active.captureAllSync(values.cast<Object>());
    }
    return ids;
  }

  Future<List<int>> putAll(List<T> values) async {
    if (values is List<Chapter>) {
      final before = await collection.getAll(
        values.map(collection.schema.getId).toList(),
      );
      for (var i = 0; i < values.length; i++) {
        stampChapterReadGlitch(values[i], before[i]);
      }
    }
    final ids = await collection.putAll(values);
    final active = journal;
    if (active != null) {
      await active.captureAll(values.cast<Object>());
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
