import 'dart:math' as math;

import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:shiori/shiori.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/glitch/modules/anime/video_enhance_glitch.dart';
import 'package:mangayomi/glitch/utils/duo_glitch.dart';
import 'package:mangayomi/glitch/utils/toast_glitch.dart';

class VideoEnhanceTileGlitch extends ConsumerWidget {
  const VideoEnhanceTileGlitch(this.option, {super.key});
  final VideoEnhanceGlitch option;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ko = context.koGlitch;
    final setting = ref.watch(videoEnhanceProviderGlitch(option));
    return ShioriSwitchRow(
      title: option.title(ko),
      value: setting.asData?.value ?? false,
      onChanged: !setting.hasValue
          ? null
          : (value) async {
              try {
                await ref
                    .read(videoEnhanceProviderGlitch(option).notifier)
                    .set(value);
              } catch (_) {
                if (context.mounted) toastSaveFailedGlitch(context);
              }
            },
    );
  }
}

class VideoModeTileGlitch<T extends UpscaleChoiceGlitch>
    extends ConsumerWidget {
  const VideoModeTileGlitch({
    super.key,
    required this.provider,
    required this.title,
    required this.choices,
  });
  final AsyncNotifierProvider<VideoModeSettingGlitch<T>, T> provider;
  final String Function(bool ko) title;
  final List<T> choices;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ko = context.koGlitch;
    final setting = ref.watch(provider);
    final saved = setting.asData?.value;
    final current =
        choices.contains(saved) ||
            saved is VideoUpscaleModeGlitch && saved.playerPreset
        ? saved!
        : choices.first;
    return ShioriSettingRow(
      title: title(ko),
      trailing: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width.clamp(0.0, 540.0) * 0.4,
        ),
        child: Text(
          current.title(ko),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      enabled: setting.hasValue,
      onTap: () async {
        final picked = await showShioriChoice<T>(
          context,
          title: title(ko),
          selected: current,
          options: [
            for (final mode in choices) ShioriChoice(mode, mode.title(ko)),
          ],
        );
        if (picked == null || picked == current) return;
        try {
          await ref.read(provider.notifier).set(picked);
        } catch (_) {
          if (context.mounted) toastSaveFailedGlitch(context);
        }
      },
    );
  }
}

String videoProcessingTitleGlitch(BuildContext context) =>
    context.koGlitch ? '영상 처리' : 'Video processing';

class VideoEnhanceSectionGlitch extends StatelessWidget {
  const VideoEnhanceSectionGlitch({
    super.key,
    this.padding,
    this.presets = false,
  });
  final bool presets;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding:
          padding ?? const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
      child: Column(
        children: [
          VideoUpscaleTilesGlitch(inPlayer: true, presets: presets),
          const VideoEnhanceTileGlitch(VideoEnhanceGlitch.overlay),
        ],
      ),
    );
  }
}

class VideoUpscaleTilesGlitch extends ConsumerWidget {
  const VideoUpscaleTilesGlitch({
    super.key,
    this.inPlayer = false,
    this.presets = false,
  });
  final bool presets;
  final bool inPlayer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final interpolation = VideoInterpolationModeGlitch.choices();
    final choices = ref.watch(videoUpscaleChoicesProviderGlitch);
    return Column(
      children: [
        if (interpolation.length > 1)
          VideoModeTileGlitch(
            provider: videoInterpolationModeProviderGlitch,
            title: (ko) => ko ? '프레임 보간' : 'Frame interpolation',
            choices: interpolation,
          ),
        VideoModeTileGlitch(
          provider: videoUpscaleModeProviderGlitch,
          title: (ko) => inPlayer
              ? (ko ? '업스케일' : 'Upscale')
              : (ko ? '기본 업스케일' : 'Default upscale'),
          choices: presets
              ? [...choices, ...VideoUpscaleModeGlitch.presets]
              : choices,
        ),
      ],
    );
  }
}

Rect videoPictureRectGlitch(Size box, Size video, BoxFit fit) {
  if (video.isEmpty || box.isEmpty) return Offset.zero & box;
  final size = applyBoxFit(fit, video, box).destination;
  return Alignment.center
      .inscribe(size, Offset.zero & box)
      .intersect(Offset.zero & box);
}

class VideoStatsOverlayGlitch extends StatelessWidget {
  const VideoStatsOverlayGlitch(
    this.stats, {
    super.key,
    this.fit = BoxFit.contain,
  });
  final ValueListenable<VideoStatsGlitch?> stats;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final ko = context.koGlitch;
    return ValueListenableBuilder<VideoStatsGlitch?>(
      valueListenable: stats,
      builder: (context, value, _) {
        if (value == null) return const SizedBox.shrink();
        final video = Size(value.width.toDouble(), value.height.toDouble());
        if (video.isEmpty) return const SizedBox.shrink();
        final padding = MediaQuery.paddingOf(context);
        final safe = DuoGlitch.current ? padding.copyWith(right: 0) : padding;
        return Positioned.fill(
          child: IgnorePointer(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final box = constraints.biggest;
                final picture = videoPictureRectGlitch(box, video, fit);
                return Align(
                  alignment: Alignment.topRight,
                  child: Padding(
                    padding: EdgeInsets.only(
                      top: math.max(picture.top, safe.top) + ShioriSpace.s8,
                      right:
                          math.max(box.width - picture.right, safe.right) +
                          ShioriSpace.s8,
                    ),
                    child: _label(value.lines(ko).join('\n')),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }

  Widget _label(String text) => DecoratedBox(
    decoration: BoxDecoration(
      color: ShioriScrim.underText,
      // shiori: compact diagnostic HUD must not cover video content
      borderRadius: BorderRadius.circular(4),
    ),
    child: Padding(
      // shiori: compact diagnostic HUD, tighter than the spacing scale
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.white,
          // shiori: compact diagnostic HUD, independent of player controls
          fontSize: 10,
          height: 1.3,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      ),
    ),
  );
}
