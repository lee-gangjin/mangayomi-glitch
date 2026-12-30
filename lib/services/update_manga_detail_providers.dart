import 'package:mangayomi/glitch/providers/chapter_access_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/services/library_update_concurrency_glitch.dart'; // GLITCH
import 'package:mangayomi/eval/model/m_manga.dart'; // GLITCH
import 'package:mangayomi/eval/model/m_chapter.dart'; // GLITCH
import 'package:flutter/foundation.dart'; // GLITCH
import 'package:mangayomi/models/source.dart'; // GLITCH
import 'package:mangayomi/glitch/services/atomic_json_glitch.dart'; // GLITCH
import 'dart:io'; // GLITCH
import 'dart:convert'; // GLITCH
import 'dart:async'; // GLITCH
import 'package:mangayomi/services/isolate_service.dart'; // GLITCH
import 'package:mangayomi/glitch/models/source_read_progress_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/services/source_read_context_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/eval/mihon/detail_glitch.dart'; // GLITCH
import 'package:mangayomi/utils/chapter_recognition.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/update.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/update_repository.dart';
import 'package:mangayomi/services/chapter_cache.dart';
import 'package:mangayomi/services/downloaded_chapter.dart';
import 'package:mangayomi/services/get_detail.dart';
import 'package:mangayomi/utils/extensions/string_extensions.dart';
import 'package:mangayomi/utils/fetch_interval.dart';
import 'package:mangayomi/utils/utils.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:mangayomi/services/download_manager/download_gate.dart';
part 'update_manga_detail_providers.g.dart';

@riverpod
Future<dynamic> updateMangaDetail(
  Ref ref, {
  required int? mangaId,
  required bool isInit,
  bool showToast = true,
}) async {
  final containerGlitch = ref.container; // GLITCH
  var cachedOpenGlitch = false; // GLITCH
  try {
    final initialManga = mangaRepository.findById(mangaId!);
    if (initialManga == null) return;
    var manga = initialManga;

    manga.chapters.loadSync();

    cachedOpenGlitch = isInit && glitchHasChapterCatalog(manga); // GLITCH
    if (manga.isLocalArchive ?? false) return;
    final cachedOnlyGlitch = cachedOpenGlitch && !refreshOnOpenGlitch(ref); // GLITCH
    if (cachedOnlyGlitch &&
        (manga.itemType != ItemType.anime ||
            manga.lang == null ||
            manga.source == null)) {
      return;
    }
    final source = getSource(
      manga.lang!,
      manga.source!,
      manga.sourceId,
      installedOnly: true,
    );
    if (source == null) return;
    if (cachedOnlyGlitch) { // GLITCH
      unawaited(getIsolateService.prepareRuntimeGlitch(source));
      return;
    }
    final readContextGlitch = sourceReadContextGlitch(source); // GLITCH
    final allowReadGlitch = sourceReadAllowedGlitch(); // GLITCH
    final requestedLink = manga.link;
    final requestedSourceId = manga.sourceId;
    final requestedSource = manga.source;
    final requestedLang = manga.lang;
    final requestedItemType = manga.itemType;

    final (getManga, hintGlitch) = await detailGlitch(ref, source, manga, () => ref.read( // GLITCH
      getDetailProvider(url: manga.link!, source: source).future,
    ));

    final genre =
        getManga.genre
            ?.map((e) => e.toString().trim())
            .toList()
            .toSet()
            .toList() ??
        [];

    final imgUrl = getManga.imageUrl.trimmedOrDefault(manga.imageUrl);
    final now = DateTime.now().millisecondsSinceEpoch;

    manga
      ..imageUrl = imgUrl == null
          ? null
          : imgUrl.startsWith('http')
          ? imgUrl
          : '${source.baseUrl ?? ''}/${imgUrl.getUrlWithoutDomain}'
      ..name = getManga.name.trimmedOrDefault(manga.name)
      ..genre = (genre.isEmpty ? null : genre) ?? manga.genre ?? []
      ..author = getManga.author.trimmedOrDefault(manga.author) ?? ""
      ..artist = getManga.artist.trimmedOrDefault(manga.artist) ?? ""
      ..status = getManga.status == Status.unknown
          ? manga.status
          : getManga.status ?? Status.unknown
      ..description =
          getManga.description.trimmedOrDefault(manga.description) ?? ""
      ..link = getManga.link.trimmedOrDefault(manga.link)
      ..source = manga.source
      ..lang = manga.lang
      ..itemType = source.itemType
      ..lastUpdate = now
      ..updatedAt = now;

    final chaps = getManga.chapters;

    final metadata = manga;
    final aliases = <int, Chapter>{};
    var matchedGlitch = false; // GLITCH
    await mangaRepository.writeTransactionAsync(() async {
      // Reading, another refresh, or source migration may have changed the
      // stored objects while the network request was in flight.
      final current = await mangaRepository.findByIdAsync(mangaId);
      if (current == null ||
          current.link != requestedLink ||
          current.sourceId != requestedSourceId ||
          current.source != requestedSource ||
          current.lang != requestedLang ||
          current.itemType != requestedItemType) {
        return;
      }
      final receiveReadGlitch = allowReadGlitch && await sourceReadContextCurrentGlitch(source.id!, readContextGlitch); // GLITCH
      matchedGlitch = true; // GLITCH
      if (getManga is MihonDetailGlitch && getManga.chapterFailure != null) { // GLITCH
        getManga.mergePublicDetails(current);
        await mangaRepository.putAsync(current);
        return;
      }
      final originalChapters = await chapterRepository.getAllByMangaIds([
        mangaId,
      ]);
      final claimedGlitch = claimedUrlKeysGlitch(chaps ?? const [], hintGlitch.stored(originalChapters)); // GLITCH
      final consolidated = await chapterRepository.consolidateDuplicatesAsync(
        originalChapters,
        mangaName: current.name ?? '',
        now: now,
        isScheduled: isDownloadScheduled,
        liveUrlsGlitch: claimedGlitch, // GLITCH
        resolveDirectories: downloadedMangaDirectories,
      );
      aliases.addAll(consolidated.canonicalById);
      final glitchBefore = MangaUpdateSnapshot.of(current); // GLITCH
      current
        ..imageUrl = metadata.imageUrl
        // Storage paths include the work/chapter labels. Metadata changes must
        // not strand completed archives or partial download folders.
        ..name = consolidated.storageIds.isNotEmpty
            ? current.name
            : metadata.name
        ..genre = metadata.genre
        ..author = metadata.author
        ..artist = metadata.artist
        ..status = metadata.status
        ..description = metadata.description
        ..link = metadata.link
        ..itemType = metadata.itemType
        ..lastUpdate = now
        ..updatedAt = now;
      manga = current;
      final savedMangaId = manga.id!; // GLITCH

      if (chaps == null || chaps.isEmpty) {
        await mangaRepository.putAsync(manga); // GLITCH
        return;
      }

      final existingChapters = consolidated.chapters;
      final recognition = ChapterRecognition();

      // Season and episode together, never the episode alone. The episode
      // alone makes season 2 episode 1 the same chapter as season 1 episode 1,
      // so whichever arrives second is dropped before it reaches the library
      // and a two season show displays one season.
      //
      // Not parseChapterNumber either: that truncates, so 12, 12.1 and 12.5
      // all answer 12 and two of the three are dropped the same way.
      String? identityOf(Chapter c, {bool withScanlator = true}) {
        if (c.name == null) return null;
        return recognition.chapterIdentityKey(
          manga.name ?? '',
          c.name!,
          withScanlator ? (c.scanlator ?? '') : null,
        );
      }

      final existingByUrl = <String, Chapter>{};
      final existingByComposite = <String, Chapter>{};
      for (final c in originalChapters) {
        final candidate = consolidated.canonicalById[c.id] ?? c;
        final u = c.url?.trim();
        final urlKey = (u == null || u.isEmpty) ? null : u.getUrlWithoutDomain;
        final compositeKey = urlKey != null && claimedGlitch.contains(urlKey) ? null : identityOf(c); // GLITCH

        final prior =
            (urlKey != null ? existingByUrl[urlKey] : null) ??
            (compositeKey != null ? existingByComposite[compositeKey] : null);
        if (prior == null) {
          if (urlKey != null) existingByUrl[urlKey] = candidate;
          if (compositeKey != null) {
            existingByComposite[compositeKey] = candidate;
          }
        } else {
          final priorHasState =
              (prior.isRead ?? false) || (prior.lastPageRead ?? '').isNotEmpty;
          final keep = priorHasState ? prior : candidate;
          if (urlKey != null) existingByUrl[urlKey] = keep;
          if (compositeKey != null) existingByComposite[compositeKey] = keep;
        }
      }

      // Keyed without the scanlator: the same episode from a different group
      // is still that episode, so read state carries. Keyed with the season
      // for the same reason as above.
      final readByEpisode = <String, bool>{};
      for (final c in existingChapters) {
        if (claimedGlitch.contains(c.url?.trim().getUrlWithoutDomain)) continue; // GLITCH
        final key = identityOf(c, withScanlator: false);
        if (key != null) {
          readByEpisode[key] =
              (readByEpisode[key] ?? false) || (c.isRead ?? false);
        }
      }

      final newChapters = <Chapter>[];
      final seenKeys = <String>{};
      final chaptersToUpdate = <Chapter>[];

      for (final chap in chaps) {
        final url = chap.url?.trim();
        if (url == null || url.isEmpty) continue;
        final key = url.getUrlWithoutDomain;

        final compositeKey = chap.name == null
            ? null
            : recognition.chapterIdentityKey(
                manga.name!,
                chap.name!,
                chap.scanlator ?? '',
              );
        final episodeKey = chap.name == null
            ? null
            : recognition.chapterIdentityKey(manga.name!, chap.name!);

        if (!seenKeys.add(key)) continue;
        if (compositeKey != null && !seenKeys.add('c:$compositeKey')) {
          continue;
        }

        final existing =
            existingByUrl[key] ??
            (compositeKey != null ? existingByComposite[compositeKey] : null);

        if (existing == null) {
          final alreadyRead =
              episodeKey != null && (readByEpisode[episodeKey] ?? false);

          final newChapter = Chapter(
            name: chap.name!,
            url: url,
            dateUpload: chap.dateUpload == null
                ? now.toString()
                : chap.dateUpload.toString(),
            scanlator: chap.scanlator ?? '',
            mangaId: savedMangaId,
            updatedAt: now,
            isFiller: chap.isFiller,
            thumbnailUrl: chap.thumbnailUrl,
            description: chap.description,
            downloadSize: chap.downloadSize,
            duration: chap.duration,
          )..manga.value = manga;

          if (alreadyRead) {
            newChapter.isRead = alreadyRead;
            newChapter.lastPageRead = "1";
          }

          if (receiveReadGlitch && manga.itemType == ItemType.manga) applySourceReadProgressGlitch(newChapter, chap, isNew: true); // GLITCH
          existingByUrl[key] = newChapter;
          if (compositeKey != null) {
            existingByComposite[compositeKey] = newChapter;
          }

          newChapters.add(newChapter);
        } else {
          final active =
              consolidated.activeIds.contains(existing.id) ||
              isDownloadScheduled(existing.id);
          final stored =
              consolidated.storageIds.contains(existing.id) || active;
          if (!active && existing.url != url) {
            ChapterCache().remove(existing);
          }
          final readChangedGlitch = receiveReadGlitch && manga.itemType == ItemType.manga && applySourceReadProgressGlitch(existing, chap); // GLITCH
          if (glitchChapterUnchanged(existing, chap, url) && !readChangedGlitch) continue; // GLITCH
          existing
            ..name = stored ? existing.name : chap.name
            ..url = active ? existing.url : url
            ..scanlator = stored ? existing.scanlator : chap.scanlator
            ..updatedAt = now
            ..isFiller = chap.isFiller
            ..thumbnailUrl = chap.thumbnailUrl
            ..description = chap.description
            ..downloadSize = chap.downloadSize
            ..duration = chap.duration;
          chaptersToUpdate.add(existing);
        }
      }

      if (chaptersToUpdate.isNotEmpty) {
        await chapterRepository.putAllAsync(chaptersToUpdate);
      }
      if (consolidated.updates.isNotEmpty) {
        for (final update in consolidated.updates) {
          update.chapterName = update.chapter.value?.name;
        }
        await updateRepository.putAllAsync(consolidated.updates);
      }

      if (newChapters.isNotEmpty) {
        final hasExisting = existingChapters.isNotEmpty;

        final orderedNew = newChapters.reversed.toList();

        for (final chap in orderedNew) {
          chap.manga.value = manga;
        }

        await chapterRepository.putAllAsync(orderedNew);
        await chapterRepository.linkAllToManga(orderedNew, savedMangaId);

        final updatesToInsert = <Update>[];
        for (final chap in orderedNew) {
          if (hasExisting && !(chap.isRead ?? false)) {
            updatesToInsert.add(
              Update(
                mangaId: savedMangaId,
                chapterName: chap.name,
                date: now.toString(),
                updatedAt: now,
              )..chapter.value = chap,
            );
          }
        }

        if (updatesToInsert.isNotEmpty) {
          await updateRepository.putAllAsync(updatesToInsert);
          for (final upd in updatesToInsert) {
            await upd.chapter.save();
          }
        }
      }

      final allChapters = newChapters.isEmpty
          ? existingChapters
          : [...existingChapters, ...newChapters];
      if (allChapters.isNotEmpty) {
        final interval = FetchInterval.calculateInterval(allChapters);
        manga
          ..id = savedMangaId
          ..smartUpdateDays = interval;
      }
      if (allChapters.isEmpty || glitchBefore.shouldWriteAfterChapters(manga, newChapters: newChapters, chaptersToUpdate: chaptersToUpdate, duplicateIds: {for (final entry in aliases.entries) if (entry.key != entry.value.id) entry.key})) await mangaRepository.putAsync(manga); // GLITCH
    }, afterCommit: () => chapterRepository.publishAliases(aliases));
    if (matchedGlitch && getManga is MihonDetailGlitch && containerGlitch.exists(chapterAccessGlitch(mangaId))) { // GLITCH
      containerGlitch.read(chapterAccessGlitch(mangaId).notifier).state = getManga.chapterAccessStatus;
    }
    if (getManga is MihonDetailGlitch && getManga.chapterFailure != null) { // GLITCH
      throw getManga.chapterAccessError; // GLITCH
    }
    if (matchedGlitch) await hintGlitch.commit(); // GLITCH
  } catch (e, s) {
    if (cachedOpenGlitch && showToast) { // GLITCH
      recordError(e, stack: s, source: 'updateMangaDetail');
    } else if (showToast) {
      toastError(e, stack: s, source: 'updateMangaDetail');
    } else {
      rethrow;
    }
  }
}

// GLITCH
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
  for (final url in chaps.map((c) => c.url).followedBy(stored.map((c) => c.url)))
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

Future<(int, List<String>)?> _chapterHintGlitch(File file, Manga manga) async {
  try {
    if (!glitchHasChapterCatalog(manga)) return null;
    final json = jsonDecode(await file.readAsString()) as Map;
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
) async {
  final url = manga.link!;
  final directory = chapterHintSourceIdsGlitch.contains(source.id) ? chapterRepository.directory : null;
  final file =
      directory != null &&
          source.sourceCodeLanguage == SourceCodeLanguage.javascript
      ? File(
          '$directory/glitch_chapter_hint/${source.id}_${manga.id}.json',
        )
      : null;
  final useHint = file != null && Zone.current[glitchBackgroundZoneKey] == true;
  final lease = useHint ? ref.keepAlive() : null;
  final (int, List<String>)? hint;
  final Future<MManga> request;
  try {
    hint = useHint ? await _chapterHintGlitch(file, manga) : null;
    request = hint == null
        ? sharedDetailGlitch(ref, source.id, url, fetch)
        : hintedDetailGlitch(ref, source, url, hint.$2).onError((
            Object error,
            stack,
          ) async {
            try {
              await file?.delete();
            } catch (_) {}
            Error.throwWithStackTrace(error, stack);
          });
  } finally {
    lease?.close();
  }
  final detail = await request;
  return (
    detail,
    ChapterHintGlitch(file, manga.id, detail, hint?.$2, hint?.$1 ?? 0),
  );
}
