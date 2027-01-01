import 'dart:io';

import 'package:mangayomi/services/cast/controller_glitch.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/l10n/generated/app_localizations_en.dart';
import 'package:mangayomi/l10n/generated/app_localizations_ko.dart';
import 'package:mangayomi/modules/more/settings/settings_index.dart';
import 'package:mangayomi/modules/more/settings/settings_screen.dart';
import 'package:mangayomi/modules/more/settings/settings_search.dart';

void main() {
  test('anime instructions share the AI API route in both languages', () {
    for (final l in [AppLocalizationsEn(), AppLocalizationsKo()]) {
      final query = l.localeName == 'ko' ? '애니 지침' : 'Anime instructions';
      expect(searchSettings(query, l).single.route, '/glitchAiApi');
    }
  });
  test('moved options use native routes in both languages', () {
    for (final l in [AppLocalizationsEn(), AppLocalizationsKo()]) {
      final groups = {
        '/browseS': (
          l.browse,
          ['Hide recently used sources', 'Swap popular and latest'],
        ),
        '/general': (
          '${l.general} › ${l.library}',
          [
            'Parallel library updates',
            'Parallel updates per source',
            'Hide library update toast',
            'Refresh when opening a series',
            'Hide recommendations and related titles',
            'Hide chapter numbering notice',
            'Auto grid cover max width',
          ],
        ),
        '/appearance': (
          '${l.appearance} › ${l.group_navigation}',
          ['Always show bottom menu', 'Duo reader right rail'],
        ),
      };
      for (final group in groups.entries) {
        for (final title in group.value.$2) {
          final entry = settingsIndexGlitch.singleWhere(
            (e) => e.title(AppLocalizationsEn()) == title,
          );
          final hits = searchSettings(
            entry.title(l),
            l,
          ).where((e) => e.title(l) == entry.title(l));
          expect(hits, hasLength(1));
          expect(hits.single.route, group.key);
          expect(hits.single.extra, isNull);
          expect(hits.single.section(l), group.value.$1);
        }
      }
    }
  });

  test('global controls open the matching reader section and novel tab', () {
    for (final (query, route, extra) in [
      ('Back gesture dead zone', '/readerSettingsSection', 2),
      ('Webtoon and vertical side margins', '/readerSettingsSection', 0),
      ('Arrow key seek interval', '/playerMode', null),
      ('TTS background playback', '/novelReaderMode', 'tts'),
      ('Novel tap zones', '/novelReaderMode', null),
      ('Remove extra paragraph spacing', '/novelReaderMode', null),
    ]) {
      final hit = searchSettings(query, AppLocalizationsEn()).single;
      expect((hit.route, hit.extra), (route, extra));
    }
  });

  test('download controls open native downloads and the cleanup route', () {
    for (final l in [AppLocalizationsEn(), AppLocalizationsKo()]) {
      final ko = l.localeName == 'ko';
      for (final query in [
        ko ? '만화 읽는 중 미리 다운로드' : 'Download ahead while reading manga',
        ko ? '소설 읽는 중 미리 다운로드' : 'Download ahead while reading novels',
        ko ? '애니 보는 중 미리 다운로드' : 'Download ahead while watching anime',
        ko ? '다운로드 어시스턴트에 위임' : 'Delegate downloads to Glitch Assistant',
      ]) {
        final hit = searchSettings(query, l).single;
        expect(hit.route, '/downloads');
        expect(hit.section(l), l.downloads);
      }
      expect(
        searchSettings(
          l.download_ahead,
          l,
        ).every((e) => e.route == '/downloads'),
        isTrue,
      );
      expect(
        searchSettings(ko ? '다운로드한 작품' : 'Downloaded works', l).single.route,
        '/glitchDownloads',
      );
    }
  });

  test('enhancement search opens the moved Manga and Anime menus', () {
    for (final l10n in [AppLocalizationsKo(), AppLocalizationsEn()]) {
      final ko = l10n.localeName.startsWith('ko');
      final page = ko ? '페이지 전환 방식' : 'Page transition';
      for (final query in [page, ko ? '플립북' : 'Flipbook']) {
        expect(
          searchSettings(
            query,
            l10n,
          ).where((hit) => hit.title(l10n) == page).map((hit) => hit.route),
          unorderedEquals(['/readerSettingsSection', '/novelReaderMode']),
        );
      }
      expect(
        searchSettings(
          ko ? '넘김 애니메이션 생략' : 'Skip left-to-right page animation',
          l10n,
        ).single.title(l10n),
        page,
      );
      final root = searchSettings(ko ? '업스케일' : 'Upscale', l10n).first;
      expect(root.extra, 'upscale');
      expect(root.section(l10n), ko ? '업스케일' : 'Upscale');
      for (final query in [
        ko ? '프레임 보간' : 'Frame interpolation',
        ko ? '기본 업스케일' : 'Default upscale',
      ]) {
        final hit = searchSettings(query, l10n).single;
        expect(hit.extra, 'upscale-anime');
        expect(hit.section(l10n), ko ? '업스케일 › 애니' : 'Upscale › Anime');
      }
      final manga = searchSettings(
        ko ? '만화 업스케일' : 'Manga upscale',
        l10n,
      ).first;
      expect(manga.title(l10n), ko ? '만화 업스케일' : 'Manga upscale');
      expect(manga.extra, 'upscale-manga');
      final models = searchSettings(
        ko ? '모델 설정' : 'Model settings',
        l10n,
      ).first;
      expect(models.title(l10n), ko ? '모델' : 'Models');
      for (final (label, route) in [
        (ko ? 'AI 키' : 'AI keys', '/glitchAiApi'),
        ('AI API', '/glitchAiApi'),
        (ko ? '모델' : 'Models', '/glitchModels'),
        (ko ? '번역' : 'Translation', '/glitchSection'),
        (ko ? '글리치 어시스턴트' : 'Glitch Assistant', '/glitchAssistant'),
      ]) {
        final hit = searchSettings(label, l10n).first;
        expect(hit.route, route, reason: label);
        expect(hit.section(l10n), startsWith('AI › '));
        if (route == '/glitchSection') expect(hit.extra, 'translate');
      }
      expect(models.route, '/glitchModels');
      expect(models.section(l10n), contains(ko ? '모델 설정' : 'Model settings'));
      expect(
        searchSettings(ko ? '오버레이 통계' : 'Overlay stats', l10n).single.route,
        '/playerMode',
      );
    }
  });

  test('Glitch settings are searchable in Korean and English at their actual routes', () {
    for (final l10n in [AppLocalizationsKo(), AppLocalizationsEn()]) {
      for (final entry in settingsIndexGlitch) {
        expect(
          searchSettings(
            entry.title(l10n),
            l10n,
          ).any((hit) => hit.route == entry.route),
          isTrue,
          reason: entry.title(l10n),
        );
      }
    }
    expect(
      searchSettings('시리즈별 글리치 설정 초기화', AppLocalizationsKo()).single.route,
      '/general',
    );
    expect(
      searchSettings('server token', AppLocalizationsEn()).single.route,
      '/glitchAssistant',
    );
    final cast = searchSettings('Chromecast', AppLocalizationsEn());
    if (castSupportedGlitch) {
      expect(cast.first.extra, 'cast');
      expect(cast.first.section(AppLocalizationsKo()), '크롬캐스트');
      expect(cast.first.section(AppLocalizationsEn()), 'Chromecast');
    } else {
      expect(cast, isEmpty);
    }
    final sni = searchSettings('SNI', AppLocalizationsEn()).single;
    expect(sni.route, '/general');
    expect(sni.extra, isNull);
    final gamepad = settingsIndexGlitch
        .where((e) => e.title(AppLocalizationsEn()) == 'Direct gamepad input')
        .toList();
    expect(gamepad, hasLength(Platform.isLinux ? 1 : 0));
    if (Platform.isLinux) {
      expect(gamepad.single.route, '/general');
      expect(gamepad.single.extra, isNull);
      expect(
        gamepad.single.section(AppLocalizationsEn()),
        '${AppLocalizationsEn().general} › ${AppLocalizationsEn().other}',
      );
      expect(
        gamepad.single.section(AppLocalizationsKo()),
        '${AppLocalizationsKo().general} › ${AppLocalizationsKo().other}',
      );
    }
    for (final entry in settingsIndexGlitch.where(
      (e) =>
          const [
            '/general',
            '/glitchWireguard',
            '/glitchExitSources',
          ].contains(e.route) &&
          e.section(AppLocalizationsEn()) != 'General › Library' &&
          !gamepad.contains(e),
    )) {
      expect(entry.section(AppLocalizationsEn()), 'General › Network');
      expect(entry.section(AppLocalizationsKo()), '일반 › 네트워크');
    }
    for (final entry in settingsIndexGlitch) {
      if (entry.route == '/glitchSection') {
        final section = GlitchSectionGlitch.of(entry.extra! as String);
        expect(section, isNotNull, reason: '');
        expect(section!.children(), isNotEmpty);
      }
    }
  });
}
