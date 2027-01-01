import 'package:mangayomi/repositories/track_repository.dart';

Future<void> setTrackerRefreshingGlitch(int syncId, bool refreshing) =>
    trackRepository.writeTransaction(() {
      final current = trackRepository.getPreferenceById(syncId);
      if (current == null) return;
      current.refreshing = refreshing;
      trackRepository.putAllPreferencesSync([current]);
    });
