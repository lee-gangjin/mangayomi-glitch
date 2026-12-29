import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/trackers/mangabaka.dart';

void main() {
  group('MangaBakaTracker helpers', () {
    test('prefers primary Korean title, then any Korean, then default', () {
      expect(
        MangaBakaTracker.bestTitleForTest({
          'id': 1,
          'title': 'Default Title',
          'titles': [
            {'language': 'ko', 'is_primary': false, 'title': '기타 한국어'},
            {'language': 'ko', 'is_primary': true, 'title': '대표 한국어'},
          ],
        }),
        '대표 한국어',
      );
      expect(
        MangaBakaTracker.bestTitleForTest({
          'id': 2,
          'title': 'Default Title',
          'titles': [
            {'language': 'ko', 'is_primary': false, 'title': '기타 한국어'},
          ],
        }),
        '기타 한국어',
      );
      expect(
        MangaBakaTracker.bestTitleForTest({
          'id': 3,
          'title': 'English Primary',
          'titles': [
            {'language': 'ja', 'is_primary': true, 'title': '日本語'},
          ],
        }),
        'English Primary',
      );
      expect(
        MangaBakaTracker.bestTitleForTest({'id': 4, 'titles': []}),
        'ID: 4',
      );
    });

    test('parses valid rating steps and defaults invalid values to 1', () {
      expect(MangaBakaTracker.parseRatingStepsForTest(5), 5);
      expect(MangaBakaTracker.parseRatingStepsForTest('10'), 10);
      expect(MangaBakaTracker.parseRatingStepsForTest(25), 25);
      expect(MangaBakaTracker.parseRatingStepsForTest(3), 1);
      expect(MangaBakaTracker.parseRatingStepsForTest(null), 1);
    });

    test('returns total_chapters only for completed/cancelled works', () {
      expect(
        MangaBakaTracker.totalChaptersForTest({
          'status': 'completed',
          'total_chapters': 120,
        }),
        120,
      );
      expect(
        MangaBakaTracker.totalChaptersForTest({
          'status': 'cancelled',
          'total_chapters': 15,
        }),
        15,
      );
      expect(
        MangaBakaTracker.totalChaptersForTest({
          'status': 'releasing',
          'total_chapters': 80,
        }),
        0,
      );
    });
  });
}
