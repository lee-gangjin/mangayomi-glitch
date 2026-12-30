import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:mangayomi/glitch/services/atomic_json_glitch.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:path_provider/path_provider.dart';

class NovelDefaultsConfigGlitch {
  const NovelDefaultsConfigGlitch({
    this.ltrByDefault = false,
    this.navigationLayout = 0,
    this.tappingInversion = 0,
    this.showNavigationOverlayOnStart = false,
    this.skipChapterPage = false,
    this.paragraphSpacing = 8,
    this.ttsAutoNext = false,
    this.ttsNextDelaySeconds = 0,
    this.ttsBackground = false,
  });

  final bool ltrByDefault;
  final int navigationLayout;
  final int tappingInversion;
  final bool showNavigationOverlayOnStart;
  final bool skipChapterPage;
  final int paragraphSpacing;
  final bool ttsAutoNext;
  final int ttsNextDelaySeconds;
  final bool ttsBackground;

  static const defaults = NovelDefaultsConfigGlitch();

  factory NovelDefaultsConfigGlitch.fromJson(Map<String, dynamic> json) =>
      NovelDefaultsConfigGlitch(
        ttsBackground: json['tts_background'] == true,
        ttsAutoNext: json["tts_auto_next"] == true,
        ttsNextDelaySeconds: switch (json["tts_next_delay_seconds"]) {
          int value when value >= 0 && value <= 10 => value,
          _ => 0,
        },
        ltrByDefault: json['ltr_by_default'] == true,
        showNavigationOverlayOnStart:
            json['show_navigation_overlay_on_start'] == true,
        skipChapterPage: json['skip_chapter_page'] == true,
        navigationLayout: switch (json['navigation_layout']) {
          int value when value >= 0 && value <= 6 && value != 5 => value,
          _ => 0,
        },
        tappingInversion: switch (json['tapping_inversion']) {
          int value when value >= 0 && value <= 3 => value,
          _ => 0,
        },
        paragraphSpacing: switch (json['paragraph_spacing']) {
          int value when value >= 0 && value <= 40 => value,
          _ => 8,
        },
      );

  Map<String, dynamic> toJson() => {
    'ltr_by_default': ltrByDefault,
    'navigation_layout': navigationLayout,
    'tapping_inversion': tappingInversion,
    'show_navigation_overlay_on_start': showNavigationOverlayOnStart,
    'skip_chapter_page': skipChapterPage,
    'paragraph_spacing': paragraphSpacing,
    'tts_auto_next': ttsAutoNext,
    'tts_next_delay_seconds': ttsNextDelaySeconds,
    'tts_background': ttsBackground,
  };

  NovelDefaultsConfigGlitch copyWith({
    bool? ltrByDefault,
    int? navigationLayout,
    int? tappingInversion,
    bool? showNavigationOverlayOnStart,
    bool? skipChapterPage,
    int? paragraphSpacing,
    bool? ttsAutoNext,
    int? ttsNextDelaySeconds,
    bool? ttsBackground,
  }) => NovelDefaultsConfigGlitch(
    ltrByDefault: ltrByDefault ?? this.ltrByDefault,
    navigationLayout: navigationLayout ?? this.navigationLayout,
    tappingInversion: tappingInversion ?? this.tappingInversion,
    showNavigationOverlayOnStart:
        showNavigationOverlayOnStart ?? this.showNavigationOverlayOnStart,
    skipChapterPage: skipChapterPage ?? this.skipChapterPage,
    paragraphSpacing: paragraphSpacing ?? this.paragraphSpacing,
    ttsAutoNext: ttsAutoNext ?? this.ttsAutoNext,
    ttsNextDelaySeconds: ttsNextDelaySeconds ?? this.ttsNextDelaySeconds,
    ttsBackground: ttsBackground ?? this.ttsBackground,
  );

  ReaderMode get readerMode =>
      ltrByDefault ? ReaderMode.ltr : ReaderMode.verticalContinuous;

  @override
  bool operator ==(Object other) =>
      other is NovelDefaultsConfigGlitch &&
      other.ltrByDefault == ltrByDefault &&
      other.navigationLayout == navigationLayout &&
      other.tappingInversion == tappingInversion &&
      other.showNavigationOverlayOnStart == showNavigationOverlayOnStart &&
      other.skipChapterPage == skipChapterPage &&
      other.paragraphSpacing == paragraphSpacing &&
      other.ttsAutoNext == ttsAutoNext &&
      other.ttsNextDelaySeconds == ttsNextDelaySeconds &&
      other.ttsBackground == ttsBackground;

  @override
  int get hashCode => Object.hash(
    ltrByDefault,
    navigationLayout,
    tappingInversion,
    showNavigationOverlayOnStart,
    skipChapterPage,
    paragraphSpacing,
    ttsAutoNext,
    ttsNextDelaySeconds,
    ttsBackground,
  );
}

class NovelDefaultsStoreGlitch {
  NovelDefaultsStoreGlitch(this.directory, {this.legacyCompact});

  factory NovelDefaultsStoreGlitch.app() => NovelDefaultsStoreGlitch(
    getApplicationSupportDirectory,
    legacyCompact: () =>
        settingsRepository.currentOrNull?.novelRemoveExtraParagraphSpacing ??
        false,
  );

  final bool Function()? legacyCompact;
  bool _hasSpacing = false;

  final Future<Directory> Function() directory;
  static const fileName = 'glitch_novel_defaults.json';

  Future<File> _file() async =>
      File('${(await directory()).path}${Platform.pathSeparator}$fileName');

  Future<NovelDefaultsConfigGlitch> load() async {
    try {
      final file = await _file();
      final json = await file.exists()
          ? jsonDecode(await file.readAsString()) as Map<String, dynamic>
          : <String, dynamic>{};
      _hasSpacing = json['paragraph_spacing'] is int;
      if (!_hasSpacing && legacyCompact?.call() == true) {
        json['paragraph_spacing'] = 4;
      }
      return NovelDefaultsConfigGlitch.fromJson(json);
    } catch (e) {
      AppLogger.log(
        'Novel defaults: could not read config, using defaults: $e',
        logLevel: LogLevel.warning,
      );
      return NovelDefaultsConfigGlitch.defaults;
    }
  }

  Future<void> save(NovelDefaultsConfigGlitch config) async {
    final file = await _file();
    await writeJsonFileGlitch(file, config.toJson());
    _hasSpacing = true;
  }
}

class NovelDefaultsGlitch {
  NovelDefaultsGlitch._();

  static NovelDefaultsConfigGlitch current = NovelDefaultsConfigGlitch.defaults;
  static Future<void>? _loading;

  static Future<void> load([NovelDefaultsStoreGlitch? store]) =>
      _loading ??= (store ?? NovelDefaultsStoreGlitch.app()).load().then(
        (config) => current = config,
      );
}

ReaderMode novelDefaultReaderModeGlitch() =>
    NovelDefaultsGlitch.current.readerMode;

class NovelDefaultsNotifierGlitch extends Notifier<NovelDefaultsConfigGlitch> {
  NovelDefaultsNotifierGlitch([NovelDefaultsStoreGlitch? store])
    : _store = store ?? NovelDefaultsStoreGlitch.app();

  final NovelDefaultsStoreGlitch _store;
  Future<void>? _loaded;
  final _writes = DbWriteQueue();

  @override
  NovelDefaultsConfigGlitch build() {
    _loaded = _store.load().then((config) {
      NovelDefaultsGlitch.current = config;
      if (ref.mounted) state = config;
    });
    return NovelDefaultsGlitch.current;
  }

  Future<void> get ready => _loaded ?? Future.value();

  Future<void> setLtrByDefault(bool value) =>
      _update((current) => current.copyWith(ltrByDefault: value));

  Future<void> setShowNavigationOverlayOnStart(bool value) => _update(
    (current) => current.copyWith(showNavigationOverlayOnStart: value),
  );

  Future<void> setSkipChapterPage(bool value) =>
      _update((current) => current.copyWith(skipChapterPage: value));

  Future<void> setNavigationLayout(int value) {
    RangeError.checkValueInInterval(value, 0, 6, 'navigationLayout');
    if (value == 5) throw ArgumentError.value(value, 'navigationLayout');
    return _update((current) => current.copyWith(navigationLayout: value));
  }

  Future<void> setTappingInversion(int value) {
    RangeError.checkValueInInterval(value, 0, 3, 'tappingInversion');
    return _update((current) => current.copyWith(tappingInversion: value));
  }

  Future<void> applyParagraphSpacing(int? spacing, bool? compact) async {
    if (spacing == null && compact == null) return;
    await ready;
    if (!ref.mounted) return;
    if (spacing != null) {
      if (!_store._hasSpacing || state.paragraphSpacing != spacing) {
        await setParagraphSpacing(spacing);
      }
    } else if (compact != null && !_store._hasSpacing) {
      NovelDefaultsGlitch.current = state = state.copyWith(
        paragraphSpacing: compact ? 4 : 8,
      );
    }
  }

  Future<void> setParagraphSpacing(int value) {
    RangeError.checkValueInInterval(value, 0, 40, 'paragraphSpacing');
    return _update((current) => current.copyWith(paragraphSpacing: value));
  }

  Future<void> setTtsAutoNext(bool value) =>
      _update((current) => current.copyWith(ttsAutoNext: value));

  Future<void> setTtsBackground(bool value) =>
      _update((current) => current.copyWith(ttsBackground: value));

  Future<void> setTtsNextDelaySeconds(int value) {
    RangeError.checkValueInInterval(value, 0, 10, 'ttsNextDelaySeconds');
    return _update((current) => current.copyWith(ttsNextDelaySeconds: value));
  }

  Future<void> _update(
    NovelDefaultsConfigGlitch Function(NovelDefaultsConfigGlitch) change,
  ) async {
    final result = _writes.run(() async {
      await ready;
      final config = change(state);
      await _store.save(config);
      NovelDefaultsGlitch.current = config;
      if (ref.mounted) state = config;
    });
    await result;
  }
}

final novelDefaultsGlitchProvider =
    NotifierProvider<NovelDefaultsNotifierGlitch, NovelDefaultsConfigGlitch>(
      NovelDefaultsNotifierGlitch.new,
    );
