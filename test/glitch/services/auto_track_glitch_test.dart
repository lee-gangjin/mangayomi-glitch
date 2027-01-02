import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/auto_track_glitch.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/models/track_search.dart';
import 'package:mangayomi/services/trackers/base_tracker.dart';

class _FakeTracker implements BaseTracker {
  _FakeTracker(this.results);
  final List<TrackSearch> results;

  @override
  Future<bool> checkRefresh() async => true;

  @override
  String displayScore(int score) => '$score';

  @override
  Future<List<TrackSearch>> fetchGeneralData({
    bool isManga = true,
    String rankingType = '',
  }) async => const [];

  @override
  Future<List<TrackSearch>> fetchUserData({bool isManga = true}) async =>
      const [];

  @override
  Future<Track?> findLibItem(Track track, bool isManga) async => null;

  @override
  (int, int) getScoreValue() => (100, 1);

  @override
  Future<List<TrackSearch>> search(String query, bool isManga) async => results;

  @override
  List<TrackStatus> statusList(bool isManga) => const [];

  @override
  Future<Track> update(Track track, bool isManga) async => track;
}

void main() {
  group('autoTrackCandidatesForGlitch', () {
    test('excludes anime-only trackers for manga and MangaBaka for anime', () {
      final mangaIds = autoTrackCandidatesForGlitch(isAnime: false)
          .map((e) => e.syncId)
          .toSet();
      final animeIds = autoTrackCandidatesForGlitch(isAnime: true)
          .map((e) => e.syncId)
          .toSet();

      expect(mangaIds.contains(TrackerProviders.local.syncId), isFalse);
      expect(mangaIds.contains(TrackerProviders.simkl.syncId), isFalse);
      expect(mangaIds.contains(TrackerProviders.trakt.syncId), isFalse);
      expect(mangaIds.contains(TrackerProviders.mangaBaka.syncId), isTrue);
      expect(mangaIds.contains(TrackerProviders.anilist.syncId), isTrue);

      expect(animeIds.contains(TrackerProviders.local.syncId), isFalse);
      expect(animeIds.contains(TrackerProviders.mangaBaka.syncId), isFalse);
      expect(animeIds.contains(TrackerProviders.trakt.syncId), isTrue);
      expect(animeIds.contains(TrackerProviders.simkl.syncId), isTrue);
    });
  });

  group('mergeRemoteTrackGlitch', () {
    test('requests remote update when remote is null', () {
      final candidate = Track(status: TrackStatus.planToRead);
      expect(
        mergeRemoteTrackGlitch(candidate: candidate, remote: null),
        isTrue,
      );
    });

    test('preserves remote completed status locally without pushing', () {
      final candidate = Track(
        status: TrackStatus.planToRead,
        lastChapterRead: 0,
        score: 0,
      );
      final remote = Track(
        libraryId: 99,
        status: TrackStatus.completed,
        lastChapterRead: 25,
        score: 90,
        startedReadingDate: 1000,
        finishedReadingDate: 2000,
      );

      final push = mergeRemoteTrackGlitch(candidate: candidate, remote: remote);
      expect(push, isFalse);
      expect(candidate.libraryId, 99);
      expect(candidate.status, TrackStatus.completed);
      expect(candidate.lastChapterRead, 25);
      expect(candidate.score, 90);
      expect(candidate.startedReadingDate, 1000);
      expect(candidate.finishedReadingDate, 2000);
    });

    test('adopts remote reading status instead of downgrading to planToRead',
        () {
      final candidate = Track(
        status: TrackStatus.planToRead,
        lastChapterRead: 0,
        score: 0,
      );
      final remote = Track(
        libraryId: 42,
        status: TrackStatus.reading,
        lastChapterRead: 12,
        score: 0,
      );

      final push = mergeRemoteTrackGlitch(candidate: candidate, remote: remote);
      expect(push, isFalse);
      expect(candidate.status, TrackStatus.reading);
      expect(candidate.lastChapterRead, 12);
    });

    test('pushes when local progress is ahead of remote', () {
      final candidate = Track(
        status: TrackStatus.reading,
        lastChapterRead: 10,
        score: 80,
      );
      final remote = Track(
        libraryId: 7,
        status: TrackStatus.reading,
        lastChapterRead: 4,
        score: 0,
      );

      final push = mergeRemoteTrackGlitch(candidate: candidate, remote: remote);
      expect(push, isTrue);
      expect(candidate.lastChapterRead, 10);
      expect(candidate.score, 80);
    });
  });

  group('resolveTrackerMatchGlitch', () {
    test('uses AniList id hint directly without calling search', () async {
      final tracker = _FakeTracker(const []);
      final res = await resolveTrackerMatchGlitch(
        tracker: tracker,
        targetSyncId: TrackerProviders.anilist.syncId,
        title: '전지적 독자 시점',
        itemType: ItemType.manga,
        isManga: true,
        appRef: null,
        aniListIdHint: 119257,
        altTitleHint: 'Omniscient Reader',
      );

      expect(res.matched, isNotNull);
      expect(res.matched!.mediaId, 119257);
      expect(res.matched!.title, 'Omniscient Reader');
      expect(res.matched!.trackingUrl, 'https://anilist.co/manga/119257');
    });

    test('falls back to exact title search for other trackers', () async {
      final tracker = _FakeTracker([
        TrackSearch(mediaId: 1, title: 'Other Title'),
        TrackSearch(mediaId: 2, title: 'Target Work'),
      ]);
      final res = await resolveTrackerMatchGlitch(
        tracker: tracker,
        targetSyncId: TrackerProviders.kitsu.syncId,
        title: 'target work',
        itemType: ItemType.manga,
        isManga: true,
        appRef: null,
      );

      expect(res.matched?.mediaId, 2);
    });
  });

  group('selectUntrackedMangasGlitch', () {
    Manga makeManga(int? id, String? name, ItemType itemType) => Manga(
      id: id,
      name: name,
      itemType: itemType,
      source: 'test',
      author: '',
      artist: '',
      genre: const [],
      imageUrl: '',
      lang: 'ko',
      link: '/work/${id ?? 0}',
      status: Status.ongoing,
      description: '',
      sourceId: 1,
    );

    test('returns only works with no external tracker by default', () {
      final localId = TrackerProviders.local.syncId;
      final mbId = TrackerProviders.mangaBaka.syncId;
      final alId = TrackerProviders.anilist.syncId;
      final traktId = TrackerProviders.trakt.syncId;
      final simklId = TrackerProviders.simkl.syncId;

      final favorites = [
        makeManga(1, 'Untracked Manga', ItemType.manga),
        makeManga(2, 'Local Only Manga', ItemType.manga),
        makeManga(3, 'Partially Linked Manga', ItemType.manga),
        makeManga(4, 'Untracked Anime', ItemType.anime),
        makeManga(5, 'Linked Anime', ItemType.anime),
        makeManga(6, '   ', ItemType.manga),
        makeManga(null, 'No Id', ItemType.manga),
      ];
      final existing = {
        trackKeyGlitch(ItemType.manga, 2): {localId},
        trackKeyGlitch(ItemType.manga, 3): {alId},
        trackKeyGlitch(ItemType.anime, 5): {traktId},
      };

      final selected = selectUntrackedMangasGlitch(
        favorites: favorites,
        existingSyncIdsByKey: existing,
        mangaSyncIds: {mbId, alId},
        animeSyncIds: {traktId, simklId},
        includePartiallyLinked: false,
      );

      expect(selected.map((m) => m.id).toList(), [1, 2, 4]);
    });

    test('includes partially linked works missing a selected tracker', () {
      final mbId = TrackerProviders.mangaBaka.syncId;
      final alId = TrackerProviders.anilist.syncId;
      final traktId = TrackerProviders.trakt.syncId;
      final simklId = TrackerProviders.simkl.syncId;

      final favorites = [
        makeManga(1, 'Fully Linked Manga', ItemType.manga),
        makeManga(2, 'Missing MangaBaka', ItemType.manga),
        makeManga(3, 'Untracked Anime', ItemType.anime),
        makeManga(4, 'Missing Simkl', ItemType.anime),
      ];
      final existing = {
        trackKeyGlitch(ItemType.manga, 1): {mbId, alId},
        trackKeyGlitch(ItemType.manga, 2): {alId},
        trackKeyGlitch(ItemType.anime, 4): {traktId},
      };

      final selected = selectUntrackedMangasGlitch(
        favorites: favorites,
        existingSyncIdsByKey: existing,
        mangaSyncIds: {mbId, alId},
        animeSyncIds: {traktId, simklId},
        includePartiallyLinked: true,
      );

      expect(selected.map((m) => m.id).toList(), [2, 3, 4]);
    });

    test('keeps same id separated by itemType and skips unselected types', () {
      final mbId = TrackerProviders.mangaBaka.syncId;
      final favorites = [
        makeManga(10, 'Manga Ten', ItemType.manga),
        makeManga(10, 'Anime Ten', ItemType.anime),
      ];
      final existing = {
        trackKeyGlitch(ItemType.manga, 10): {mbId},
      };

      final withAnime = selectUntrackedMangasGlitch(
        favorites: favorites,
        existingSyncIdsByKey: existing,
        mangaSyncIds: {mbId},
        animeSyncIds: {TrackerProviders.trakt.syncId},
        includePartiallyLinked: false,
      );
      expect(
        withAnime.map((m) => '${m.itemType.name}:${m.id}').toList(),
        ['anime:10'],
      );

      final withoutAnime = selectUntrackedMangasGlitch(
        favorites: favorites,
        existingSyncIdsByKey: const {},
        mangaSyncIds: {mbId},
        animeSyncIds: const {},
        includePartiallyLinked: false,
      );
      expect(
        withoutAnime.map((m) => '${m.itemType.name}:${m.id}').toList(),
        ['manga:10'],
      );
    });
  });
}
