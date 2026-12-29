import 'package:mangayomi/glitch/models/source_read_progress_glitch.dart';

import 'dart:convert';

import 'package:isar_community/isar.dart';
import 'package:mangayomi/glitch/eval/mihon/source_glitch.dart';
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/glitch/models/live_sync_record_glitch.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/glitch/services/live_sync/account_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/codec_glitch.dart';
import 'package:mangayomi/glitch/utils/custom_cover_glitch.dart';
import 'package:mangayomi/glitch/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/utils/extensions/string_extensions.dart';

void liveSyncReaderPageIndexGlitch(Isar db, Chapter chapter) {
  if (chapter.isRead == true) return;
  liveSyncReaderPageIndexesGlitch(db, {
    chapter.id!: (int.tryParse(chapter.lastPageRead ?? '') ?? 1) - 1,
  });
}

void liveSyncReaderPageIndexesGlitch(
  Isar db,
  Map<int, int> updates, {
  bool markUpdated = true,
}) {
  if (updates.isEmpty) return;
  final settings = db.settings.getSync(227) ?? Settings();
  final pages = settings.chapterPageIndexList ?? [];
  final counts = <int, int>{}, indexes = <int, int>{};
  for (final page in pages) {
    final id = page.chapterId;
    if (id == null || !updates.containsKey(id)) continue;
    counts.update(id, (count) => count + 1, ifAbsent: () => 1);
    indexes[id] = page.index ?? 0;
  }
  if (!updates.entries.any(
    (entry) => entry.value <= 0
        ? counts.containsKey(entry.key)
        : counts[entry.key] != 1 || indexes[entry.key] != entry.value,
  )) {
    return;
  }
  settings.chapterPageIndexList = [
    for (final page in pages)
      if (!updates.containsKey(page.chapterId)) page,
    for (final entry in updates.entries)
      if (entry.value > 0)
        ChapterPageIndex(chapterId: entry.key, index: entry.value),
  ];
  if (markUpdated) settings.updatedAt = DateTime.now().millisecondsSinceEpoch;
  settingsRepository.putSyncIn(db, settings);
}

class LiveSyncApplyGlitch {
  LiveSyncApplyGlitch(this.journal);
  final LiveSyncJournalGlitch journal;
  Isar get db => journal.db;
  late final bool _lenient = journal.lenientIdentities;

  Map<int, int>? _readerIndexes;
  Map<int, Map<String, List<int>>>? _chapterURLs;
  Map<int, Map<String, List<Manga>>>? _unmappedWorks;
  bool _noPending = false;
  String? deferredReason;

  Set<String> _urls(String raw) {
    final local = normalizeLiveSyncURLGlitch(raw, lenient: _lenient);
    return {
      local,
      (_lenient ? lenientLiveSyncURLGlitch : serverLiveSyncURLGlitch)(local) ??
          local,
    };
  }

  Chapter? _findChapter(int work, Set<String> urls) {
    final cache = _chapterURLs;
    Map<String, List<int>> load() {
      final result = <String, List<int>>{};
      for (final chapter
          in db.chapters.where().mangaIdEqualToAnyIsRead(work).findAllSync()) {
        try {
          for (final url in _urls(chapter.url ?? '')) {
            (result[url] ??= []).add(chapter.id!);
          }
        } catch (_) {}
      }
      return result;
    }

    final index = cache == null ? load() : cache.putIfAbsent(work, load);
    for (final url in urls) {
      final ids = index[url];
      if (ids == null || ids.isEmpty) continue;
      var first = ids.first;
      for (final id in ids.skip(1)) {
        if (id < first) first = id;
      }
      return db.chapters.getSync(first);
    }
    return null;
  }

  void _indexChapter(Chapter? before, Chapter after) {
    final cache = _chapterURLs;
    if (cache == null) return;
    if (before != null) {
      try {
        for (final url in _urls(before.url ?? '')) {
          cache[before.mangaId]?[url]?.remove(before.id);
        }
      } catch (_) {}
    }
    final index = cache[after.mangaId];
    if (index == null) return;
    try {
      for (final url in _urls(after.url ?? '')) {
        (index[url] ??= []).add(after.id!);
      }
    } catch (_) {}
  }

  void batch(void Function() action) {
    assert(_readerIndexes == null);
    _readerIndexes = {};
    _chapterURLs = {};
    _unmappedWorks = {};
    _noPending =
        journal.records
            .where()
            .scopeKindEqualTo(journal.scope, 'outbox')
            .isEmptySync() &&
        journal.records
            .where()
            .scopeKindEqualTo(journal.scope, 'conflict')
            .isEmptySync();
    try {
      action();
      liveSyncReaderPageIndexesGlitch(db, _readerIndexes!);
    } finally {
      _readerIndexes = null;
      _chapterURLs = null;
      _unmappedWorks = null;
      _noPending = false;
    }
  }

  void _readerPageIndex(Chapter chapter) {
    if (chapter.isRead == true) return;
    final indexes = _readerIndexes;
    if (indexes == null) {
      liveSyncReaderPageIndexGlitch(db, chapter);
    } else {
      indexes[chapter.id!] =
          (int.tryParse(chapter.lastPageRead ?? '') ?? 1) - 1;
    }
  }

  String? mapped(Map<String, dynamic> entity) {
    final row = journal.getSync('mapping', liveSyncIdentityKeyGlitch(entity));
    if (row == null) return null;
    final key = jsonDecode(row.data) as String;
    final id = int.tryParse(key.split('/').last);
    if (id == null ||
        !key.startsWith('${entity['kind']}/') ||
        !['work', 'chapter'].contains(entity['kind'])) {
      return key;
    }
    final object = entity['kind'] == 'work'
        ? db.mangas.getSync(id)
        : db.chapters.getSync(id);
    if (object == null) return null;
    try {
      final current = LiveSyncCodecGlitch(journal)
          .identity(key, LiveSyncJournalGlitch.value(object));
      if (liveSyncIdentityKeyGlitch(current) ==
              liveSyncIdentityKeyGlitch(entity) ||
          liveSyncIdentityKeyGlitch({
                ...current,
                for (final field in ['url', 'work_url'])
                  if (current[field] case final String url)
                    field: serverLiveSyncURLGlitch(url) ?? url,
              }) ==
              liveSyncIdentityKeyGlitch(entity)) {
        return key;
      }
      final remote = journal.getSync('remote', key);
      final state = remote == null
          ? <String, dynamic>{}
          : liveSyncMapGlitch(jsonDecode(remote.data));
      if (liveSyncStateMatchesGlitch(state, entity) &&
          (liveSyncStateMatchesGlitch(state, current) || hasPending(key))) {
        return key;
      }
    } on LiveSyncErrorGlitch {
      return null;
    }
    return null;
  }

  bool _shadowed(Map<String, dynamic> state, String key) {
    final held = liveSyncHeldGlitch(journal, key);
    final entity = liveSyncMapGlitch(state['entity']);
    final tied = liveSyncMapGlitch(held['entity']);
    return liveSyncTwinsGlitch(tied, entity) &&
        held['deleted'] != true &&
        (state['deleted'] == true ||
            (tied['source_key'] as String).compareTo(
                  entity['source_key'] as String,
                ) <
                0);
  }

  String? _workKey(Map<String, dynamic> entity, [String? media]) {
    final key = mapped(entity);
    if (key != null && !_otherMedia(key, media)) return key;
    Object? source;
    try {
      source = jsonDecode(entity['source_key'] as String);
    } catch (_) {}
    final id = source is List && source.length == 4
        ? int.tryParse('${source[2]}')
        : null;
    if (id == null) return null;
    final index = _unmappedWorks;
    final work =
        (index == null
                ? _worksByURL(id)
                : index[id] ??= _worksByURL(id))[entity['url']]
            ?.where((work) => media == null || work.itemType.name == media)
            .firstOrNull;
    return work == null ? null : 'work/${work.id}';
  }

  bool _otherMedia(String key, String? media) {
    final work = key.startsWith('work/')
        ? db.mangas.getSync(int.tryParse(key.substring(5)) ?? -1)
        : null;
    return media != null && work != null && work.itemType.name != media;
  }

  void map(Map<String, dynamic> entity, String local) {
    journal.records.putSync(
      journal.row('mapping', liveSyncIdentityKeyGlitch(entity), local),
    );
  }

  void remember(Object object, {String? identity}) {
    final key = LiveSyncJournalGlitch.entity(object);
    if (key == null) return;
    final existing = journal.getSync('local', key);
    final before = existing == null
        ? <String, dynamic>{}
        : liveSyncMapGlitch(jsonDecode(existing.data));
    journal.records.putSync(
      journal.row('local', key, {
        ...before,
        'value': LiveSyncJournalGlitch.value(object),
        'deleted': false,
        'identity': identity ?? before['identity'] ?? liveSyncIDGlitch(),
      }),
    );
  }

  void stage(Map<String, dynamic> state) {
    final entity = liveSyncMapGlitch(state['entity']);
    if (state['id'] is! String ||
        state['revision'] is! String ||
        BigInt.tryParse(state['revision'] as String) == null ||
        state['generation'] is! String ||
        state['read_generation'] is! String ||
        state['deleted'] is! bool ||
        state['fields'] is! Map ||
        !['work', 'chapter', 'category', 'settings'].contains(entity['kind']) ||
        entity['url'] is! String) {
      throw const LiveSyncErrorGlitch('invalid_response');
    }
    final key = mapped(entity) ?? 'unmapped/${state['id']}';
    final previous = journal.getSync('server', key);
    if (previous != null &&
        BigInt.parse(
              liveSyncMapGlitch(jsonDecode(previous.data))['revision']
                  as String,
            ) >=
            BigInt.parse(state['revision'] as String)) {
      return;
    }
    journal.records.putSync(journal.row('server', key, state));
    journal.records.putSync(journal.row('apply', key, state));
  }

  bool apply(Map<String, dynamic> state, {required bool reading}) {
    deferredReason = null;
    bool defer(String reason) {
      deferredReason = reason;
      return false;
    }

    final entity = liveSyncMapGlitch(state['entity']);
    final kind = entity['kind'] as String;
    if (kind == 'settings' &&
        entity['url'] == 'reader' &&
        journal.groupedReaderSettings) {
      return true;
    }
    final deleted = state['deleted'] == true;
    var key = kind == 'work' && !deleted
        ? _workKey(entity, liveSyncMediaGlitch(state))
        : mapped(entity);
    if (key != null && _shadowed(state, key)) return true;
    if (reading &&
        (['chapter', 'settings'].contains(kind) ||
            (kind == 'work' && state['deleted'] == true))) {
      return defer('reading');
    }
    if (key != null && hasPending(key)) {
      if (kind == 'work' && liveSyncHeldGlitch(journal, key).isEmpty) {
        map(entity, key);
        journal.records.putSync(journal.row('server', key, state));
      }
      return defer('pending_local');
    }
    final fields = liveSyncMapGlitch(state['fields']);
    Object? field(String name) => liveSyncMapGlitch(fields[name])['value'];
    final meta = liveSyncMapGlitch(field('metadata'));
    final now = DateTime.now().millisecondsSinceEpoch;
    final localId = key == null ? null : int.tryParse(key.split('/').last);
    switch (kind) {
      case 'category':
        var category = localId == null ? null : db.categorys.getSync(localId);
        if (deleted) {
          if (category != null) {
            for (final work
                in db.mangas
                    .filter()
                    .categoriesElementEqualTo(category.id!)
                    .findAllSync()) {
              work.categories = [...?work.categories]..remove(category.id);
              _put(db.mangas, work);
              remember(work);
            }
            db.categorys.deleteSync(category.id!);
          }
        } else {
          category ??= _unmappedCategory(meta);
          category ??= Category(name: '', forItemType: ItemType.manga);
          if (meta.isNotEmpty) {
            category.name = meta['name'] as String? ?? '';
            category.forItemType = _itemType(meta['item_type']);
            category.pos = meta['position'] as int? ?? 0;
            category.hide = meta['hidden'] == true;
            category.shouldUpdate = meta['update'] != false;
          }
          category.updatedAt = now;
          _put(db.categorys, category);
          remember(category, identity: entity['url'] as String);
          key = 'category/${category.id}';
        }
      case 'work':
        var work = localId == null ? null : db.mangas.getSync(localId);
        if (deleted) {
          if (work != null) {
            final chapters = db.chapters
                .where()
                .mangaIdEqualToAnyIsRead(work.id)
                .findAllSync();
            final histories = db.historys
                .where()
                .mangaIdEqualTo(work.id)
                .findAllSync();
            if (chapters.any(
                  (chapter) => hasPending('chapter/${chapter.id}'),
                ) ||
                histories.any(
                  (history) => hasPending('history/${history.id}'),
                )) {
              return defer('pending_children');
            }
            work.favorite = false;
            final aliases = state['aliases'] as List? ?? [];
            if (aliases.isNotEmpty) {
              work.link =
                  liveSyncMapGlitch(aliases.last)['url'] as String? ??
                  work.link;
            }
            work.updatedAt = now;
            _put(db.mangas, work);
            for (final chapter in chapters) {
              chapter.isRead = false;
              chapter.isBookmarked = false;
              chapter.lastPageRead = '';
              _put(db.chapters, chapter);
              if (work.itemType == ItemType.manga) {
                _readerPageIndex(chapter);
              }
              remember(chapter);
            }
            db.historys.deleteAllSync(
              histories.map((h) => h.id).whereType<int>().toList(),
            );
            remember(work);
          }
        } else {
          final type = meta['item_type'] is String
              ? _itemType(meta['item_type'])
              : work?.itemType ?? ItemType.manga;
          final source = _source(entity, meta, type);
          work ??= Manga(
            source: meta['source_name'] as String? ?? '',
            author: '',
            artist: '',
            genre: [],
            imageUrl: '',
            lang: meta['source_lang'] as String? ?? '',
            link: entity['url'] as String,
            name: '',
            status: Status.unknown,
            description: '',
            sourceId: source,
          );
          if (meta.isNotEmpty) {
            work.sourceId = source ?? work.sourceId;
            work.source = meta['source_name'] as String? ?? work.source;
            work.lang = meta['source_lang'] as String? ?? work.lang;
            work.name = meta['name'] as String? ?? work.name;
            work.imageUrl = meta['image_url'] as String? ?? work.imageUrl;
            work.description =
                meta['description'] as String? ?? work.description;
            work.author = meta['author'] as String? ?? work.author;
            work.artist = meta['artist'] as String? ?? work.artist;
            final status = meta['status'] as int?;
            if (status != null &&
                status >= 0 &&
                status < Status.values.length) {
              work.status = Status.values[status];
            }
            work.itemType = type;
            work.genre =
                (meta['genres'] as List?)?.whereType<String>().toList() ??
                work.genre;
            work.dateAdded =
                int.tryParse('${meta['date_added'] ?? ''}') ?? work.dateAdded;
          }
          if (fields.containsKey('favorite')) {
            work.favorite = field('favorite') == true;
          }
          if (fields.containsKey('cover')) {
            work.customCoverImage = liveSyncCoverApplyGlitch(
              work.customCoverImage,
              field('cover'),
            );
          }
          if (fields.containsKey('categories')) {
            work.categories = [
              for (final id in field('categories') as List? ?? [])
                if (mapped({'kind': 'category', 'url': id})
                    case final String local)
                  if (int.tryParse(local.split('/').last) case final int id) id,
            ];
          }
          if (fields.containsKey('history')) {
            work.lastRead =
                int.tryParse('${liveSyncMapGlitch(field('history'))['at']}') ??
                work.lastRead;
          }
          final aliases = state['aliases'] as List? ?? [];
          if (aliases.isNotEmpty) {
            work.link =
                liveSyncMapGlitch(aliases.last)['url'] as String? ?? work.link;
          }
          work.updatedAt = now;
          _put(db.mangas, work);
          _unmappedWorks?[int.tryParse('${meta['source_id']}') ?? work.sourceId]
              ?.putIfAbsent(entity['url'] as String, () => [])
              .add(work);
          remember(work);
          key = 'work/${work.id}';
        }
      case 'chapter':
        final owner = {
          'kind': 'work',
          'source_key': entity['source_key'],
          'url': entity['work_url'],
        };
        final workKey = _workKey(owner);
        if (workKey == null) return defer('missing_work_mapping');
        if (workKey.startsWith('tombstone/') ||
            _shadowed({'entity': owner}, workKey)) {
          return true;
        }
        final work = db.mangas.getSync(int.parse(workKey.split('/').last));
        if (work == null) return defer('missing_work');
        final parent = journal.getSync('server', workKey);
        if (parent != null) {
          final stateParent = liveSyncMapGlitch(jsonDecode(parent.data));
          if (stateParent['deleted'] == true ||
              stateParent['generation'] != state['work_generation']) {
            return true;
          }
        }
        var chapter = localId == null ? null : db.chapters.getSync(localId);
        if (chapter != null) {
          String? current;
          try {
            current = normalizeLiveSyncURLGlitch(
              chapter.url ?? '',
              lenient: _lenient,
            );
          } catch (_) {}
          if (current != entity['url']) {
            final exact = _findChapter(work.id!, {entity['url'] as String});
            if (exact != null) {
              chapter = exact;
              map(entity, 'chapter/${exact.id}');
              key = 'chapter/${exact.id}';
            }
          }
        }
        if (chapter != null && chapter.mangaId != work.id) {
          final parent = db.mangas.getSync(chapter.mangaId ?? -1);
          if (parent != null &&
              (parent.sourceId != work.sourceId ||
                  parent.link != work.link ||
                  parent.itemType != work.itemType)) {
            chapter = null;
          }
        }
        final knownUrls = <String>{
          entity['url'] as String,
          for (final alias in state['aliases'] as List? ?? [])
            if (liveSyncMapGlitch(alias)['url'] case final String url) url,
        };
        chapter ??= _findChapter(work.id!, knownUrls);
        if (chapter != null && _shadowed(state, 'chapter/${chapter.id}')) {
          return true;
        }
        if (chapter != null && hasPending('chapter/${chapter.id}')) {
          return defer('pending_local');
        }
        final localParent = chapter?.mangaId == null
            ? null
            : db.mangas.getSync(chapter!.mangaId!);
        final chapterParent = localParent ?? work;
        if (deleted) {
          if (chapter != null) {
            if (chapter.mangaId != chapterParent.id) {
              chapter.mangaId = chapterParent.id;
              _put(db.chapters, chapter);
            }
            chapter.manga.value = chapterParent;
            chapter.manga.saveSync();
            key = 'chapter/${chapter.id}';
          }
        } else {
          if (chapter == null && meta.isEmpty) return true;
          chapter ??= Chapter(
            mangaId: work.id,
            name: '',
            url: entity['url'] as String,
          );
          chapter.mangaId = chapterParent.id;
          if (meta.isNotEmpty) {
            chapter.name = meta['name'] as String? ?? chapter.name;
            chapter.dateUpload =
                meta['date_upload'] as String? ?? chapter.dateUpload;
            chapter.scanlator =
                meta['scanlator'] as String? ?? chapter.scanlator;
            chapter.thumbnailUrl =
                (meta['thumbnail_url'] as String? ?? chapter.thumbnailUrl)
                    .trimmedOrDefault(null);
            chapter.description =
                (meta['description'] as String? ?? chapter.description)
                    .trimmedOrDefault(null);
          }
          if (fields.containsKey('bookmark')) {
            chapter.isBookmarked = field('bookmark') == true;
          }
          if (fields.containsKey('read_state')) {
            chapter.isRead =
                liveSyncMapGlitch(field('read_state'))['read'] == true;
          }
          if (fields.containsKey('progress')) {
            final progress = liveSyncMapGlitch(field('progress'));
            final position = progress['position'] as num? ?? 0;
            chapter.lastPageRead = progress['kind'] == 'text'
                ? (position / 1000000).toString()
                : position.toInt().toString();
            if (progress['kind'] == 'milliseconds') {
              chapter.duration = '${progress['total']}';
            }
          }
          final aliases = state['aliases'] as List? ?? [];
          if (aliases.isNotEmpty) {
            String? current;
            try {
              current = normalizeLiveSyncURLGlitch(
                chapter.url ?? '',
                lenient: _lenient,
              );
            } catch (_) {}
            if (current == null || !knownUrls.contains(current)) {
              chapter.url =
                  liveSyncMapGlitch(aliases.last)['url'] as String? ??
                  chapter.url;
            }
          }
          chapter.updatedAt = now;
          _put(db.chapters, chapter);
          if (work.itemType == ItemType.manga &&
              (fields.containsKey('progress') || chapter.isRead == true)) {
            _readerPageIndex(chapter);
          }
          chapter.manga.value = chapterParent;
          chapter.manga.saveSync();
          remember(chapter);
          key = 'chapter/${chapter.id}';
          if (fields.containsKey('history')) {
            final h = liveSyncMapGlitch(field('history'));
            var history = db.historys
                .where()
                .chapterIdEqualTo(chapter.id)
                .findFirstSync();
            if ((h['at'] as String? ?? '').isEmpty) {
              if (history != null) db.historys.deleteSync(history.id!);
            } else {
              history ??= History(
                itemType: chapterParent.itemType,
                chapterId: chapter.id,
                mangaId: chapterParent.id,
                date: h['at'] as String,
              );
              history.date = h['at'] as String;
              history.readingTimeSeconds =
                  (h['reading_seconds'] as num?)?.toInt() ?? 0;
              history.updatedAt = now;
              _put(db.historys, history);
              history.chapter.value = chapter;
              history.chapter.saveSync();
              remember(history);
              journal.records.putSync(
                journal.row('remote', 'history/${history.id}', state),
              );
            }
          }
        }
      case 'settings':
        if (entity['url'] == 'glitch') {
          key = 'settings/glitch';
          if (hasPending(key)) return defer('pending_local');
          if (!deleted) {
            journal.records.putSync(
              journal.row('control', 'glitch_settings', state),
            );
          }
          break;
        }
        if (entity['url'] != 'reader') return true;
        key = 'settings/reader';
        if (!deleted) {
          final settings = db.settings.getSync(227) ?? Settings();
          final reader = liveSyncMapGlitch(
            field('preference.reader_mode'),
          )['value'];
          final scale = liveSyncMapGlitch(
            field('preference.scale_type'),
          )['value'];
          if (reader is int &&
              reader >= 0 &&
              reader < ReaderMode.values.length) {
            settings.defaultReaderMode = ReaderMode.values[reader];
          }
          if (scale is int && scale >= 0 && scale < ScaleType.values.length) {
            settings.scaleType = ScaleType.values[scale];
          }
          if (fields.containsKey('preference.show_page_number')) {
            settings.showPagesNumber =
                liveSyncMapGlitch(
                  field('preference.show_page_number'),
                )['value'] ==
                true;
          }
          settings.updatedAt = now;
          _put(db.settings, settings);
          settingsRepository.invalidate();
          remember(settings);
        }
    }
    if (deleted && key == null) key = 'tombstone/${state['id']}';
    if (key != null) {
      map(entity, key);
      for (final alias in state['aliases'] as List? ?? []) {
        map(liveSyncMapGlitch(alias), key);
      }
      journal.records.putSync(journal.row('remote', key, state));
      journal.records.putSync(journal.row('server', key, state));
      journal.records.deleteByKeySync(
        journal.recordKey('server', 'unmapped/${state['id']}'),
      );
    }
    return true;
  }

  Map<String, List<Manga>> _worksByURL(int source) {
    final works = <String, List<Manga>>{};
    for (final candidate
        in db.mangas
            .filter()
            .anyOf(
              sharedSourceIdsGlitch(db.sources.getSync, source),
              (q, id) => q.sourceIdEqualTo(id),
            )
            .not()
            .isLocalArchiveEqualTo(true)
            .findAllSync()) {
      try {
        works
            .putIfAbsent(
              normalizeLiveSyncURLGlitch(
                candidate.link ?? '',
                lenient: _lenient,
              ),
              () => [],
            )
            .add(candidate);
      } catch (_) {}
    }
    for (final entry in works.entries.toList()) {
      for (final url in _urls(entry.key)) {
        works.putIfAbsent(url, () => entry.value);
      }
    }
    return works;
  }

  Category? _unmappedCategory(Map<String, dynamic> meta) {
    final name = meta['name'] as String? ?? '';
    if (name.isEmpty) return null;
    for (final category
        in db.categorys
            .filter()
            .nameEqualTo(name)
            .forItemTypeEqualTo(_itemType(meta['item_type']))
            .findAllSync()) {
      final mapped = journal.records
          .where()
          .scopeKindEqualTo(journal.scope, 'mapping')
          .filter()
          .dataEqualTo(jsonEncode('category/${category.id}'))
          .isEmptySync();
      if (mapped) return category;
    }
    return null;
  }

  void _put<T>(IsarCollection<T> collection, T object) {
    final old = collection.getSync(collection.schema.getId(object));
    stampChapterReadGlitch(object, old);
    if (old == null ||
        jsonEncode(LiveSyncJournalGlitch.value(old as Object)) !=
            jsonEncode(LiveSyncJournalGlitch.value(object as Object))) {
      collection.putSync(object);
      if (object is Chapter) _indexChapter(old is Chapter ? old : null, object);
    }
  }

  bool hasPending(String key) {
    if (_noPending) return false;
    if (key.startsWith('chapter/')) {
      final id = int.tryParse(key.split('/').last);
      for (final history
          in db.historys.where().chapterIdEqualTo(id).findAllSync()) {
        if (hasPending('history/${history.id}')) return true;
      }
    }
    if (journal.records
        .where()
        .entityEqualTo(key)
        .filter()
        .scopeEqualTo(journal.scope)
        .kindEqualTo('outbox')
        .isNotEmptySync()) {
      return true;
    }
    return journal.records
        .where()
        .entityEqualTo(key)
        .filter()
        .scopeEqualTo(journal.scope)
        .kindEqualTo('conflict')
        .findAllSync()
        .any(
          (row) =>
              jsonDecode(row.data)['reason'] == 'protocol_migration_review',
        );
  }

  ItemType _itemType(Object? name) => switch (name) {
    'anime' => ItemType.anime,
    'novel' => ItemType.novel,
    _ => ItemType.manga,
  };
  int? _source(
    Map<String, dynamic> entity,
    Map<String, dynamic> meta,
    ItemType type,
  ) {
    final catalog = int.tryParse('${meta['source_id'] ?? ''}');
    final id = catalog == null
        ? null
        : localSourceIdGlitch(db.sources.getSync, catalog, type);
    if (id != null && journal.getSync('local', 'source/$id') == null) {
      Object? source;
      try {
        source = jsonDecode(entity['source_key'] as String);
      } catch (_) {}
      if (source is List && source.length == 4) {
        journal.records.putSync(
          journal.row('local', 'source/$id', {
            'value': {
              'id': id,
              if (id != catalog) 'catalog': catalog,
              'name': meta['source_name'],
              'lang': source[3],
              'repo': source[1] == 'builtin' ? null : source[1],
              'language': source[0],
            },
          }),
        );
      }
    }
    return id;
  }
}
