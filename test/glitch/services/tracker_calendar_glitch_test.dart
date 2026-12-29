import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/tracker_calendar_glitch.dart';

void main() {
  test('TrackerAiringEventGlitch.badge formats season/episode and source', () {
    final now = DateTime(2026, 12, 29, 23, 0);

    expect(
      TrackerAiringEventGlitch(
        airingAt: now,
        sourceLabel: 'Trakt',
        season: 2,
        episode: 4,
      ).badge,
      'S2E4 · Trakt',
    );
    expect(
      TrackerAiringEventGlitch(
        airingAt: now,
        sourceLabel: 'AniList',
        episode: 5,
      ).badge,
      'EP 5 · AniList',
    );
    expect(
      TrackerAiringEventGlitch(
        airingAt: now,
        sourceLabel: 'Trakt',
      ).badge,
      'Trakt',
    );
  });
}
