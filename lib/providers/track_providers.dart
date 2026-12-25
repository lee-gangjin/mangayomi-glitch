// GLITCH
import 'package:mangayomi/glitch/repositories/track_preference_glitch.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/models/track_preference.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/repositories/track_repository.dart';
import 'package:mangayomi/repositories/tracker_library_cache_repository.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
part 'track_providers.g.dart';

@riverpod
class Tracks extends _$Tracks {
  @override
  TrackPreference? build({required int? syncId}) {
    if (syncId == null) return null;
    return trackRepository.getPreferenceById(syncId);
  }

  void setRefreshing(bool refreshing) {
    final id = syncId;
    if (id == null) return;
    setTrackerRefreshingGlitch(id, refreshing).then((_) {
      if (ref.mounted) ref.invalidateSelf();
    }); // GLITCH
  }

  void login(TrackPreference trackPreference) {
    trackRepository.savePreference(trackPreference).then((_) {
      if (ref.mounted) ref.invalidateSelf();
    });
  }

  void logout() {
    final id = syncId;
    if (id == null) return;
    trackerLibraryCacheRepository.deleteByPrefix('$id-');
    trackRepository.deletePreference(id).then((_) {
      if (ref.mounted) ref.invalidateSelf();
    });
  }

  void updateTrackManga(Track track, ItemType itemType) {
    final tra = trackRepository.getBySyncIdAndMangaId(syncId, track.mangaId);
    if (tra.isNotEmpty) {
      track.id = tra.first.id;
    }

    trackRepository.save(
      track
        ..syncId = syncId
        ..itemType = itemType,
    );
  }

  void deleteTrackManga(Track track) {
    trackRepository.delete(track);
  }
}

@riverpod
class UpdateProgressAfterReadingState
    extends _$UpdateProgressAfterReadingState {
  @override
  bool build() {
    return settingsRepository.current.updateProgressAfterReading ?? true;
  }

  void set(bool value) {
    state = value;
    settingsRepository.update((s) => s.updateProgressAfterReading = value);
  }
}
