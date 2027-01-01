import 'package:flutter/painting.dart' show BoxFit;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderOrFamily;
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/anime/providers/auto_play_next_provider.dart';
import 'package:mangayomi/modules/anime/providers/state_provider.dart';
import 'package:mangayomi/modules/anime/utils/video_filters.dart';
import 'package:mangayomi/modules/library/providers/library_source_badge_provider.dart';
import 'package:mangayomi/modules/library/providers/library_state_provider.dart';
import 'package:mangayomi/modules/library/widgets/continue_shelf.dart';
import 'package:mangayomi/modules/main_view/nav_groups.dart';
import 'package:mangayomi/modules/main_view/providers/tv_mode_provider.dart';
import 'package:mangayomi/modules/manga/reader/providers/color_filter_provider.dart';
import 'package:mangayomi/modules/more/about/providers/check_for_update.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/storage_usage.dart';
import 'package:mangayomi/modules/more/settings/downloads/providers/downloads_state_provider.dart';
import 'package:mangayomi/modules/more/settings/player/providers/player_audio_state_provider.dart';
import 'package:mangayomi/modules/more/settings/player/providers/player_state_provider.dart';
import 'package:mangayomi/providers/general_state_provider.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/providers/security_state_provider.dart';
import 'package:mangayomi/providers/show_updates_badge_state_provider.dart';
import 'package:mangayomi/providers/tint_surfaces_state_provider.dart';
import 'package:mangayomi/providers/track_providers.dart';

class _FieldGlitch {
  const _FieldGlitch(this.key, this.read, this.valid, this.write, this.refresh);
  final String key;
  final dynamic Function(Settings s) read;
  final bool Function(dynamic v) valid;
  final void Function(Settings s, dynamic v) write;
  final ProviderOrFamily refresh;
}

_FieldGlitch _bool(
  String key,
  bool? Function(Settings s) read,
  bool fallback,
  void Function(Settings s, bool v) write,
  ProviderOrFamily refresh,
) => _FieldGlitch(
  key,
  (s) => read(s) ?? fallback,
  (v) => v is bool,
  (s, v) => write(s, v as bool),
  refresh,
);

_FieldGlitch _int(
  String key,
  int min,
  int max,
  int? Function(Settings s) read,
  int fallback,
  void Function(Settings s, int v) write,
  ProviderOrFamily refresh,
) => _FieldGlitch(
  key,
  (s) => read(s) ?? fallback,
  (v) => v is int && v >= min && v <= max,
  (s, v) => write(s, v as int),
  refresh,
);

Map<String, dynamic> _sort(SortLibraryManga? sort) => {
  'index': sort?.index ?? 0,
  'reverse': sort?.reverse ?? false,
};

bool _validSort(dynamic v) =>
    v is Map &&
    v.length == 2 &&
    v['index'] is int &&
    v['index'] >= 0 &&
    v['index'] <= 6 &&
    v['reverse'] is bool;

SortLibraryManga _toSort(dynamic v) =>
    SortLibraryManga(index: v['index'] as int, reverse: v['reverse'] as bool);

final _fields = <_FieldGlitch>[
  _int(
    'library.displayType',
    0,
    DisplayType.values.length - 1,
    (s) => s.displayType.index,
    0,
    (s, v) => s.displayType = DisplayType.values[v],
    libraryDisplayTypeStateProvider,
  ),
  _int(
    'library.animeDisplayType',
    0,
    DisplayType.values.length - 1,
    (s) => s.animeDisplayType.index,
    0,
    (s, v) => s.animeDisplayType = DisplayType.values[v],
    libraryDisplayTypeStateProvider,
  ),
  _int(
    'library.novelDisplayType',
    0,
    DisplayType.values.length - 1,
    (s) => s.novelDisplayType.index,
    0,
    (s, v) => s.novelDisplayType = DisplayType.values[v],
    libraryDisplayTypeStateProvider,
  ),
  _bool(
    'library.libraryShowCategoryTabs',
    (s) => s.libraryShowCategoryTabs,
    false,
    (s, v) => s.libraryShowCategoryTabs = v,
    libraryShowCategoryTabsStateProvider,
  ),
  _bool(
    'library.libraryDownloadedChapters',
    (s) => s.libraryDownloadedChapters,
    false,
    (s, v) => s.libraryDownloadedChapters = v,
    libraryDownloadedChaptersStateProvider,
  ),
  _bool(
    'library.libraryShowLanguage',
    (s) => s.libraryShowLanguage,
    false,
    (s, v) => s.libraryShowLanguage = v,
    libraryLanguageStateProvider,
  ),
  _bool(
    'library.libraryShowNumbersOfItems',
    (s) => s.libraryShowNumbersOfItems,
    false,
    (s, v) => s.libraryShowNumbersOfItems = v,
    libraryShowNumbersOfItemsStateProvider,
  ),
  _bool(
    'library.libraryShowContinueReadingButton',
    (s) => s.libraryShowContinueReadingButton,
    false,
    (s, v) => s.libraryShowContinueReadingButton = v,
    libraryShowContinueReadingButtonStateProvider,
  ),
  _bool(
    'library.libraryLocalSource',
    (s) => s.libraryLocalSource,
    false,
    (s, v) => s.libraryLocalSource = v,
    libraryLocalSourceStateProvider,
  ),
  _bool(
    'library.animeLibraryShowCategoryTabs',
    (s) => s.animeLibraryShowCategoryTabs,
    false,
    (s, v) => s.animeLibraryShowCategoryTabs = v,
    libraryShowCategoryTabsStateProvider,
  ),
  _bool(
    'library.animeLibraryDownloadedChapters',
    (s) => s.animeLibraryDownloadedChapters,
    false,
    (s, v) => s.animeLibraryDownloadedChapters = v,
    libraryDownloadedChaptersStateProvider,
  ),
  _bool(
    'library.animeLibraryShowLanguage',
    (s) => s.animeLibraryShowLanguage,
    false,
    (s, v) => s.animeLibraryShowLanguage = v,
    libraryLanguageStateProvider,
  ),
  _bool(
    'library.animeLibraryShowNumbersOfItems',
    (s) => s.animeLibraryShowNumbersOfItems,
    false,
    (s, v) => s.animeLibraryShowNumbersOfItems = v,
    libraryShowNumbersOfItemsStateProvider,
  ),
  _bool(
    'library.animeLibraryShowContinueReadingButton',
    (s) => s.animeLibraryShowContinueReadingButton,
    false,
    (s, v) => s.animeLibraryShowContinueReadingButton = v,
    libraryShowContinueReadingButtonStateProvider,
  ),
  _bool(
    'library.animeLibraryLocalSource',
    (s) => s.animeLibraryLocalSource,
    false,
    (s, v) => s.animeLibraryLocalSource = v,
    libraryLocalSourceStateProvider,
  ),
  _bool(
    'library.novelLibraryShowCategoryTabs',
    (s) => s.novelLibraryShowCategoryTabs,
    false,
    (s, v) => s.novelLibraryShowCategoryTabs = v,
    libraryShowCategoryTabsStateProvider,
  ),
  _bool(
    'library.novelLibraryDownloadedChapters',
    (s) => s.novelLibraryDownloadedChapters,
    false,
    (s, v) => s.novelLibraryDownloadedChapters = v,
    libraryDownloadedChaptersStateProvider,
  ),
  _bool(
    'library.novelLibraryShowLanguage',
    (s) => s.novelLibraryShowLanguage,
    false,
    (s, v) => s.novelLibraryShowLanguage = v,
    libraryLanguageStateProvider,
  ),
  _bool(
    'library.novelLibraryShowNumbersOfItems',
    (s) => s.novelLibraryShowNumbersOfItems,
    false,
    (s, v) => s.novelLibraryShowNumbersOfItems = v,
    libraryShowNumbersOfItemsStateProvider,
  ),
  _bool(
    'library.novelLibraryShowContinueReadingButton',
    (s) => s.novelLibraryShowContinueReadingButton,
    false,
    (s, v) => s.novelLibraryShowContinueReadingButton = v,
    libraryShowContinueReadingButtonStateProvider,
  ),
  _bool(
    'library.novelLibraryLocalSource',
    (s) => s.novelLibraryLocalSource,
    false,
    (s, v) => s.novelLibraryLocalSource = v,
    libraryLocalSourceStateProvider,
  ),
  _FieldGlitch(
    'library.sortLibraryManga',
    (s) => _sort(s.sortLibraryManga),
    _validSort,
    (s, v) => s.sortLibraryManga = _toSort(v),
    sortLibraryMangaStateProvider,
  ),
  _FieldGlitch(
    'library.sortLibraryAnime',
    (s) => _sort(s.sortLibraryAnime),
    _validSort,
    (s, v) => s.sortLibraryAnime = _toSort(v),
    sortLibraryMangaStateProvider,
  ),
  _FieldGlitch(
    'library.sortLibraryNovel',
    (s) => _sort(s.sortLibraryNovel),
    _validSort,
    (s, v) => s.sortLibraryNovel = _toSort(v),
    sortLibraryMangaStateProvider,
  ),
  _int(
    'library.libraryFilterMangasDownloadType',
    0,
    2,
    (s) => s.libraryFilterMangasDownloadType,
    0,
    (s, v) => s.libraryFilterMangasDownloadType = v,
    mangaFilterDownloadedStateProvider,
  ),
  _int(
    'library.libraryFilterMangasUnreadType',
    0,
    2,
    (s) => s.libraryFilterMangasUnreadType,
    0,
    (s, v) => s.libraryFilterMangasUnreadType = v,
    mangaFilterUnreadStateProvider,
  ),
  _int(
    'library.libraryFilterMangasStartedType',
    0,
    2,
    (s) => s.libraryFilterMangasStartedType,
    0,
    (s, v) => s.libraryFilterMangasStartedType = v,
    mangaFilterStartedStateProvider,
  ),
  _int(
    'library.libraryFilterMangasBookMarkedType',
    0,
    2,
    (s) => s.libraryFilterMangasBookMarkedType,
    0,
    (s, v) => s.libraryFilterMangasBookMarkedType = v,
    mangaFilterBookmarkedStateProvider,
  ),
  _int(
    'library.libraryFilterMangasCompletedType',
    0,
    2,
    (s) => s.libraryFilterMangasCompletedType,
    0,
    (s, v) => s.libraryFilterMangasCompletedType = v,
    mangaFilterCompletedStateProvider,
  ),
  _int(
    'library.libraryFilterMangasTrackingType',
    0,
    2,
    (s) => s.libraryFilterMangasTrackingType,
    0,
    (s, v) => s.libraryFilterMangasTrackingType = v,
    mangaFilterTrackingStateProvider,
  ),
  _int(
    'library.libraryFilterAnimeDownloadType',
    0,
    2,
    (s) => s.libraryFilterAnimeDownloadType,
    0,
    (s, v) => s.libraryFilterAnimeDownloadType = v,
    mangaFilterDownloadedStateProvider,
  ),
  _int(
    'library.libraryFilterAnimeUnreadType',
    0,
    2,
    (s) => s.libraryFilterAnimeUnreadType,
    0,
    (s, v) => s.libraryFilterAnimeUnreadType = v,
    mangaFilterUnreadStateProvider,
  ),
  _int(
    'library.libraryFilterAnimeStartedType',
    0,
    2,
    (s) => s.libraryFilterAnimeStartedType,
    0,
    (s, v) => s.libraryFilterAnimeStartedType = v,
    mangaFilterStartedStateProvider,
  ),
  _int(
    'library.libraryFilterAnimeBookMarkedType',
    0,
    2,
    (s) => s.libraryFilterAnimeBookMarkedType,
    0,
    (s, v) => s.libraryFilterAnimeBookMarkedType = v,
    mangaFilterBookmarkedStateProvider,
  ),
  _int(
    'library.libraryFilterAnimeCompletedType',
    0,
    2,
    (s) => s.libraryFilterAnimeCompletedType,
    0,
    (s, v) => s.libraryFilterAnimeCompletedType = v,
    mangaFilterCompletedStateProvider,
  ),
  _int(
    'library.libraryFilterAnimeTrackingType',
    0,
    2,
    (s) => s.libraryFilterAnimeTrackingType,
    0,
    (s, v) => s.libraryFilterAnimeTrackingType = v,
    mangaFilterTrackingStateProvider,
  ),
  _int(
    'library.libraryFilterNovelDownloadType',
    0,
    2,
    (s) => s.libraryFilterNovelDownloadType,
    0,
    (s, v) => s.libraryFilterNovelDownloadType = v,
    mangaFilterDownloadedStateProvider,
  ),
  _int(
    'library.libraryFilterNovelUnreadType',
    0,
    2,
    (s) => s.libraryFilterNovelUnreadType,
    0,
    (s, v) => s.libraryFilterNovelUnreadType = v,
    mangaFilterUnreadStateProvider,
  ),
  _int(
    'library.libraryFilterNovelStartedType',
    0,
    2,
    (s) => s.libraryFilterNovelStartedType,
    0,
    (s, v) => s.libraryFilterNovelStartedType = v,
    mangaFilterStartedStateProvider,
  ),
  _int(
    'library.libraryFilterNovelBookMarkedType',
    0,
    2,
    (s) => s.libraryFilterNovelBookMarkedType,
    0,
    (s, v) => s.libraryFilterNovelBookMarkedType = v,
    mangaFilterBookmarkedStateProvider,
  ),
  _int(
    'library.libraryFilterNovelCompletedType',
    0,
    2,
    (s) => s.libraryFilterNovelCompletedType,
    0,
    (s, v) => s.libraryFilterNovelCompletedType = v,
    mangaFilterCompletedStateProvider,
  ),
  _int(
    'library.libraryFilterNovelTrackingType',
    0,
    2,
    (s) => s.libraryFilterNovelTrackingType,
    0,
    (s, v) => s.libraryFilterNovelTrackingType = v,
    mangaFilterTrackingStateProvider,
  ),
  _bool(
    'library.showContinueShelf',
    (s) => s.showContinueShelf,
    true,
    (s, v) => s.showContinueShelf = v,
    continueShelfProvider,
  ),
  _bool(
    'library.showSourceBadge',
    (s) => s.showSourceBadge,
    false,
    (s, v) => s.showSourceBadge = v,
    librarySourceBadgeProvider,
  ),
  _bool(
    'library.showUpdatesBadge',
    (s) => s.showUpdatesBadge,
    true,
    (s, v) => s.showUpdatesBadge = v,
    showUpdatesBadgeStateProvider,
  ),
  _bool(
    'appearance.groupNavDestinations',
    (s) => s.groupNavDestinations,
    true,
    (s, v) => s.groupNavDestinations = v,
    navGroupingProvider,
  ),
  _bool(
    'appearance.tintSurfacesWithPalette',
    (s) => s.tintSurfacesWithPalette,
    false,
    (s, v) => s.tintSurfacesWithPalette = v,
    tintSurfacesStateProvider,
  ),
  _bool(
    'appearance.tvHomeGenreRows',
    (s) => s.tvHomeGenreRows,
    true,
    (s, v) => s.tvHomeGenreRows = v,
    tvHomeGenreRowsProvider,
  ),
  _bool(
    'general.libraryUpdateSkipCompleted',
    (s) => s.libraryUpdateSkipCompleted,
    false,
    (s, v) => s.libraryUpdateSkipCompleted = v,
    libraryUpdateSkipCompletedStateProvider,
  ),
  _bool(
    'general.libraryUpdateSkipUnread',
    (s) => s.libraryUpdateSkipUnread,
    false,
    (s, v) => s.libraryUpdateSkipUnread = v,
    libraryUpdateSkipUnreadStateProvider,
  ),
  _bool(
    'general.libraryUpdateSkipNotStarted',
    (s) => s.libraryUpdateSkipNotStarted,
    false,
    (s, v) => s.libraryUpdateSkipNotStarted = v,
    libraryUpdateSkipNotStartedStateProvider,
  ),
  _bool(
    'general.checkForAppUpdates',
    (s) => s.checkForAppUpdates,
    true,
    (s, v) => s.checkForAppUpdates = v,
    checkForAppUpdatesProvider,
  ),
  _bool(
    'general.clearChapterCacheOnAppLaunch',
    (s) => s.clearChapterCacheOnAppLaunch,
    false,
    (s, v) => s.clearChapterCacheOnAppLaunch = v,
    clearChapterCacheOnAppLaunchStateProvider,
  ),
  _bool(
    'general.updateProgressAfterReading',
    (s) => s.updateProgressAfterReading,
    true,
    (s, v) => s.updateProgressAfterReading = v,
    updateProgressAfterReadingStateProvider,
  ),
  _bool(
    'general.hideNotificationContent',
    (s) => s.hideNotificationContent,
    false,
    (s, v) => s.hideNotificationContent = v,
    hideNotificationContentStateProvider,
  ),
  _bool(
    'download.downloadOnlyOnWifi',
    (s) => s.downloadOnlyOnWifi,
    false,
    (s, v) => s.downloadOnlyOnWifi = v,
    onlyOnWifiStateProvider,
  ),
  _bool(
    'download.saveAsCBZArchive',
    (s) => s.saveAsCBZArchive,
    false,
    (s, v) => s.saveAsCBZArchive = v,
    saveAsCBZArchiveStateProvider,
  ),
  _bool(
    'download.deleteDownloadAfterReading',
    (s) => s.deleteDownloadAfterReading,
    false,
    (s, v) => s.deleteDownloadAfterReading = v,
    deleteDownloadAfterReadingStateProvider,
  ),
  _bool(
    'download.allowConcurrentDownloads',
    (s) => s.allowConcurrentDownloads,
    true,
    (s, v) => s.allowConcurrentDownloads = v,
    allowConcurrentDownloadsStateProvider,
  ),
  _bool(
    'download.deleteBookmarkedAfterReading',
    (s) => s.deleteBookmarkedAfterReading,
    false,
    (s, v) => s.deleteBookmarkedAfterReading = v,
    deleteBookmarkedAfterReadingStateProvider,
  ),
  _bool(
    'download.downloadNewChapters',
    (s) => s.downloadNewChapters,
    false,
    (s, v) => s.downloadNewChapters = v,
    downloadNewChaptersStateProvider,
  ),
  _int(
    'download.concurrentDownloads',
    1,
    100,
    (s) => s.concurrentDownloads,
    1,
    (s, v) => s.concurrentDownloads = v,
    concurrentDownloadsStateProvider,
  ),
  _int(
    'download.downloadDelaySeconds',
    0,
    3600,
    (s) => s.downloadDelaySeconds,
    0,
    (s, v) => s.downloadDelaySeconds = v,
    downloadDelaySecondsStateProvider,
  ),
  _int(
    'download.deleteAfterReadingSlot',
    0,
    4,
    (s) => s.deleteAfterReadingSlot,
    0,
    (s, v) => s.deleteAfterReadingSlot = v,
    deleteAfterReadingSlotStateProvider,
  ),
  _int(
    'download.downloadAheadWhileReading',
    0,
    50,
    (s) => s.downloadAheadWhileReading,
    0,
    (s, v) => s.downloadAheadWhileReading = v,
    downloadAheadWhileReadingStateProvider,
  ),
  _int(
    'reader.readerOrientation',
    0,
    10,
    (s) => s.readerOrientation,
    0,
    (s, v) => s.readerOrientation = v,
    readerOrientationStateProvider,
  ),
  _bool(
    'reader.skipReadChapters',
    (s) => s.skipReadChapters,
    false,
    (s, v) => s.skipReadChapters = v,
    skipReadChaptersStateProvider,
  ),
  _bool(
    'reader.skipFilteredChapters',
    (s) => s.skipFilteredChapters,
    true,
    (s, v) => s.skipFilteredChapters = v,
    skipFilteredChaptersStateProvider,
  ),
  _bool(
    'reader.skipDuplicateChapters',
    (s) => s.skipDuplicateChapters,
    true,
    (s, v) => s.skipDuplicateChapters = v,
    skipDuplicateChaptersStateProvider,
  ),
  _bool(
    'reader.splitTallImages',
    (s) => s.splitTallImages,
    false,
    (s, v) => s.splitTallImages = v,
    splitTallImagesStateProvider,
  ),
  _bool(
    'reader.enableCustomColorFilter',
    (s) => s.enableCustomColorFilter,
    false,
    (s, v) => s.enableCustomColorFilter = v,
    enableCustomColorFilterStateProvider,
  ),
  _FieldGlitch(
    'reader.customColorFilter',
    (s) => {
      'a': s.customColorFilter?.a ?? 0,
      'r': s.customColorFilter?.r ?? 0,
      'g': s.customColorFilter?.g ?? 0,
      'b': s.customColorFilter?.b ?? 0,
    },
    (v) =>
        v is Map &&
        v.length == 4 &&
        [
          'a',
          'r',
          'g',
          'b',
        ].every((k) => v[k] is int && v[k] >= 0 && v[k] <= 255),
    (s, v) => s.customColorFilter = CustomColorFilter(
      a: v['a'] as int,
      r: v['r'] as int,
      g: v['g'] as int,
      b: v['b'] as int,
    ),
    customColorFilterStateProvider,
  ),
  _int(
    'reader.colorFilterBlendMode',
    0,
    ColorFilterBlendMode.values.length - 1,
    (s) => s.colorFilterBlendMode.index,
    0,
    (s, v) => s.colorFilterBlendMode = ColorFilterBlendMode.values[v],
    colorFilterBlendModeStateProvider,
  ),
  _FieldGlitch(
    'player.playerVideoFit',
    (s) => s.playerVideoFit ?? BoxFit.contain.name,
    (v) => v is String && BoxFit.values.any((f) => f.name == v),
    (s, v) => s.playerVideoFit = v as String,
    playerVideoFitStateProvider,
  ),
  _bool(
    'player.subtitlesOnByDefault',
    (s) => s.subtitlesOnByDefault,
    true,
    (s, v) => s.subtitlesOnByDefault = v,
    subtitlesOnByDefaultStateProvider,
  ),
  _bool(
    'player.autoPlayNextEpisode',
    (s) => s.autoPlayNextEpisode,
    true,
    (s, v) => s.autoPlayNextEpisode = v,
    autoPlayNextEpisodeProvider,
  ),
  _bool(
    'player.rememberPlayerVolume',
    (s) => s.rememberPlayerVolume,
    false,
    (s, v) => s.rememberPlayerVolume = v,
    rememberPlayerVolumeStateProvider,
  ),
  _bool(
    'player.rememberPlayerBrightness',
    (s) => s.rememberPlayerBrightness,
    false,
    (s, v) => s.rememberPlayerBrightness = v,
    rememberPlayerBrightnessStateProvider,
  ),
  _FieldGlitch(
    'player.playerVideoFilters',
    (s) => [
      for (final f in VideoFilter.values)
        s.playerVideoFilters?.elementAtOrNull(f.index) ?? 0,
    ],
    (v) =>
        v is List &&
        v.length == VideoFilter.values.length &&
        v.every(
          (n) => n is int && n >= VideoFilter.min && n <= VideoFilter.max,
        ),
    (s, v) => s.playerVideoFilters = (v as List).cast<int>(),
    videoFiltersStateProvider,
  ),
  _int(
    'player.audioDelayMs',
    -10000,
    10000,
    (s) => s.audioDelayMs,
    0,
    (s, v) => s.audioDelayMs = v,
    audioDelayStateProvider,
  ),
];

final _byKey = {for (final f in _fields) f.key: f};

final liveSyncMoreSettingKeysGlitch = _byKey.keys.toSet();

Map<String, dynamic> liveSyncMoreAppSettingsGlitch(Settings s) => {
  for (final f in _fields) f.key: f.read(s),
};

bool validLiveSyncMoreSettingGlitch(String key, dynamic value) =>
    _byKey[key]?.valid(value) ?? false;

void applyLiveSyncMoreSettingGlitch(Settings s, String key, dynamic value) =>
    _byKey[key]?.write(s, value);

void refreshLiveSyncMoreSettingGlitch(Ref ref, String key) {
  final field = _byKey[key];
  if (field != null) ref.invalidate(field.refresh);
}
