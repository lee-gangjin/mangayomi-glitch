import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/track_search.dart';
import 'package:mangayomi/services/anilist_discovery.dart';
import 'package:mangayomi/services/trackers/mangabaka.dart';
import 'package:mangayomi/services/trackers/trakt_tv.dart';

void main() {
  group('preferredAniListTitle', () {
    test('prefers Hangul native title for Korean works', () {
      expect(
        preferredAniListTitle(
          userPreferred: 'Solo Leveling',
          english: 'Solo Leveling',
          romaji: 'Na Honjaman Level Up',
          native: '나 혼자만 레벨업',
          countryOfOrigin: 'KR',
        ),
        '나 혼자만 레벨업',
      );
      expect(
        preferredAniListTitle(
          english: 'Omniscient Reader',
          native: '전지적 독자 시점',
        ),
        '전지적 독자 시점',
      );
    });

    test('keeps English/userPreferred title for non-Korean works', () {
      expect(
        preferredAniListTitle(
          userPreferred: 'Frieren',
          english: 'Frieren: Beyond Journey\'s End',
          romaji: 'Sousou no Frieren',
          native: '葬送のフリーレン',
          countryOfOrigin: 'JP',
        ),
        'Frieren',
      );
    });
  });

  group('TraktTv.applyKoreanTranslationPayload', () {
    test('replaces title and summary when Korean translation has text', () {
      final item = TrackSearch(
        title: 'Solo Leveling',
        summary: 'English overview',
      );
      TraktTv.applyKoreanTranslationPayload(item, [
        {
          'title': '나 혼자만 레벨업',
          'overview': '인류 최약 병기 성진우의 각성 이야기.',
          'language': 'ko',
        },
      ]);
      expect(item.title, '나 혼자만 레벨업');
      expect(item.summary, '인류 최약 병기 성진우의 각성 이야기.');
    });

    test('keeps original values when translation fields are empty', () {
      final item = TrackSearch(
        title: 'Original',
        summary: 'Original overview',
      );
      TraktTv.applyKoreanTranslationPayload(item, [
        {'title': '  ', 'overview': ''},
      ]);
      expect(item.title, 'Original');
      expect(item.summary, 'Original overview');
    });
  });

  group('MangaBakaTracker.bestDescriptionForTest', () {
    test('prefers Korean description from list or map and falls back', () {
      expect(
        MangaBakaTracker.bestDescriptionForTest({
          'description': 'English description',
          'descriptions': [
            {'language': 'en', 'description': 'EN'},
            {'language': 'ko', 'description': '한국어 줄거리'},
          ],
        }),
        '한국어 줄거리',
      );
      expect(
        MangaBakaTracker.bestDescriptionForTest({
          'description': 'English description',
          'descriptions': {'ko': '맵 한국어 줄거리'},
        }),
        '맵 한국어 줄거리',
      );
      expect(
        MangaBakaTracker.bestDescriptionForTest({
          'description': 'Fallback description',
        }),
        'Fallback description',
      );
    });
  });
}
