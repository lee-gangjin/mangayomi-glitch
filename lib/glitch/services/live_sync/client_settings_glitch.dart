import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:mangayomi/glitch/providers/back_dead_zone_glitch.dart';
import 'package:mangayomi/glitch/providers/chrome_options_glitch.dart';
import 'package:mangayomi/glitch/providers/download_ahead_glitch.dart';
import 'package:mangayomi/glitch/providers/page_curl_glitch.dart';
import 'package:mangayomi/glitch/providers/seek_hide_glitch.dart';
import 'package:mangayomi/glitch/providers/skip_chapter_page_glitch.dart';
import 'package:mangayomi/glitch/providers/unfolded_margin_glitch.dart';
import 'package:mangayomi/glitch/services/novel_defaults_glitch.dart';
import 'package:mangayomi/glitch/services/page_turn_glitch.dart';

class LiveSyncClientSettingGlitch {
  const LiveSyncClientSettingGlitch(
    this.group,
    this.fallback,
    this.valid,
    this.provider,
    this.ready,
    this.read,
    this.write,
  );

  final String group;
  final Object fallback;
  final bool Function(Object? value) valid;
  final ProviderListenable<Object?> provider;
  final Future<void> Function(Ref ref) ready;
  final Object? Function(Ref ref) read;
  final Future<void> Function(Ref ref, Object value) write;
}

bool _bool(Object? value) => value is bool;

bool Function(Object? value) _int(int min, int max) =>
    (value) => value is int && value >= min && value <= max;

LiveSyncClientSettingGlitch _file<N extends AsyncNotifier<T>, T extends Object>(
  String group,
  T fallback,
  bool Function(Object? value) valid,
  AsyncNotifierProvider<N, T> provider,
  Future<void> Function(N notifier, T value) write,
) => LiveSyncClientSettingGlitch(
  group,
  fallback,
  valid,
  provider,
  (ref) => ref.read(provider.future),
  (ref) => ref.read(provider).value,
  (ref, value) => write(ref.read(provider.notifier), value as T),
);

LiveSyncClientSettingGlitch _novel<T extends Object>(
  T fallback,
  bool Function(Object? value) valid,
  T Function(NovelDefaultsConfigGlitch config) read,
  Future<void> Function(NovelDefaultsNotifierGlitch notifier, T value) write,
) => LiveSyncClientSettingGlitch(
  'novel_reader_settings',
  fallback,
  valid,
  novelDefaultsGlitchProvider,
  (ref) => ref.read(novelDefaultsGlitchProvider.notifier).ready,
  (ref) => read(ref.read(novelDefaultsGlitchProvider)),
  (ref, value) =>
      write(ref.read(novelDefaultsGlitchProvider.notifier), value as T),
);

final liveSyncClientSettingsGlitch = <String, LiveSyncClientSettingGlitch>{
  'client.reader_back_dead_zone': _file(
    'reader_keys',
    BackDeadZoneGlitch.fallback,
    BackDeadZoneGlitch.valid,
    backDeadZoneProviderGlitch,
    (notifier, value) => notifier.set(value),
  ),
  'client.reader_page_curl': _file(
    'reader_keys',
    false,
    _bool,
    pageCurlProviderGlitch,
    (notifier, value) => notifier.set(value),
  ),
  'client.reader_adaptive_ground': _file(
    'reader_keys',
    false,
    _bool,
    chromeOptionProviderGlitch(ChromeOptionGlitch.adaptiveGround),
    (notifier, value) => notifier.set(value),
  ),
  'client.reader_skip_chapter_page': _file(
    'reader_keys',
    false,
    _bool,
    skipChapterPageProviderGlitch,
    (notifier, value) => notifier.set(value),
  ),
  'client.reader_unfolded_margin': _file(
    'reader_keys',
    0,
    _int(0, UnfoldedMarginNotifierGlitch.max),
    unfoldedMarginProviderGlitch,
    (notifier, value) => notifier.set(value),
  ),
  'client.player_seek_hide': _file(
    'video_enhance',
    false,
    _bool,
    seekHideProviderGlitch,
    (notifier, value) => notifier.set(value),
  ),
  'client.download_ahead_novel': _file(
    'download_settings',
    0,
    _int(0, DownloadAheadGlitch.max),
    novelDownloadAheadProviderGlitch,
    (notifier, value) => notifier.set(value),
  ),
  'client.download_ahead_anime': _file(
    'download_settings',
    0,
    _int(0, DownloadAheadGlitch.max),
    animeDownloadAheadProviderGlitch,
    (notifier, value) => notifier.set(value),
  ),
  'client.novel_skip_ltr_animation': LiveSyncClientSettingGlitch(
    'novel_reader_settings',
    false,
    _bool,
    pageTurnGlitchProvider,
    (ref) => ref.read(pageTurnGlitchProvider.notifier).ready,
    (ref) => ref.read(pageTurnGlitchProvider),
    (ref, value) =>
        ref.read(pageTurnGlitchProvider.notifier).setSkipLtr(value as bool),
  ),
  'client.novel_navigation_layout': _novel<int>(
    0,
    (value) => _int(0, 6)(value) && value != 5,
    (config) => config.navigationLayout,
    (notifier, value) => notifier.setNavigationLayout(value),
  ),
  'client.novel_tapping_inversion': _novel<int>(
    0,
    _int(0, 3),
    (config) => config.tappingInversion,
    (notifier, value) => notifier.setTappingInversion(value),
  ),
  'client.novel_show_navigation_overlay_on_start': _novel<bool>(
    false,
    _bool,
    (config) => config.showNavigationOverlayOnStart,
    (notifier, value) => notifier.setShowNavigationOverlayOnStart(value),
  ),
  'client.novel_skip_chapter_page': _novel<bool>(
    false,
    _bool,
    (config) => config.skipChapterPage,
    (notifier, value) => notifier.setSkipChapterPage(value),
  ),
  'client.novel_tts_background': _novel<bool>(
    false,
    _bool,
    (config) => config.ttsBackground,
    (notifier, value) => notifier.setTtsBackground(value),
  ),
};

bool liveSyncClientSettingNewGlitch(
  String key,
  Object value,
  Map<String, dynamic> known,
  String Function(String key) group,
) {
  final setting = liveSyncClientSettingsGlitch[key]!;
  return value == setting.fallback &&
      !known.containsKey(key) &&
      known.keys.any((other) => group(other) == setting.group);
}
