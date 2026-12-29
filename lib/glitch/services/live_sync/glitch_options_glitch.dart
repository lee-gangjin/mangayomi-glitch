import 'package:mangayomi/glitch/services/extension_reading_glitch.dart';
import 'package:mangayomi/models/settings.dart';

import 'dart:convert';

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:mangayomi/glitch/providers/video_enhance_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/account_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/codec_glitch.dart';
import 'package:mangayomi/glitch/services/novel_defaults_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/upscale_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/upscale_limit_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/upscale_options_glitch.dart';
import 'package:mangayomi/glitch/services/wireguard/exit_route_glitch.dart';
import 'package:mangayomi/glitch/services/wireguard/exit_store_glitch.dart';

const liveSyncGlitchOptionKeysGlitch = {
  'upscale_options',
  'download_upscale',
  'video_enhance',
  'client.video_enhance',
  'novel_defaults',
  'extension_reading',
  'extension_upscale',
  'extension_exit',
};

List<ProviderListenable<Object?>> liveSyncGlitchOptionProvidersGlitch() => [
  for (final option in VideoEnhanceGlitch.values)
    videoEnhanceProviderGlitch(option),
  novelDefaultsGlitchProvider,
  extensionReadingGlitchProvider,
  sourceExitGlitchProvider,
];

Future<void> liveSyncGlitchOptionsReadyGlitch(Ref ref) => Future.wait<void>(
  [
    for (final option in VideoEnhanceGlitch.values)
      ref.read(videoEnhanceProviderGlitch(option).future),
    ref.read(novelDefaultsGlitchProvider.notifier).ready,
    ref.read(sourceExitGlitchProvider.future),
  ].map((f) => f.then<void>((_) {}, onError: (Object _) {})),
).then((_) {});

Map<String, dynamic> liveSyncGlitchOptionsGlitch(Ref ref) => {
  if (ref.read(liveSyncAccountProviderGlitch.notifier).supportsClientSettings)
    'client.video_enhance': {
      for (final option in VideoEnhanceGlitch.values)
        option.name:
            ref.read(videoEnhanceProviderGlitch(option)).asData?.value ?? false,
    },
  'novel_defaults': {
    'ltr_by_default': ref.read(novelDefaultsGlitchProvider).ltrByDefault,
  },
  'extension_reading': {
    for (final entry in ref.read(extensionReadingGlitchProvider).entries)
      '${entry.key}': entry.value.name,
  },
  if (ref.read(liveSyncAccountProviderGlitch.notifier).supportsExtensionExit &&
      ref.read(sourceExitGlitchProvider).hasValue &&
      !ref.read(sourceExitGlitchProvider).isLoading)
    'extension_exit': {
      for (final e in ref.read(sourceExitGlitchProvider).requireValue.entries)
        '${e.key}': e.value,
    },
};

bool validLiveSyncGlitchOptionGlitch(String key, dynamic value) {
  bool integer(dynamic n, int min, int max) => n is int && n >= min && n <= max;
  bool named(dynamic v, List<Enum> values) =>
      v is String && values.any((e) => e.name == v);
  switch (key) {
    case 'upscale_options':
      return value is Map &&
          value.length ==
              2 +
                  (value.containsKey('fit_resize') ? 1 : 0) +
                  UpscaleOptionGlitch.values.length +
                  (value.containsKey('neural_engine') ? 1 : 0) &&
          (!value.containsKey('neural_engine') ||
              value['neural_engine'] is bool) &&
          (!value.containsKey('fit_resize') || value['fit_resize'] is bool) &&
          integer(value['prefetch'], 0, 10) &&
          integer(
            value['max_pixels'],
            upscaleMaxPixelsMinGlitch,
            upscaleMaxPixelsMaxGlitch,
          ) &&
          UpscaleOptionGlitch.values.every((o) => value[o.name] is bool);
    case 'download_upscale':
      return named(value, MangaUpscaleModeGlitch.values);
    case 'client.video_enhance':
      return value is Map &&
          value.length == VideoEnhanceGlitch.values.length &&
          VideoEnhanceGlitch.values.every((o) => value[o.name] is bool);
    case 'video_enhance':
      return value is Map &&
          value.length == 2 + VideoEnhanceGlitch.values.length &&
          named(value['interpolation'], VideoInterpolationModeGlitch.values) &&
          named(value['upscale'], VideoUpscaleModeGlitch.values) &&
          VideoEnhanceGlitch.values.every((o) => value[o.name] is bool);
    case 'extension_upscale':
      bool modes(dynamic map, List<Enum> choices) =>
          map is Map &&
          map.length <= 1000 &&
          map.entries.every(
            (e) =>
                e.key is String &&
                int.tryParse(e.key)?.toString() == e.key &&
                named(e.value, choices),
          );
      return value is Map &&
          value.length == 2 &&
          modes(value['manga'], MangaUpscaleModeGlitch.values) &&
          modes(value['video'], VideoUpscaleModeGlitch.values);
    case 'extension_reading':
      return value is Map &&
          value.length <= 1000 &&
          value.entries.every(
            (entry) =>
                entry.key is String &&
                int.tryParse(entry.key)?.toString() == entry.key &&
                named(entry.value, ReaderMode.values),
          );
    case 'extension_exit':
      return value is Map &&
          value.length <= 1000 &&
          value.entries.every((e) {
            final key = e.key, exit = e.value;
            if (key is! String || int.tryParse(key)?.toString() != key) {
              return false;
            }
            if (exit == exitAssistantGlitch) return true;
            if (exit is! String || !exit.startsWith(exitNodePrefixGlitch)) {
              return false;
            }
            final name = exit.substring(exitNodePrefixGlitch.length);
            return name.isNotEmpty &&
                utf8.encode(name).length <= 100 &&
                !RegExp(r'[\x00-\x1f\x7f-\x9f]').hasMatch(name);
          });
    case 'novel_defaults':
      return value is Map &&
          value.length == 1 &&
          value['ltr_by_default'] is bool;
    default:
      return false;
  }
}

Future<void> applyLiveSyncGlitchOptionsGlitch(
  Ref ref,
  dynamic Function(String key) value,
) async {
  final video = value('client.video_enhance') ?? value('video_enhance');
  if (video is Map && video['overlay'] is bool) {
    final enhance = liveSyncMapGlitch(video);
    for (final option in VideoEnhanceGlitch.values) {
      if (ref.read(videoEnhanceProviderGlitch(option)).asData?.value !=
          enhance[option.name]) {
        await ref
            .read(videoEnhanceProviderGlitch(option).notifier)
            .set(enhance[option.name] as bool);
      }
    }
  }
  if (value('extension_reading') case final Map raw) {
    if (validLiveSyncGlitchOptionGlitch('extension_reading', raw)) {
      await ref.read(extensionReadingGlitchProvider.notifier).replaceModes({
        for (final entry in raw.entries)
          int.parse(entry.key as String): ReaderMode.values.byName(
            entry.value as String,
          ),
      });
    }
  }
  if (value('extension_exit') case final Map raw
      when ref
              .read(liveSyncAccountProviderGlitch.notifier)
              .supportsExtensionExit &&
          validLiveSyncGlitchOptionGlitch('extension_exit', raw)) {
    final choices = {
      for (final e in raw.entries)
        int.parse(e.key as String): e.value as String,
    };
    if (!mapEquals(await ref.read(sourceExitGlitchProvider.future), choices)) {
      await ref.read(sourceExitGlitchProvider.notifier).replace(choices);
    }
  }
  if (value('novel_defaults') case final Map raw) {
    final ltr = raw['ltr_by_default'] as bool;
    if (ref.read(novelDefaultsGlitchProvider).ltrByDefault != ltr) {
      await ref.read(novelDefaultsGlitchProvider.notifier).setLtrByDefault(ltr);
    }
  }
}
