import 'package:mangayomi/glitch/eval/mihon/source_glitch.dart';
import 'package:mangayomi/glitch/services/extension_repositories_glitch.dart';
import 'package:mangayomi/glitch/utils/live_sync_url_glitch.dart';
export 'package:mangayomi/glitch/utils/live_sync_url_glitch.dart';

import 'package:mangayomi/glitch/services/live_sync/local_settings_glitch.dart';

import 'dart:convert';
import 'dart:math';

import 'package:collection/collection.dart';
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/glitch/models/live_sync_record_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/account_glitch.dart';
import 'package:mangayomi/glitch/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/app_settings_glitch.dart';
import 'package:mangayomi/glitch/utils/custom_cover_glitch.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';

Map<String, dynamic> liveSyncMapGlitch(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : {};

String liveSyncIdentityKeyGlitch(Map<String, dynamic> entity) => jsonEncode({
  'kind': entity['kind'],
  if (entity.containsKey('source_key')) 'source_key': entity['source_key'],
  if (entity.containsKey('work_url')) 'work_url': entity['work_url'],
  'url': entity['url'],
});

bool liveSyncStateMatchesGlitch(
  Map<String, dynamic> state,
  Map<String, dynamic> entity,
) => [state['entity'], ...?state['aliases'] as List?].any(
  (candidate) =>
      liveSyncIdentityKeyGlitch(liveSyncMapGlitch(candidate)) ==
      liveSyncIdentityKeyGlitch(entity),
);

Map<String, dynamic> liveSyncHeldGlitch(
  LiveSyncJournalGlitch journal,
  String key,
) {
  final row = journal.getSync('server', key) ?? journal.getSync('remote', key);
  return row == null ? {} : liveSyncMapGlitch(jsonDecode(row.data));
}

String? liveSyncMediaGlitch(Map<String, dynamic> state) {
  final type = liveSyncMapGlitch(
    liveSyncMapGlitch(liveSyncMapGlitch(state['fields'])['metadata'])['value'],
  )['item_type'];
  return type is String ? type : null;
}

bool liveSyncTwinsGlitch(Map<String, dynamic> a, Map<String, dynamic> b) {
  List? source(Map<String, dynamic> entity) {
    try {
      final key = jsonDecode(entity['source_key'] as String);
      return key is List && key.length == 4 ? ([...key]..removeAt(1)) : null;
    } catch (_) {
      return null;
    }
  }

  final left = source(a), right = source(b);
  return left != null &&
      right != null &&
      a['kind'] == b['kind'] &&
      a['source_key'] != b['source_key'] &&
      jsonEncode(left) == jsonEncode(right);
}

String normalizeLiveSyncURLGlitch(String value, {bool lenient = false}) =>
    legacyLiveSyncURLGlitch(value) ??
    (lenient ? lenientLiveSyncURLGlitch(value) : null) ??
    (throw const LiveSyncErrorGlitch('invalid_identity'));

class LiveSyncCodecGlitch {
  LiveSyncCodecGlitch(this.journal);
  final LiveSyncJournalGlitch journal;
  Map<String, dynamic> local(String key) {
    final record = journal.getSync('local', key);
    if (record == null) {
      throw LiveSyncErrorGlitch('missing_local_identity', missingLocalKey: key);
    }
    return liveSyncMapGlitch(jsonDecode(record.data));
  }

  Map<String, dynamic> value(String key) =>
      liveSyncMapGlitch(local(key)['value']);

  bool unanswered(String work) {
    if (liveSyncMediaGlitch(liveSyncHeldGlitch(journal, work)) != null) {
      return false;
    }
    try {
      return value('source/${value(work)['sourceId']}')['language'] == 'mihon';
    } on LiveSyncErrorGlitch {
      return false;
    }
  }

  bool mediaUnknown(String work) {
    final held = liveSyncHeldGlitch(journal, work);
    if (held.isEmpty ||
        held['deleted'] == true ||
        liveSyncMediaGlitch(held) != null) {
      return false;
    }
    try {
      final own = value('source/${value(work)['sourceId']}');
      return sharedSourceIdsGlitch(
        journal.db.sources.getSync,
        (own['catalog'] ?? own['id']) as int,
      ).any((id) {
        final row = id == own['id']
            ? null
            : journal.getSync('local', 'source/$id');
        final other = row == null
            ? null
            : liveSyncMapGlitch(jsonDecode(row.data))['value'];
        return other is Map &&
            other['repo'] == own['repo'] &&
            other['lang'] == own['lang'];
      });
    } on LiveSyncErrorGlitch {
      return false;
    }
  }

  bool mediaTaken(
    String key,
    Object? type, [
    Map<String, dynamic> Function()? entity,
  ]) {
    if (type is! int) return false;
    final held = liveSyncMediaGlitch(liveSyncHeldGlitch(journal, key));
    if (held != null) return held != ItemType.values[type].name;
    final row = entity == null
        ? null
        : journal.getSync('mapping', liveSyncIdentityKeyGlitch(entity()));
    final other = row == null ? key : jsonDecode(row.data);
    final work = other == key || other is! String || !other.startsWith('work/')
        ? null
        : journal.db.mangas.getSync(int.tryParse(other.substring(5)) ?? -1);
    return work != null && work.itemType.index != type;
  }

  String sourceKey(String key, Map<String, dynamic> raw) {
    final source = value('source/${raw['sourceId']}');
    final own = {
      'kind': 'work',
      'source_key': jsonEncode([
        source['language'],
        repoIdentityGlitch(source['repo'] as String?) ?? 'builtin',
        '${source['catalog'] ?? source['id']}',
        source['lang'] ?? raw['lang'] ?? '',
      ]),
    };
    final tied = liveSyncMapGlitch(liveSyncHeldGlitch(journal, key)['entity']);
    return (liveSyncTwinsGlitch(tied, own) ? tied : own)['source_key']
        as String;
  }

  Map<String, dynamic> identity(String key, [Map<String, dynamic>? raw]) {
    raw ??= value(key);
    final lenient = journal.lenientIdentities;
    switch (key.split('/').first) {
      case 'work':
        return {
          'kind': 'work',
          'source_key': sourceKey(key, raw),
          'url': normalizeLiveSyncURLGlitch(
            raw['link'] as String? ?? '',
            lenient: lenient,
          ),
        };
      case 'chapter':
        var work = identity('work/${raw['mangaId']}');
        final savedWork = journal.getSync('remote', 'work/${raw['mangaId']}');
        final workState = savedWork == null
            ? <String, dynamic>{}
            : liveSyncMapGlitch(jsonDecode(savedWork.data));
        final canonical = liveSyncMapGlitch(workState['entity']);
        if (canonical['source_key'] == work['source_key']) work = canonical;
        return {
          'kind': 'chapter',
          'source_key': work['source_key'],
          'work_url': work['url'],
          'url': normalizeLiveSyncURLGlitch(
            raw['url'] as String? ?? '',
            lenient: lenient,
          ),
        };
      case 'history':
        return identity('chapter/${raw['chapterId']}');
      case 'category':
        return {'kind': 'category', 'url': local(key)['identity']};
      case 'settings':
        return {'kind': 'settings', 'url': key.split('/').last};
      default:
        throw const LiveSyncErrorGlitch('invalid_identity');
    }
  }

  Map<String, dynamic> fields(
    String key,
    Map<String, dynamic> raw,
    Map<String, dynamic> basis,
  ) {
    String text(String name) => '${raw[name] ?? ''}';
    switch (key.split('/').first) {
      case 'work':
        final source = value('source/${raw['sourceId']}');
        return {
          'metadata': {
            'name': text('name'),
            'image_url': text('imageUrl'),
            'description': text('description'),
            'author': text('author'),
            'artist': text('artist'),
            'status': raw['status'] ?? 5,
            'item_type': [
              'manga',
              'anime',
              'novel',
            ][raw['itemType'] as int? ?? 0],
            'genres': raw['genre'] ?? [],
            'source_id': '${source['catalog'] ?? raw['sourceId'] ?? ''}',
            'source_name': text('source'),
            'source_lang': text('lang'),
            'source_repo': (jsonDecode(sourceKey(key, raw)) as List)[1],
            'date_added': text('dateAdded'),
          },
          'favorite': raw['favorite'] == true,
          if ((raw['cover'] ?? '') != '' ||
              (liveSyncMapGlitch(
                        liveSyncMapGlitch(basis['fields'])['cover'],
                      )['value'] ??
                      '') !=
                  '')
            'cover': raw['cover'] ?? '',
          'categories': [
            for (final id in raw['categories'] as List? ?? [])
              if (journal.getSync('local', 'category/$id') != null ||
                  journal.db.categorys.getSync(id as int) != null)
                local('category/$id')['identity'],
          ],
          if ((raw['lastRead'] as int? ?? 0) > 0)
            'history': {'at': text('lastRead'), 'chapter_url': ''},
        };
      case 'chapter':
        final work = value('work/${raw['mangaId']}');
        final type = work['itemType'] as int? ?? 0;
        final rawPosition = double.tryParse(text('lastPageRead')) ?? 0;
        if (!rawPosition.isFinite) {
          throw const LiveSyncErrorGlitch('invalid_progress');
        }
        final position = max(
          0,
          type == 2 ? (rawPosition * 1000000).round() : rawPosition.round(),
        );
        final total = type == 2
            ? 1000000
            : type == 1
            ? max(position, int.tryParse(text('duration')) ?? 0)
            : 0;
        return {
          'metadata': {
            'name': text('name'),
            'date_upload': text('dateUpload'),
            'scanlator': text('scanlator'),
            'thumbnail_url': text('thumbnailUrl'),
            'description': text('description'),
          },
          'bookmark': raw['isBookmarked'] == true,
          'read_state': {
            'read': raw['isRead'] == true,
            'generation': basis['read_generation'] ?? '1',
          },
          if (text('lastPageRead').isNotEmpty)
            'progress': {
              'kind': ['page', 'milliseconds', 'text'][type],
              'position': type == 2 ? min(position, total) : position,
              'total': total,
            },
        };
      case 'history':
        return {
          'history': {
            'at': text('date'),
            'reading_seconds': raw['readingTimeSeconds'] ?? 0,
          },
        };
      case 'category':
        return {
          'metadata': {
            'name': text('name'),
            'position': max(0, raw['pos'] as int? ?? 0),
            'hidden': raw['hide'] == true,
            'update': raw['shouldUpdate'] != false,
            'item_type': [
              'manga',
              'anime',
              'novel',
            ][raw['forItemType'] as int? ?? 0],
          },
        };
      case 'settings':
        if (key == 'settings/glitch') {
          return {
            if (journal.clientSettings &&
                !raw.containsKey('client.video_enhance') &&
                raw['video_enhance'] is Map &&
                raw['video_enhance']['overlay'] is bool)
              'preference.client.video_enhance': {
                'value': {'overlay': raw['video_enhance']['overlay']},
              },
            for (final entry in raw.entries)
              if (!liveSyncLocalSettingGlitch(entry.key) &&
                  entry.key != 'video_enhance' &&
                  validLiveSyncSettingGlitch(entry.key, entry.value))
                'preference.${entry.key}': {'value': entry.value},
          };
        }
        if (journal.groupedReaderSettings) return {};
        return {
          'preference.reader_mode': {'value': raw['defaultReaderMode'] ?? 0},
          'preference.scale_type': {'value': raw['scaleType'] ?? 0},
          'preference.show_page_number': {
            'value': raw['showPagesNumber'] != false,
          },
        };
      default:
        throw const LiveSyncErrorGlitch('invalid_identity');
    }
  }

  Map<String, dynamic> prepare(LiveSyncRecordGlitch record) {
    final event = liveSyncMapGlitch(jsonDecode(record.data));
    final raw = liveSyncMapGlitch(event['after']);
    final owner = record.entity.startsWith('work/')
        ? record.entity
        : raw['mangaId'] == null
        ? null
        : 'work/${raw['mangaId']}';
    final saved = owner == null ? null : journal.getSync('local', owner);
    final type = owner == record.entity
        ? raw['itemType']
        : saved == null
        ? null
        : liveSyncMapGlitch(
            liveSyncMapGlitch(jsonDecode(saved.data))['value'],
          )['itemType'];
    if (owner != null && mediaTaken(owner, type)) {
      throw const LiveSyncErrorGlitch('identity_conflict');
    }
    if (owner != null && owner != record.entity && mediaUnknown(owner)) {
      throw const LiveSyncErrorGlitch('media_unknown');
    }
    if (record.sealed) {
      final mutations = event['mutations'] as List;
      final acknowledged = (event['acks'] as List? ?? const []).length;
      final hasOverlay = mutations
          .skip(acknowledged)
          .any((m) => m['field'] == 'preference.client.video_enhance');
      event['mutations'] = [
        ...mutations.take(acknowledged),
        for (final mutation in mutations.skip(acknowledged))
          if (!liveSyncLocalMutationGlitch(
            mutation as Map,
            mutation['entity'] as Map,
          ))
            mutation
          else if (!hasOverlay &&
              journal.clientSettings &&
              mutation['field'] == 'preference.video_enhance' &&
              mutation['operation'] == 'set' &&
              mutation['value'] is Map &&
              mutation['value']['value'] is Map &&
              mutation['value']['value']['overlay'] is bool)
            {
              ...liveSyncMapGlitch(mutation),
              'id': '${mutation['id']}-overlay',
              'field': 'preference.client.video_enhance',
              'base_revision':
                  liveSyncMapGlitch(
                    liveSyncMapGlitch(
                      liveSyncMapGlitch(event['basis'])['fields'],
                    )['preference.client.video_enhance'],
                  )['revision'] ??
                  '0',
              'value': {
                'value': {'overlay': mutation['value']['value']['overlay']},
              },
            },
      ];
      return event;
    }
    var entity = identity(record.entity, raw);
    if (owner != null &&
        mediaTaken(
          owner,
          type,
          () => owner == record.entity ? entity : identity(owner),
        )) {
      throw const LiveSyncErrorGlitch('identity_conflict');
    }
    var before = liveSyncMapGlitch(event['before']);
    var basis = liveSyncMapGlitch(event['basis']);
    if (record.entity.startsWith('history/')) {
      final chapter = journal.getSync('remote', 'chapter/${raw['chapterId']}');
      basis = chapter == null
          ? {}
          : liveSyncMapGlitch(jsonDecode(chapter.data));
      if (!liveSyncStateMatchesGlitch(basis, entity)) {
        basis = {};
      }
      if (before['chapterId'] != raw['chapterId']) before = {};
    }
    final original = liveSyncMapGlitch(basis['entity']);
    if (original.isNotEmpty &&
        (event['reset_identity'] == true ||
            entity['kind'] != original['kind'] ||
            entity['source_key'] != original['source_key'] ||
            entity['work_url'] != original['work_url']) &&
        !liveSyncStateMatchesGlitch(basis, entity)) {
      basis = {};
      before = {};
      event['predecessor'] = null;
    }
    final workGeneration =
        event['work_generation'] ?? basis['work_generation'] ?? '1';
    final newParent =
        basis['work_generation'] != null &&
        basis['work_generation'] != workGeneration;
    if (newParent) basis = {};
    event['basis'] = basis;
    final readd = event['readd'] == true && basis['deleted'] == true;
    final generation = readd
        ? '${BigInt.parse(basis['generation'] as String) + BigInt.one}'
        : basis['generation'] ?? '1';
    Map<String, dynamic>? alias;
    final existing = liveSyncMapGlitch(basis['entity']);
    if (existing.isNotEmpty &&
        liveSyncIdentityKeyGlitch(existing) !=
            liveSyncIdentityKeyGlitch(entity)) {
      if (entity['kind'] != existing['kind'] ||
          entity['source_key'] != existing['source_key'] ||
          entity['work_url'] != existing['work_url']) {
        throw const LiveSyncErrorGlitch('identity_changed');
      }
      final aliases = basis['aliases'] as List? ?? [];
      if (!aliases.any(
        (a) =>
            liveSyncIdentityKeyGlitch(liveSyncMapGlitch(a)) ==
            liveSyncIdentityKeyGlitch(entity),
      )) {
        alias = entity;
      }
      entity = existing;
    }
    final current = fields(record.entity, raw, {
      ...basis,
      if (readd)
        'read_generation':
            '${BigInt.parse(basis['read_generation'] as String) + BigInt.one}',
    });
    final prior =
        (readd ||
            before.isEmpty ||
            newParent ||
            (basis.isEmpty && event['predecessor'] == null))
        ? <String, dynamic>{}
        : fields(record.entity, before, basis);
    final versions = liveSyncMapGlitch(basis['fields']);
    final mutations = <Map<String, dynamic>>[];
    void add(String field, String operation, Object? value) {
      mutations.add({
        'id': '${event['id']}-${mutations.length}',
        'device_seq': '${record.id * 1024 + mutations.length + 1}',
        'entity': entity,
        'generation': operation == 'readd' ? basis['generation'] : generation,
        if (entity['kind'] == 'chapter') 'work_generation': workGeneration,
        'field': field,
        'base_revision': field == 'lifecycle'
            ? basis['lifecycle_revision'] ?? '0'
            : readd
            ? '0'
            : liveSyncMapGlitch(versions[field])['revision'] ?? '0',
        'operation': operation,
        if (operation == 'set' || operation == 'alias')
          'value': field == 'cover'
              ? liveSyncCoverEncodeGlitch(
                  journal.db.mangas.getSync(raw['id'] as int)?.customCoverImage,
                )
              : value,
      });
    }

    if (alias != null && event['deleted'] != true && basis['deleted'] != true) {
      add('lifecycle', 'alias', alias);
    }
    if (event['deleted'] == true) {
      if (record.entity.startsWith('history/')) {
        add('history', 'set', {'at': '', 'reading_seconds': 0});
      } else if (basis.isNotEmpty) {
        add('lifecycle', 'delete', null);
      }
    } else if (basis['deleted'] == true && !readd) {
      throw const LiveSyncErrorGlitch('stale_deleted');
    } else {
      if (readd) add('lifecycle', 'readd', null);
      for (final entry in current.entries) {
        if (record.entity == 'settings/glitch' &&
            const DeepCollectionEquality().equals(
              entry.value,
              liveSyncMapGlitch(versions[entry.key])['value'],
            )) {
          continue;
        }
        if (basis.isEmpty &&
            before['isRead'] != true &&
            raw['isRead'] != true &&
            entry.key == 'read_state') {
          continue;
        }
        if (jsonEncode(entry.value) != jsonEncode(prior[entry.key])) {
          add(entry.key, 'set', entry.value);
        }
      }
    }
    final target = record.entity.startsWith('history/')
        ? 'chapter/${raw['chapterId']}'
        : record.entity;
    journal.records.putSync(
      journal.row('mapping', liveSyncIdentityKeyGlitch(entity), target),
    );
    event['mutations'] = mutations;
    return event;
  }
}
