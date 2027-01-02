import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/track_search.dart';
import 'package:mangayomi/modules/tracker_library/tracker_section_l10n_glitch.dart';
import 'package:mangayomi/services/anilist_discovery.dart';
import 'package:mangayomi/services/trackers/kitsu.dart';
import 'package:mangayomi/services/trackers/mangabaka.dart';
import 'package:mangayomi/services/trackers/myanimelist.dart';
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

    test('uses clean Korean synonym for non-Korean works when available', () {
      expect(
        preferredAniListTitle(
          userPreferred: 'Sousou no Frieren',
          english: 'Frieren: Beyond Journey\'s End',
          native: '葬送のフリーレン',
          countryOfOrigin: 'JP',
          synonyms: ['フリーレン 한글', '장송의 프리렌'],
        ),
        '장송의 프리렌',
      );
      expect(
        preferredAniListTitle(
          userPreferred: 'Frieren',
          native: '葬送のフリーレン',
          countryOfOrigin: 'JP',
          synonyms: ['Frieren', 'フリーレン'],
        ),
        'Frieren',
      );
    });
  });

  group('pickKoreanTitleGlitch', () {
    test('returns first Hangul candidate without Japanese Kana', () {
      expect(
        pickKoreanTitleGlitch([null, '  ', 'English', 'テスト 한글', '귀멸의 칼날']),
        '귀멸의 칼날',
      );
      expect(pickKoreanTitleGlitch(['Only English', '日本語だけ']), isNull);
    });
  });

  group('preferredKitsuTitle', () {
    test('prefers Korean title keys over canonicalTitle', () {
      expect(
        preferredKitsuTitle(
          {'en': 'Solo Leveling', 'ko_kr': '나 혼자만 레벨업'},
          'Solo Leveling',
        ),
        '나 혼자만 레벨업',
      );
      expect(
        preferredKitsuTitle({'ko': '전지적 독자 시점'}, 'Omniscient Reader'),
        '전지적 독자 시점',
      );
      expect(
        preferredKitsuTitle({'en': 'Frieren'}, 'Frieren'),
        'Frieren',
      );
    });
  });

  group('preferredMalTitle', () {
    test('prefers Korean synonym from alternative_titles', () {
      expect(
        preferredMalTitle(
          {
            'en': 'Jujutsu Kaisen',
            'ja': '呪術廻戦',
            'synonyms': ['JJK', '주술회전'],
          },
          'Jujutsu Kaisen',
        ),
        '주술회전',
      );
      expect(
        preferredMalTitle({'en': 'Frieren', 'synonyms': ['Frieren']}, 'Frieren'),
        'Frieren',
      );
    });
  });

  group('localizeTrackerSectionNameGlitch', () {
    test('translates known English section headers and preserves others', () {
      expect(localizeTrackerSectionNameGlitch('Continue reading'), '이어 읽기');
      expect(localizeTrackerSectionNameGlitch('Trending Series'), '급상승 시리즈');
      expect(localizeTrackerSectionNameGlitch('Search results'), '검색 결과');
      expect(localizeTrackerSectionNameGlitch('읽는 중'), '읽는 중');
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
