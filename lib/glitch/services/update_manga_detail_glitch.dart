import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:mangayomi/glitch/services/atomic_json_glitch.dart';
import 'package:mangayomi/glitch/services/isolate_service_glitch.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/services/isolate_service.dart';
import 'package:mangayomi/utils/extensions/string_extensions.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:mangayomi/eval/model/m_chapter.dart';
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/glitch/services/library_update_concurrency_glitch.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';

final chapterAccessGlitch = StateProvider.autoDispose.family<int?, int>(
  (ref, id) => null,
);

bool glitchHasChapterCatalog(Manga manga) =>
    manga.chapters.isNotEmpty && (manga.lastUpdate ?? 0) > 0;

class MangaUpdateSnapshot {
  final bool _hadFetchedDetails;
  final int? _lastUpdate;
  final String? imageUrl;
  final String? name;
  final List<String>? genre;
  final String? author;
  final String? artist;
  final Status? status;
  final String? description;
  final String? link;
  final String? source;
  final String? lang;
  final ItemType? itemType;
  final int? smartUpdateDays;

  MangaUpdateSnapshot.of(Manga m)
    : _hadFetchedDetails = (m.lastUpdate ?? 0) > 0,
      _lastUpdate = m.lastUpdate,
      imageUrl = m.imageUrl,
      name = m.name,
      genre = m.genre == null ? null : List.unmodifiable(m.genre!),
      author = m.author,
      artist = m.artist,
      status = m.status,
      description = m.description,
      link = m.link,
      source = m.source,
      lang = m.lang,
      itemType = m.itemType,
      smartUpdateDays = m.smartUpdateDays;

  bool differsFrom(Manga m) {
    return (!_hadFetchedDetails && (m.lastUpdate ?? 0) > 0) ||
        imageUrl != m.imageUrl ||
        name != m.name ||
        !listEquals(genre, m.genre) ||
        author != m.author ||
        artist != m.artist ||
        status != m.status ||
        description != m.description ||
        link != m.link ||
        source != m.source ||
        lang != m.lang ||
        itemType != m.itemType ||
        smartUpdateDays != m.smartUpdateDays;
  }

  bool shouldWriteAfterChapters(
    Manga m, {
    required List<Chapter> newChapters,
    required List<Chapter> chaptersToUpdate,
    required Set<int> duplicateIds,
  }) {
    return _lastUpdate != m.lastUpdate ||
        newChapters.isNotEmpty ||
        chaptersToUpdate.isNotEmpty ||
        duplicateIds.isNotEmpty ||
        differsFrom(m);
  }
}

bool glitchChapterUnchanged(Chapter existing, MChapter chap, String url) {
  return existing.name == chap.name &&
      existing.url == url &&
      existing.scanlator == chap.scanlator &&
      existing.isFiller == chap.isFiller &&
      existing.thumbnailUrl == chap.thumbnailUrl &&
      existing.description == chap.description &&
      existing.downloadSize == chap.downloadSize &&
      existing.duration == chap.duration;
}

Set<String> claimedUrlKeysGlitch(
  Iterable<MChapter> chaps, [
  Iterable<Chapter> stored = const [],
]) => {
  for (final url in [...chaps.map((c) => c.url), ...stored.map((c) => c.url)])
    if (url?.trim() case final String url when url.isNotEmpty)
      url.getUrlWithoutDomain,
};

final _detailRequestsGlitch = <(int?, String), Future<MManga>>{};

bool refreshOnOpenGlitch(Ref ref) =>
    ref.read(libraryUpdateConfigGlitchProvider).refreshOnOpen;

Future<MManga> sharedDetailGlitch(
  Ref ref,
  int? sourceId,
  String url,
  Future<MManga> Function() fetch,
) => refreshOnOpenGlitch(ref)
    ? _detailRequestsGlitch[(sourceId, url)] ??= fetch().whenComplete(() {
        _detailRequestsGlitch.remove((sourceId, url));
      })
    : fetch();

const chapterHintSourceIdsGlitch = {1731026402, 12569124};
const chapterHintFullEveryGlitch = Duration(days: 7);
const chapterHintLimitGlitch = 20;
const chapterHintMinimumGlitch = 3;

@visibleForTesting
Future<MManga> Function(Ref ref, Source source, String url, List<String> known)
hintedDetailGlitch = (ref, source, url, known) => getIsolateService.get<MManga>(
  url: url,
  source: source,
  serviceType: 'getDetail',
  knownGlitch: known,
);

class ChapterHintGlitch {
  const ChapterHintGlitch([
    this._file,
    this._mangaId,
    this._detail,
    this._known,
    this._full = 0,
  ]);

  final File? _file;
  final int? _mangaId;
  final MManga? _detail;
  final List<String>? _known;
  final int _full;

  Iterable<Chapter> stored(Iterable<Chapter> chapters) =>
      _known == null ? const [] : chapters;

  Future<void> commit() async {
    final file = _file;
    if (file == null) return;
    try {
      final stored = {
        for (final c in await chapterRepository.getAllByMangaIds([_mangaId]))
          c.url?.trim(),
      };
      await writeJsonFileGlitch(file, {
        'full': _known == null ? DateTime.now().millisecondsSinceEpoch : _full,
        'known': <String>{
          for (final c in _detail?.chapters ?? const <MChapter>[])
            if (c.url case final String url when stored.contains(url.trim()))
              url,
          ...?_known,
        }.take(chapterHintLimitGlitch).toList(),
      });
    } catch (_) {}
  }
}

(int, List<String>)? _chapterHintGlitch(File file, Manga manga) {
  try {
    if (!glitchHasChapterCatalog(manga)) return null;
    final json = jsonDecode(file.readAsStringSync()) as Map;
    final full = json['full'] as int;
    final known = (json['known'] as List).cast<String>();
    final age = DateTime.now().millisecondsSinceEpoch - full;
    final stored = {for (final c in manga.chapters) c.url?.trim()};
    if (age < 0 ||
        age >= chapterHintFullEveryGlitch.inMilliseconds ||
        known.length < chapterHintMinimumGlitch ||
        known.length > chapterHintLimitGlitch ||
        known.toSet().length != known.length ||
        known.any((url) => !stored.contains(url.trim()))) {
      return null;
    }
    return (full, known);
  } catch (_) {
    return null;
  }
}

Future<(MManga, ChapterHintGlitch)> detailGlitch(
  Ref ref,
  Source source,
  Manga manga,
  Future<MManga> Function() fetch,
) {
  final url = manga.link!;
  final file =
      chapterHintSourceIdsGlitch.contains(source.id) &&
          source.sourceCodeLanguage == SourceCodeLanguage.javascript
      ? File(
          '${isar.directory}/glitch_chapter_hint/${source.id}_${manga.id}.json',
        )
      : null;
  final hint = file != null && Zone.current[glitchBackgroundZoneKey] == true
      ? _chapterHintGlitch(file, manga)
      : null;
  final detail = hint == null
      ? sharedDetailGlitch(ref, source.id, url, fetch)
      : hintedDetailGlitch(ref, source, url, hint.$2).onError((
          Object error,
          stack,
        ) {
          try {
            file?.deleteSync();
          } catch (_) {}
          Error.throwWithStackTrace(error, stack);
        });
  return detail.then(
    (detail) => (
      detail,
      ChapterHintGlitch(file, manga.id, detail, hint?.$2, hint?.$1 ?? 0),
    ),
  );
}
