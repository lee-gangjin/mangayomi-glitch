import 'package:mangayomi/providers/tts_engine_glitch.dart';

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/main_view/providers/tv_mode_provider.dart';
import 'package:mangayomi/modules/anime/providers/state_provider.dart';
import 'package:mangayomi/modules/more/settings/appearance/providers/app_ui_scale_state_provider.dart';
import 'package:mangayomi/providers/blend_level_state_provider.dart';
import 'package:mangayomi/providers/date_format_state_provider.dart';
import 'package:mangayomi/providers/flex_scheme_color_state_provider.dart';
import 'package:mangayomi/providers/floating_navigation_bar_state_provider.dart';
import 'package:mangayomi/providers/pure_black_dark_mode_state_provider.dart';
import 'package:mangayomi/providers/theme_mode_state_provider.dart';
import 'package:mangayomi/modules/more/settings/player/providers/player_audio_state_provider.dart';
import 'package:mangayomi/modules/more/settings/player/providers/player_decoder_state_provider.dart';
import 'package:mangayomi/modules/more/settings/player/providers/player_state_provider.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/providers/l10n_providers.dart';

const liveSyncExtendedSettingGroupsGlitch = {
  'appearance_settings',
  'navigation_settings',
  'reader_settings',
  'novel_reader_settings',
  'player_settings',
};

Map<String, dynamic> liveSyncExtendedAppSettingsGlitch(Settings s) => {
  'appearance.tvHomeStyle': s.tvHomeStyle ?? 'auto',
  'player.tvPlayerStyle': s.tvPlayerStyle ?? true,
  'appearance.dateFormat': (s.dateFormat ?? "M/d/y"),
  'appearance.relativeTimesTamps': (s.relativeTimesTamps ?? 2),
  'appearance.flexSchemeColorIndex': (s.flexSchemeColorIndex ?? 2),
  'appearance.flexColorSchemeBlendLevel': (s.flexColorSchemeBlendLevel ?? 10.0),
  'appearance.pureBlackDarkMode': (s.pureBlackDarkMode ?? false),
  'appearance.useFloatingNavigationBar': (s.useFloatingNavigationBar ?? false),
  'appearance.themeIsDark': (s.themeIsDark ?? false),
  'appearance.followSystemTheme': (s.followSystemTheme ?? false),
  'appearance.appUiScale': (s.appUiScale ?? 1.0),
  'reader.defaultReaderMode': s.defaultReaderMode.index,
  'reader.animatePageTransitions': (s.animatePageTransitions ?? true),
  'reader.doubleTapAnimationSpeed': (s.doubleTapAnimationSpeed ?? 1),
  'reader.cropBorders': (s.cropBorders ?? false),
  'reader.scaleType': s.scaleType.index,
  'reader.pagePreloadAmount': (s.pagePreloadAmount ?? 6),
  'reader.backgroundColor': s.backgroundColor.index,
  'reader.usePageTapZones': (s.usePageTapZones ?? true),
  'reader.fullScreenReader': (s.fullScreenReader ?? true),
  'appearance.navigationOrder': (s.navigationOrder ?? <String>[]),
  'appearance.hideItems': (s.hideItems ?? <String>['/trackerLibrary']),
  'appearance.mergeLibraryNavMobile': (s.mergeLibraryNavMobile ?? false),
  'novel_reader.novelFontSize': (s.novelFontSize ?? 14),
  'novel_reader.novelTextAlign': s.novelTextAlign.index,
  'novel_reader.novelReaderTheme': (s.novelReaderTheme ?? '#292832'),
  'novel_reader.novelReaderTextColor': (s.novelReaderTextColor ?? '#CCCCCC'),
  'novel_reader.novelReaderPadding': (s.novelReaderPadding ?? 16),
  'novel_reader.novelReaderLineHeight': (s.novelReaderLineHeight ?? 1.5),
  'novel_reader.novelFontFamily': (s.novelFontFamily ?? ''),
  'novel_reader.novelShowScrollPercentage':
      (s.novelShowScrollPercentage ?? true),
  'novel_reader.novelRemoveExtraParagraphSpacing':
      (s.novelRemoveExtraParagraphSpacing ?? false),
  'novel_reader.novelTapToScroll': (s.novelTapToScroll ?? false),
  'reader.showPagesNumber': (s.showPagesNumber ?? true),
  'reader.keepScreenOnReader': (s.keepScreenOnReader ?? true),
  'reader.webtoonSidePadding': (s.webtoonSidePadding ?? 0),
  'reader.showPageGaps': (s.showPageGaps ?? true),
  'reader.autoReadDuplicateChapters': (s.autoReadDuplicateChapters ?? false),
  'reader.invertColors': (s.invertColors ?? false),
  'reader.grayscale': (s.grayscale ?? false),
  'reader.readerBrightness': (s.readerBrightness ?? 0.0),
  'reader.readerContrast': (s.readerContrast ?? 1.0),
  'reader.readerSaturation': (s.readerSaturation ?? 1.0),
  'reader.readerNavigationLayout': (s.readerNavigationLayout ?? 0),
  'novel_reader.ttsSpeechRate': (s.ttsSpeechRate ?? 0.5),
  'novel_reader.ttsPitch': (s.ttsPitch ?? 1.0),
  'novel_reader.ttsLanguage': (s.ttsLanguage ?? ''),
  'reader.splitWidePages': (s.splitWidePages ?? false),
  'reader.dualPageInvert': (s.dualPageInvert ?? false),
  'reader.dualPageRotateToFit': (s.dualPageRotateToFit ?? false),
  'reader.dualPageRotateToFitInvert': (s.dualPageRotateToFitInvert ?? false),
  'reader.doublePageSingleFirstPage': (s.doublePageSingleFirstPage ?? false),
  'reader.doublePageAuto': (s.doublePageAuto ?? false),
  'reader.landscapeZoom': (s.landscapeZoom ?? false),
  'reader.zoomStartPosition': (s.zoomStartPosition ?? 1),
  'reader.navigateToPan': (s.navigateToPan ?? true),
  'reader.tappingInversion': (s.tappingInversion ?? 0),
  'reader.flashOnPageChange': (s.flashOnPageChange ?? false),
  'reader.flashDuration': (s.flashDuration ?? 100),
  'reader.flashInterval': (s.flashInterval ?? 1),
  'reader.flashColor': (s.flashColor ?? 0),
  'reader.showNavigationOverlayOnStart':
      (s.showNavigationOverlayOnStart ?? false),
  'reader.webtoonDisableZoomOut': (s.webtoonDisableZoomOut ?? false),
  'reader.webtoonDoubleTapZoomEnabled': (s.webtoonDoubleTapZoomEnabled ?? true),
  'reader.readerHideThreshold': (s.readerHideThreshold ?? 1),
  'reader.chapterSwipeStartAction': (s.chapterSwipeStartAction ?? 0),
  'reader.chapterSwipeEndAction': (s.chapterSwipeEndAction ?? 1),
  'player.audioPreferredLanguages': (s.audioPreferredLanguages ?? ""),
  'player.enableAudioPitchCorrection': (s.enableAudioPitchCorrection ?? true),
  'player.audioChannels': s.audioChannels.index,
  'player.volumeBoostCap': (s.volumeBoostCap ?? 30),
  'player.defaultSubtitleLang':
      (s.defaultSubtitleLang ?? L10nLocale(languageCode: 'en', countryCode: ''))
          .toJson(),
  'player.markEpisodeAsSeenType': (s.markEpisodeAsSeenType ?? 75),
  'player.defaultSkipIntroLength': (s.defaultSkipIntroLength ?? 85),
  'player.defaultDoubleTapToSkipLength': (s.defaultDoubleTapToSkipLength ?? 10),
  'player.defaultPlayBackSpeed': (s.defaultPlayBackSpeed ?? 1.0),
  'player.fullScreenPlayer': (s.fullScreenPlayer ?? false),
  'player.enableAniSkip': (s.enableAniSkip ?? false),
  'player.enableAutoSkip': (s.enableAutoSkip ?? false),
  'player.aniSkipTimeoutLength': (s.aniSkipTimeoutLength ?? 5),
  'player.useLibass': (s.useLibass ?? true),
  'player.forceLandscapePlayer': (s.forceLandscapePlayer ?? false),
  'player.hwdecMode': (s.hwdecMode ?? "auto"),
  'player.enableHardwareAcceleration': (s.enableHardwareAcceleration ?? 'auto'),
  'player.debandingType': s.debandingType.index,
  'player.enableGpuNext': (s.enableGpuNext ?? false),
  'player.useYUV420P': (s.useYUV420P ?? false),
  'appearance.locale':
      (s.locale ?? L10nLocale(languageCode: 'en', countryCode: '')).toJson(),
  'player.playerSubtitleSettings':
      (s.playerSubtitleSettings ?? PlayerSubtitleSettings()).toJson(),
};

bool validLiveSyncExtendedSettingGlitch(String key, dynamic value) {
  bool integer(int min, int max) =>
      value is int && value >= min && value <= max;
  bool number(num min, num max) =>
      value is num && value.isFinite && value >= min && value <= max;
  bool text(dynamic v, int max) =>
      v is String &&
      utf8.encode(v).length <= max &&
      !v.contains(RegExp(r'[\x00\r\n]'));
  switch (key) {
    case 'appearance.tvHomeStyle':
      return value is bool || value == 'auto';
    case 'player.tvPlayerStyle':
      return value is bool;
    case 'appearance.dateFormat':
      return value is String &&
          const {
            'M/d/y',
            'MM/dd/yy',
            'dd/MM/yy',
            'yyyy-MM-dd',
            'dd MMM yyyy',
            'MMM dd, yyyy',
          }.contains(value);
    case 'appearance.relativeTimesTamps':
    case 'reader.doubleTapAnimationSpeed':
    case 'reader.zoomStartPosition':
    case 'reader.flashColor':
    case 'player.debandingType':
      return integer(0, 2);
    case 'appearance.flexSchemeColorIndex':
      return integer(0, ThemeAA.schemes.length - 1);
    case 'appearance.flexColorSchemeBlendLevel':
      return number(0, 40);
    case 'appearance.appFontFamily':
    case 'novel_reader.novelFontFamily':
    case 'novel_reader.ttsLanguage':
    case 'player.audioPreferredLanguages':
      return text(value, 512);
    case 'appearance.pureBlackDarkMode':
    case 'appearance.useFloatingNavigationBar':
    case 'appearance.themeIsDark':
    case 'appearance.followSystemTheme':
    case 'reader.animatePageTransitions':
    case 'reader.cropBorders':
    case 'reader.usePageTapZones':
    case 'reader.fullScreenReader':
    case 'appearance.mergeLibraryNavMobile':
    case 'novel_reader.novelShowScrollPercentage':
    case 'novel_reader.novelRemoveExtraParagraphSpacing':
    case 'novel_reader.novelTapToScroll':
    case 'reader.showPagesNumber':
    case 'reader.keepScreenOnReader':
    case 'reader.showPageGaps':
    case 'reader.autoReadDuplicateChapters':
    case 'reader.invertColors':
    case 'reader.grayscale':
    case 'reader.splitWidePages':
    case 'reader.dualPageInvert':
    case 'reader.dualPageRotateToFit':
    case 'reader.dualPageRotateToFitInvert':
    case 'reader.doublePageSingleFirstPage':
    case 'reader.doublePageAuto':
    case 'reader.landscapeZoom':
    case 'reader.navigateToPan':
    case 'reader.flashOnPageChange':
    case 'reader.showNavigationOverlayOnStart':
    case 'reader.webtoonDisableZoomOut':
    case 'reader.webtoonDoubleTapZoomEnabled':
    case 'player.enableAudioPitchCorrection':
    case 'player.fullScreenPlayer':
    case 'player.enableAniSkip':
    case 'player.enableAutoSkip':
    case 'player.useLibass':
    case 'player.forceLandscapePlayer':
    case 'player.enableGpuNext':
    case 'player.useYUV420P':
      return value is bool;
    case 'appearance.appUiScale':
      return number(0.85, 1.25);
    case 'reader.defaultReaderMode':
      return integer(0, 6);
    case 'reader.scaleType':
      return integer(0, 5);
    case 'reader.readerNavigationLayout':
      return integer(0, 6);
    case 'reader.pagePreloadAmount':
      return integer(1, 20);
    case 'reader.backgroundColor':
      return integer(0, BackgroundColor.values.length - 1);
    case 'appearance.navigationOrder':
      return _routes(value);
    case 'appearance.hideItems':
      return _routes(value) && !(value as List).contains('/more');
    case 'novel_reader.novelFontSize':
      return integer(8, 100);
    case 'novel_reader.novelTextAlign':
      return integer(0, NovelTextAlign.values.length - 1);
    case 'novel_reader.novelReaderTheme':
    case 'novel_reader.novelReaderTextColor':
      return value is String && RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(value);
    case 'novel_reader.novelReaderPadding':
    case 'reader.webtoonSidePadding':
      return integer(0, 50);
    case 'novel_reader.novelReaderLineHeight':
      return number(1, 3);
    case 'reader.readerBrightness':
      return number(-1, 1);
    case 'reader.readerContrast':
    case 'reader.readerSaturation':
      return number(0, 2);
    case 'novel_reader.ttsSpeechRate':
      return number(0.1, ttsMaxRateGlitch);
    case 'novel_reader.ttsPitch':
      return number(0.5, 2);
    case 'reader.tappingInversion':
    case 'reader.readerHideThreshold':
    case 'reader.chapterSwipeStartAction':
    case 'reader.chapterSwipeEndAction':
      return integer(0, 3);
    case 'reader.flashDuration':
      return integer(50, 500);
    case 'reader.flashInterval':
      return integer(1, 10);
    case 'player.audioChannels':
      return integer(0, 4);
    case 'player.volumeBoostCap':
      return integer(0, 200);
    case 'player.defaultSubtitleLang':
    case 'appearance.locale':
      return value is Map &&
          value.length == 2 &&
          value['languageCode'] is String &&
          RegExp(r'^[a-zA-Z]{2,8}$')
              .hasMatch(value['languageCode'] as String) &&
          (value['countryCode'] == null ||
              (value['countryCode'] is String &&
                  RegExp(r'^[a-zA-Z0-9]{0,8}$')
                      .hasMatch(value['countryCode'] as String)));
    case 'player.markEpisodeAsSeenType':
      return integer(0, 100);
    case 'player.defaultSkipIntroLength':
      return integer(0, 9999);
    case 'player.defaultDoubleTapToSkipLength':
      return integer(1, 9999);
    case 'player.defaultPlayBackSpeed':
      return number(0.1, 4);
    case 'player.aniSkipTimeoutLength':
      return integer(0, 60);
    case 'player.hwdecMode':
      return value is String && hwdecs.containsKey(value);
    case 'player.enableHardwareAcceleration':
      return value is bool || value == 'auto';
    case 'player.playerSubtitleSettings':
      return value is Map &&
          value.length == 16 &&
          value['fontSize'] is int &&
          value['fontSize'] >= 1 &&
          value['fontSize'] <= 199 &&
          const [
            'useBold',
            'useItalic',
            'overrideAssSubtitles',
          ].every((k) => value[k] is bool) &&
          const [
            'textColorA',
            'textColorR',
            'textColorG',
            'textColorB',
            'borderColorA',
            'borderColorR',
            'borderColorG',
            'borderColorB',
            'backgroundColorA',
            'backgroundColorR',
            'backgroundColorG',
            'backgroundColorB',
          ].every((k) => value[k] is int && value[k] >= 0 && value[k] <= 255);
    default:
      return false;
  }
}

void applyLiveSyncExtendedSettingGlitch(Settings s, String key, dynamic value) {
  switch (key) {
    case 'appearance.tvHomeStyle':
      s.tvHomeStyle = value == 'auto' ? null : value as bool;
    case 'player.tvPlayerStyle':
      s.tvPlayerStyle = value as bool;
    case 'appearance.dateFormat':
      s.dateFormat = value as String;
    case 'appearance.relativeTimesTamps':
      s.relativeTimesTamps = value as int;
    case 'appearance.flexSchemeColorIndex':
      s.flexSchemeColorIndex = value as int;
    case 'appearance.flexColorSchemeBlendLevel':
      s.flexColorSchemeBlendLevel = (value as num).toDouble();
    case 'appearance.appFontFamily':
      break;
    case 'appearance.pureBlackDarkMode':
      s.pureBlackDarkMode = value as bool;
    case 'appearance.useFloatingNavigationBar':
      s.useFloatingNavigationBar = value as bool;
    case 'appearance.themeIsDark':
      s.themeIsDark = value as bool;
    case 'appearance.followSystemTheme':
      s.followSystemTheme = value as bool;
    case 'appearance.appUiScale':
      s.appUiScale = (value as num).toDouble();
    case 'reader.defaultReaderMode':
      s.defaultReaderMode = ReaderMode.values[value as int];
    case 'reader.animatePageTransitions':
      s.animatePageTransitions = value as bool;
    case 'reader.doubleTapAnimationSpeed':
      s.doubleTapAnimationSpeed = value as int;
    case 'reader.cropBorders':
      s.cropBorders = value as bool;
    case 'reader.scaleType':
      s.scaleType = ScaleType.values[value as int];
    case 'reader.pagePreloadAmount':
      s.pagePreloadAmount = value as int;
    case 'reader.backgroundColor':
      s.backgroundColor = BackgroundColor.values[value as int];
    case 'reader.usePageTapZones':
      s.usePageTapZones = value as bool;
    case 'reader.fullScreenReader':
      s.fullScreenReader = value as bool;
    case 'appearance.navigationOrder':
      s.navigationOrder = (value as List).cast<String>();
    case 'appearance.hideItems':
      s.hideItems = (value as List).cast<String>();
    case 'appearance.mergeLibraryNavMobile':
      s.mergeLibraryNavMobile = value as bool;
    case 'novel_reader.novelFontSize':
      s.novelFontSize = value as int;
    case 'novel_reader.novelTextAlign':
      s.novelTextAlign = NovelTextAlign.values[value as int];
    case 'novel_reader.novelReaderTheme':
      s.novelReaderTheme = value as String;
    case 'novel_reader.novelReaderTextColor':
      s.novelReaderTextColor = value as String;
    case 'novel_reader.novelReaderPadding':
      s.novelReaderPadding = value as int;
    case 'novel_reader.novelReaderLineHeight':
      s.novelReaderLineHeight = (value as num).toDouble();
    case 'novel_reader.novelFontFamily':
      s.novelFontFamily = value == '' ? null : value as String;
    case 'novel_reader.novelShowScrollPercentage':
      s.novelShowScrollPercentage = value as bool;
    case 'novel_reader.novelRemoveExtraParagraphSpacing':
      s.novelRemoveExtraParagraphSpacing = value as bool;
    case 'novel_reader.novelTapToScroll':
      s.novelTapToScroll = value as bool;
    case 'reader.showPagesNumber':
      s.showPagesNumber = value as bool;
    case 'reader.keepScreenOnReader':
      s.keepScreenOnReader = value as bool;
    case 'reader.webtoonSidePadding':
      s.webtoonSidePadding = value as int;
    case 'reader.showPageGaps':
      s.showPageGaps = value as bool;
    case 'reader.autoReadDuplicateChapters':
      s.autoReadDuplicateChapters = value as bool;
    case 'reader.invertColors':
      s.invertColors = value as bool;
    case 'reader.grayscale':
      s.grayscale = value as bool;
    case 'reader.readerBrightness':
      s.readerBrightness = (value as num).toDouble();
    case 'reader.readerContrast':
      s.readerContrast = (value as num).toDouble();
    case 'reader.readerSaturation':
      s.readerSaturation = (value as num).toDouble();
    case 'reader.readerNavigationLayout':
      s.readerNavigationLayout = value as int;
    case 'novel_reader.ttsSpeechRate':
      s.ttsSpeechRate = (value as num).toDouble();
    case 'novel_reader.ttsPitch':
      s.ttsPitch = (value as num).toDouble();
    case 'novel_reader.ttsLanguage':
      s.ttsLanguage = value == '' ? null : value as String;
    case 'reader.splitWidePages':
      s.splitWidePages = value as bool;
    case 'reader.dualPageInvert':
      s.dualPageInvert = value as bool;
    case 'reader.dualPageRotateToFit':
      s.dualPageRotateToFit = value as bool;
    case 'reader.dualPageRotateToFitInvert':
      s.dualPageRotateToFitInvert = value as bool;
    case 'reader.doublePageSingleFirstPage':
      s.doublePageSingleFirstPage = value as bool;
    case 'reader.doublePageAuto':
      s.doublePageAuto = value as bool;
    case 'reader.landscapeZoom':
      s.landscapeZoom = value as bool;
    case 'reader.zoomStartPosition':
      s.zoomStartPosition = value as int;
    case 'reader.navigateToPan':
      s.navigateToPan = value as bool;
    case 'reader.tappingInversion':
      s.tappingInversion = value as int;
    case 'reader.flashOnPageChange':
      s.flashOnPageChange = value as bool;
    case 'reader.flashDuration':
      s.flashDuration = value as int;
    case 'reader.flashInterval':
      s.flashInterval = value as int;
    case 'reader.flashColor':
      s.flashColor = value as int;
    case 'reader.showNavigationOverlayOnStart':
      s.showNavigationOverlayOnStart = value as bool;
    case 'reader.webtoonDisableZoomOut':
      s.webtoonDisableZoomOut = value as bool;
    case 'reader.webtoonDoubleTapZoomEnabled':
      s.webtoonDoubleTapZoomEnabled = value as bool;
    case 'reader.readerHideThreshold':
      s.readerHideThreshold = value as int;
    case 'reader.chapterSwipeStartAction':
      s.chapterSwipeStartAction = value as int;
    case 'reader.chapterSwipeEndAction':
      s.chapterSwipeEndAction = value as int;
    case 'player.audioPreferredLanguages':
      s.audioPreferredLanguages = value as String;
    case 'player.enableAudioPitchCorrection':
      s.enableAudioPitchCorrection = value as bool;
    case 'player.audioChannels':
      s.audioChannels = AudioChannel.values[value as int];
    case 'player.volumeBoostCap':
      s.volumeBoostCap = value as int;
    case 'player.defaultSubtitleLang':
      s.defaultSubtitleLang = L10nLocale.fromJson(
        Map<String, dynamic>.from(value as Map),
      );
    case 'player.markEpisodeAsSeenType':
      s.markEpisodeAsSeenType = value as int;
    case 'player.defaultSkipIntroLength':
      s.defaultSkipIntroLength = value as int;
    case 'player.defaultDoubleTapToSkipLength':
      s.defaultDoubleTapToSkipLength = value as int;
    case 'player.defaultPlayBackSpeed':
      s.defaultPlayBackSpeed = (value as num).toDouble();
    case 'player.fullScreenPlayer':
      s.fullScreenPlayer = value as bool;
    case 'player.enableAniSkip':
      s.enableAniSkip = value as bool;
    case 'player.enableAutoSkip':
      s.enableAutoSkip = value as bool;
    case 'player.aniSkipTimeoutLength':
      s.aniSkipTimeoutLength = value as int;
    case 'player.useLibass':
      s.useLibass = value as bool;
    case 'player.forceLandscapePlayer':
      s.forceLandscapePlayer = value as bool;
    case 'player.hwdecMode':
      s.hwdecMode = value as String;
    case 'player.enableHardwareAcceleration':
      s.enableHardwareAcceleration = value == 'auto' ? null : value as bool;
    case 'player.debandingType':
      s.debandingType = DebandingType.values[value as int];
    case 'player.enableGpuNext':
      s.enableGpuNext = value as bool;
    case 'player.useYUV420P':
      s.useYUV420P = value as bool;
    case 'appearance.locale':
      s.locale = L10nLocale.fromJson(Map<String, dynamic>.from(value as Map));
    case 'player.playerSubtitleSettings':
      s.playerSubtitleSettings = PlayerSubtitleSettings.fromJson(
        Map<String, dynamic>.from(value as Map),
      );
  }
}

void refreshLiveSyncExtendedSettingGlitch(Ref ref, String key) {
  switch (key) {
    case 'appearance.tvHomeStyle':
      ref.invalidate(tvHomeStyleProvider);
    case 'player.tvPlayerStyle':
      ref.invalidate(tvPlayerStyleProvider);
    case 'appearance.dateFormat':
      ref.invalidate(dateFormatStateProvider);
    case 'appearance.relativeTimesTamps':
      ref.invalidate(relativeTimesTampsStateProvider);
    case 'appearance.flexSchemeColorIndex':
      ref.invalidate(flexSchemeColorStateProvider);
    case 'appearance.flexColorSchemeBlendLevel':
      ref.invalidate(blendLevelStateProvider);
    case 'appearance.appFontFamily':
      break;
    case 'appearance.pureBlackDarkMode':
      ref.invalidate(pureBlackDarkModeStateProvider);
    case 'appearance.useFloatingNavigationBar':
      ref.invalidate(floatingNavigationBarStateProvider);
    case 'appearance.themeIsDark':
      ref.invalidate(themeModeStateProvider);
      ref.invalidate(flexSchemeColorStateProvider);
    case 'appearance.followSystemTheme':
      ref.invalidate(followSystemThemeStateProvider);
    case 'appearance.appUiScale':
      ref.invalidate(appUiScaleStateProvider);
    case 'reader.defaultReaderMode':
      ref.invalidate(defaultReadingModeStateProvider);
    case 'reader.animatePageTransitions':
      ref.invalidate(animatePageTransitionsStateProvider);
    case 'reader.doubleTapAnimationSpeed':
      ref.invalidate(doubleTapAnimationSpeedStateProvider);
    case 'reader.cropBorders':
      ref.invalidate(cropBordersStateProvider);
    case 'reader.scaleType':
      ref.invalidate(scaleTypeStateProvider);
    case 'reader.pagePreloadAmount':
      ref.invalidate(pagePreloadAmountStateProvider);
    case 'reader.backgroundColor':
      ref.invalidate(backgroundColorStateProvider);
    case 'reader.usePageTapZones':
      ref.invalidate(usePageTapZonesStateProvider);
    case 'reader.fullScreenReader':
      ref.invalidate(fullScreenReaderStateProvider);
    case 'appearance.navigationOrder':
      ref.invalidate(navigationOrderStateProvider);
    case 'appearance.hideItems':
      ref.invalidate(hideItemsStateProvider);
    case 'appearance.mergeLibraryNavMobile':
      ref.invalidate(mergeLibraryNavMobileStateProvider);
    case 'novel_reader.novelFontSize':
      ref.invalidate(novelFontSizeStateProvider);
    case 'novel_reader.novelTextAlign':
      ref.invalidate(novelTextAlignStateProvider);
    case 'novel_reader.novelReaderTheme':
      ref.invalidate(novelReaderThemeStateProvider);
    case 'novel_reader.novelReaderTextColor':
      ref.invalidate(novelReaderTextColorStateProvider);
    case 'novel_reader.novelReaderPadding':
      ref.invalidate(novelReaderPaddingStateProvider);
    case 'novel_reader.novelReaderLineHeight':
      ref.invalidate(novelReaderLineHeightStateProvider);
    case 'novel_reader.novelFontFamily':
      ref.invalidate(novelFontFamilyStateProvider);
    case 'novel_reader.novelShowScrollPercentage':
      ref.invalidate(novelShowScrollPercentageStateProvider);
    case 'novel_reader.novelRemoveExtraParagraphSpacing':
      ref.invalidate(novelRemoveExtraParagraphSpacingStateProvider);
    case 'novel_reader.novelTapToScroll':
      ref.invalidate(novelTapToScrollStateProvider);
    case 'reader.showPagesNumber':
      ref.invalidate(showPagesNumberStateProvider);
    case 'reader.keepScreenOnReader':
      ref.invalidate(keepScreenOnReaderStateProvider);
    case 'reader.webtoonSidePadding':
      ref.invalidate(webtoonSidePaddingStateProvider);
    case 'reader.showPageGaps':
      ref.invalidate(showPageGapsStateProvider);
    case 'reader.autoReadDuplicateChapters':
      ref.invalidate(autoReadDuplicateChaptersStateProvider);
    case 'reader.invertColors':
      ref.invalidate(invertColorsStateProvider);
    case 'reader.grayscale':
      ref.invalidate(grayscaleStateProvider);
    case 'reader.readerBrightness':
      ref.invalidate(readerBrightnessStateProvider);
    case 'reader.readerContrast':
      ref.invalidate(readerContrastStateProvider);
    case 'reader.readerSaturation':
      ref.invalidate(readerSaturationStateProvider);
    case 'reader.readerNavigationLayout':
      ref.invalidate(readerNavigationLayoutStateProvider);
    case 'novel_reader.ttsSpeechRate':
      ref.invalidate(ttsSpeechRateStateProvider);
    case 'novel_reader.ttsPitch':
      ref.invalidate(ttsPitchStateProvider);
    case 'novel_reader.ttsLanguage':
      ref.invalidate(ttsLanguageStateProvider);
    case 'reader.splitWidePages':
      ref.invalidate(splitWidePagesStateProvider);
    case 'reader.dualPageInvert':
      ref.invalidate(dualPageInvertStateProvider);
    case 'reader.dualPageRotateToFit':
      ref.invalidate(dualPageRotateToFitStateProvider);
    case 'reader.dualPageRotateToFitInvert':
      ref.invalidate(dualPageRotateToFitInvertStateProvider);
    case 'reader.doublePageSingleFirstPage':
      ref.invalidate(doublePageSingleFirstPageStateProvider);
    case 'reader.doublePageAuto':
      ref.invalidate(doublePageAutoStateProvider);
    case 'reader.landscapeZoom':
      ref.invalidate(landscapeZoomStateProvider);
    case 'reader.zoomStartPosition':
      ref.invalidate(zoomStartPositionStateProvider);
    case 'reader.navigateToPan':
      ref.invalidate(navigateToPanStateProvider);
    case 'reader.tappingInversion':
      ref.invalidate(tappingInversionStateProvider);
    case 'reader.flashOnPageChange':
      ref.invalidate(flashOnPageChangeStateProvider);
    case 'reader.flashDuration':
      ref.invalidate(flashDurationStateProvider);
    case 'reader.flashInterval':
      ref.invalidate(flashIntervalStateProvider);
    case 'reader.flashColor':
      ref.invalidate(flashColorStateProvider);
    case 'reader.showNavigationOverlayOnStart':
      ref.invalidate(showNavigationOverlayOnStartStateProvider);
    case 'reader.webtoonDisableZoomOut':
      ref.invalidate(webtoonDisableZoomOutStateProvider);
    case 'reader.webtoonDoubleTapZoomEnabled':
      ref.invalidate(webtoonDoubleTapZoomEnabledStateProvider);
    case 'reader.readerHideThreshold':
      ref.invalidate(readerHideThresholdStateProvider);
    case 'reader.chapterSwipeStartAction':
      ref.invalidate(chapterSwipeStartActionStateProvider);
    case 'reader.chapterSwipeEndAction':
      ref.invalidate(chapterSwipeEndActionStateProvider);
    case 'player.audioPreferredLanguages':
      ref.invalidate(audioPreferredLangStateProvider);
    case 'player.enableAudioPitchCorrection':
      ref.invalidate(enableAudioPitchCorrectionStateProvider);
    case 'player.audioChannels':
      ref.invalidate(audioChannelStateProvider);
    case 'player.volumeBoostCap':
      ref.invalidate(volumeBoostCapStateProvider);
    case 'player.defaultSubtitleLang':
      ref.invalidate(defaultSubtitleLangStateProvider);
    case 'player.markEpisodeAsSeenType':
      ref.invalidate(markEpisodeAsSeenTypeStateProvider);
    case 'player.defaultSkipIntroLength':
      ref.invalidate(defaultSkipIntroLengthStateProvider);
    case 'player.defaultDoubleTapToSkipLength':
      ref.invalidate(defaultDoubleTapToSkipLengthStateProvider);
    case 'player.defaultPlayBackSpeed':
      ref.invalidate(defaultPlayBackSpeedStateProvider);
    case 'player.fullScreenPlayer':
      ref.invalidate(fullScreenPlayerStateProvider);
    case 'player.enableAniSkip':
      ref.invalidate(enableAniSkipStateProvider);
    case 'player.enableAutoSkip':
      ref.invalidate(enableAutoSkipStateProvider);
    case 'player.aniSkipTimeoutLength':
      ref.invalidate(aniSkipTimeoutLengthStateProvider);
    case 'player.useLibass':
      ref.invalidate(useLibassStateProvider);
    case 'player.forceLandscapePlayer':
      ref.invalidate(forceLandscapePlayerStateProvider);
    case 'player.hwdecMode':
      ref.invalidate(hwdecModeStateProvider);
    case 'player.enableHardwareAcceleration':
      ref.invalidate(enableHardwareAccelStateProvider);
    case 'player.debandingType':
      ref.invalidate(debandingStateProvider);
    case 'player.enableGpuNext':
      ref.invalidate(useGpuNextStateProvider);
    case 'player.useYUV420P':
      ref.invalidate(useYUV420PStateProvider);
    case 'appearance.locale':
      ref.invalidate(l10nLocaleStateProvider);
    case 'player.playerSubtitleSettings':
      ref.invalidate(subtitleSettingsStateProvider);
  }
}

bool _routes(dynamic value) =>
    value is List &&
    value.length <= 8 &&
    value.toSet().length == value.length &&
    value.every(
      (v) => const {
        '/MangaLibrary',
        '/AnimeLibrary',
        '/NovelLibrary',
        '/updates',
        '/history',
        '/browse',
        '/more',
        '/trackerLibrary',
      }.contains(v),
    );
