import 'package:mangayomi/repositories/manga_repository.dart'; // GLITCH
import 'package:flutter_riverpod/flutter_riverpod.dart'; // GLITCH
import 'package:flutter/foundation.dart'; // GLITCH

import 'dart:convert'; // GLITCH
import 'dart:async'; // GLITCH

import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
part 'isar_providers.g.dart';

@riverpod
Stream<List<Manga>> getAllMangaStream(
  Ref ref, {
  required int? categoryId,
  required ItemType itemType,
}) {
  return libraryFavoritesGlitch(
    itemType,
    ref: ref,
    categoryId: categoryId,
  ); // GLITCH
}

@riverpod
Stream<List<Manga>> getAllMangaWithoutCategoriesStream(
  Ref ref, {
  required ItemType itemType,
}) {
  return libraryFavoritesGlitch(
    itemType,
    ref: ref,
    uncategorized: true,
  ); // GLITCH
}

@riverpod
Stream<Settings> getSettingsStream(Ref ref) {
  return settingsRepository.watch();
}

// GLITCH
Stream<List<Manga>> libraryFavoritesGlitch(
  ItemType type, {
  Ref? ref,
  int? categoryId,
  bool uncategorized = false,
}) {
  final query = favoriteQueryGlitch(
    type,
    categoryId: categoryId,
    uncategorized: uncategorized,
  );
  return stabilizeLibraryStreamGlitch(
    query.watchLazy(fireImmediately: true),
    query.findAll,
    ref: ref,
  );
}

Stream<List<Manga>> stabilizeLibraryStreamGlitch(
  Stream<void> changes,
  Future<List<Manga>> Function() read, {
  Ref? ref,
  Duration debounce = const Duration(milliseconds: 80),
}) {
  late StreamController<List<Manga>> controller;
  late StreamSubscription<void> subscription;
  Timer? timer;
  var previous = <int, Manga>{};
  List<Manga>? emitted;
  var reading = false, dirty = false, done = false, cancelled = false;
  var generation = 0;
  var active = ref?.read(libraryActivityGlitchProvider) ?? true;

  void merge(List<Manga> incoming) {
    final last = emitted;
    var changed = last == null || last.length != incoming.length;
    final merged = <Manga>[];
    final next = <int, Manga>{};
    for (final manga in incoming) {
      final id = manga.id;
      final old = id == null ? null : previous[id];
      final kept = old != null && sameMangaGlitch(old, manga) ? old : manga;
      if (!changed && !identical(last![merged.length], kept)) changed = true;
      merged.add(kept);
      if (id != null) next[id] = kept;
    }
    previous = next;
    if (changed) {
      emitted = merged;
      controller.add(merged);
    }
  }

  Future<void> refresh() async {
    if (!active || cancelled || controller.isPaused || reading) return;
    if (!dirty) {
      if (done) await controller.close();
      return;
    }
    dirty = false;
    reading = true;
    final start = generation;
    try {
      final rows = await read();
      if (!cancelled && generation == start) merge(rows);
    } catch (error, stack) {
      if (!cancelled && generation == start) {
        emitted = null;
        controller.addError(error, stack);
      }
    } finally {
      reading = false;
      if (done || (dirty && timer?.isActive != true)) unawaited(refresh());
    }
  }

  void pause() {
    generation++;
    timer?.cancel();
  }

  void resume() {
    dirty = true;
    unawaited(refresh());
  }

  ref?.listen(libraryActivityGlitchProvider, (_, next) {
    if (active == next) return;
    active = next;
    if (active) {
      resume();
    } else {
      pause();
    }
  });

  controller = StreamController<List<Manga>>(
    sync: true,
    onListen: () {
      subscription = changes.listen(
        (_) {
          if (!active || controller.isPaused) return;
          dirty = true;
          if (emitted == null && !reading) {
            unawaited(refresh());
          } else if (timer?.isActive != true) {
            timer = Timer(debounce, refresh);
          }
        },
        onError: controller.addError,
        onDone: () {
          done = true;
          timer?.cancel();
          unawaited(refresh());
        },
      );
    },
    onPause: pause,
    onResume: resume,
    onCancel: () {
      cancelled = true;
      timer?.cancel();
      return subscription.cancel();
    },
  );
  return controller.stream;
}

bool sameMangaGlitch(Manga a, Manga b) {
  return a.id == b.id &&
      a.clientId == b.clientId &&
      a.name == b.name &&
      a.link == b.link &&
      a.imageUrl == b.imageUrl &&
      a.description == b.description &&
      a.author == b.author &&
      a.artist == b.artist &&
      a.status == b.status &&
      a.isManga == b.isManga &&
      a.itemType == b.itemType &&
      listEquals(a.genre, b.genre) &&
      a.favorite == b.favorite &&
      a.source == b.source &&
      a.lang == b.lang &&
      a.dateAdded == b.dateAdded &&
      a.lastUpdate == b.lastUpdate &&
      a.lastRead == b.lastRead &&
      listEquals(a.categories, b.categories) &&
      a.isLocalArchive == b.isLocalArchive &&
      a.customCoverFromTracker == b.customCoverFromTracker &&
      a.smartUpdateDays == b.smartUpdateDays &&
      a.updatedAt == b.updatedAt &&
      a.sourceId == b.sourceId &&
      a.customCoverImage?.length == b.customCoverImage?.length;
}

const librarySettingsChurnKeysGlitch = <String>{
  'updatedAt',
  'chapterPageIndexList',
  'cookiesList',
  'userAgent',
  'updateErrorsList',
  'lastAutoLibraryUpdate',
  'downloadQueueOrder',
  'libraryLastCategoryIdMangas',
  'libraryLastCategoryIdAnime',
  'libraryLastCategoryIdNovel',
};

const librarySettingsPerMangaKeysGlitch = <String>{
  'chapterFilterBookmarkedList',
  'chapterFilterDownloadedList',
  'chapterFilterUnreadList',
  'chapterPageIndexList',
  'sortChapterList',
};

String librarySettingsSignatureGlitch(Settings settings) {
  final json = settings.toJson(includePerMangaListsGlitch: false);
  for (final key in librarySettingsChurnKeysGlitch) {
    json.remove(key);
  }
  return jsonEncode(json);
}

Stream<Settings> stabilizeSettingsStreamGlitch(Stream<Settings> source) {
  String? last;
  return source.where((settings) {
    final signature = librarySettingsSignatureGlitch(settings);
    if (signature == last) return false;
    last = signature;
    return true;
  });
}

final librarySettingsStreamGlitchProvider =
    StreamProvider.autoDispose<Settings>(
      (ref) => stabilizeSettingsStreamGlitch(settingsRepository.watch()),
    );

// GLITCH
class LibraryActivityGlitch extends Notifier<bool> {
  @override
  bool build() => true;

  void setLocation(String location) {
    state = const {
      '/MangaLibrary',
      '/AnimeLibrary',
      '/NovelLibrary',
    }.contains(Uri.parse(location).path);
  }
}

final libraryActivityGlitchProvider =
    NotifierProvider<LibraryActivityGlitch, bool>(LibraryActivityGlitch.new);
