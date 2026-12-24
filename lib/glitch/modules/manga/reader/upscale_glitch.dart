import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/glitch/modules/manga/reader/crop_rect_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/decoded_page_cache_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/page_translate_overlay_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_status_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/spread_status_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_options_glitch.dart';

import 'package:mangayomi/glitch/services/download_manager/upscaled_image_glitch.dart';

import 'dart:async';

import 'package:mangayomi/glitch/modules/reader_common/page_curl_glitch.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/modules/manga/reader/subsampling_scale_image_view/subsampling_scale_image_view.dart';
import 'package:mangayomi/services/reader/u_chap_data_preload.dart';
import 'package:mangayomi/glitch/modules/manga/reader/remote_upscale_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/upscale_engine_glitch.dart';
import 'package:mangayomi/services/http/custom_extended_image_provider.dart';
import 'package:mangayomi/utils/extensions/others.dart';
import 'package:mangayomi/glitch/utils/toast_glitch.dart';

import 'package:mangayomi/glitch/services/upscale/upscale_glitch.dart';
export 'package:mangayomi/glitch/services/upscale/upscale_glitch.dart';

class MangaUpscaleTileGlitch extends ConsumerWidget {
  const MangaUpscaleTileGlitch({super.key, this.mangaId});
  final int? mangaId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final setting = ref.watch(requestedMangaUpscaleProviderGlitch(mangaId));
    final ko = context.koGlitch;
    final title = ko ? '만화 업스케일' : 'Manga upscale';
    final available = ref.watch(availableMangaUpscaleModesProviderGlitch);
    final mode = setting.value;
    return ShioriSettingRow(
      title: title,
      subtitle: mode != null && !mode.remoteOnly && !available.contains(mode)
          ? (ko ? '다운로드 필요' : 'Not downloaded')
          : null,
      trailing: Text(
        (setting.asData?.value ?? MangaUpscaleModeGlitch.off).title(ko),
      ),
      onTap: !setting.hasValue
          ? null
          : () async {
              final selection = await showShioriChoice<String>(
                context,
                title: title,
                selected: setting.asData?.value.name,
                options: [
                  if (mangaId != null)
                    ShioriChoice(
                      'default',
                      ko ? '확장 기본값 사용' : 'Use extension default',
                    ),
                  for (final mode in ref.read(
                    mangaUpscaleChoicesProviderGlitch,
                  ))
                    ShioriChoice(mode.name, mode.title(ko)),
                ],
              );
              if (selection == null || !context.mounted) return;
              try {
                if (mangaId == null) {
                  final mode = MangaUpscaleModeGlitch.parse(selection);
                  await ref.read(mangaUpscaleProviderGlitch.notifier).set(mode);
                  final remote = ref
                      .read(remoteUpscaleConfigProviderGlitch)
                      .asData
                      ?.value;
                  final enabled = mode == MangaUpscaleModeGlitch.remote;
                  if (remote != null && remote.enabled != enabled) {
                    await ref
                        .read(remoteUpscaleConfigProviderGlitch.notifier)
                        .set(remote.copyWith(enabled: enabled));
                  }
                } else {
                  await ref
                      .read(
                        mangaUpscaleOverrideProviderGlitch(mangaId!).notifier,
                      )
                      .set(
                        selection == 'default'
                            ? null
                            : MangaUpscaleModeGlitch.parse(selection),
                      );
                }
              } catch (_) {
                if (context.mounted) {
                  toastSaveFailedGlitch(context);
                }
              }
            },
    );
  }
}

UChapDataPreload upscaledPageGlitch(
  UChapDataPreload data,
  String path, {
  Rect? cropRect,
}) {
  final rect = data.srcRect ?? cropRect;
  return UChapDataPreload(
    data.chapter,
    null,
    data.pageUrl,
    true,
    null,
    data.index,
    data.chapterUrlModel,
    data.pageIndex,
    srcRect: rect == null
        ? null
        : Rect.fromLTRB(
            rect.left * 2,
            rect.top * 2,
            rect.right * 2,
            rect.bottom * 2,
          ),
    localImagePath: path,
  )..resolvedFilePath = path;
}

typedef UpscaleBuilderGlitch = Widget Function(
  UChapDataPreload data,
  int scale,
  VoidCallback ready,
);

class MangaUpscaleGlitch extends ConsumerStatefulWidget {
  const MangaUpscaleGlitch({
    super.key,
    required this.data,
    required this.image,
    required this.builder,
    this.visible = true,
    this.cropBorders = false,
    this.controller,
  });
  final UChapDataPreload data;
  final ImageProvider image;
  final UpscaleBuilderGlitch builder;
  final bool visible;
  final bool cropBorders;
  final SubsamplingScaleImageViewController? controller;
  @override
  ConsumerState<MangaUpscaleGlitch> createState() => _MangaUpscaleGlitchState();
}

class _MangaUpscaleGlitchState extends ConsumerState<MangaUpscaleGlitch>
    with WidgetsBindingObserver {
  Timer? _idle;
  ScrollPosition? _scroll;
  UpscaleJobGlitch? _job;
  UpscaleStageGlitch? _stage;
  bool _shown = false;
  UChapDataPreload? _enhanced;
  MangaUpscaleModeGlitch _mode = MangaUpscaleModeGlitch.off;
  String? _failure;
  bool _background = false;
  bool _downloaded = false;
  bool _cacheChecked = false, _checkingCache = false;
  bool _settleJob = false;
  int _cacheEpoch = 0;
  ({double scale, Offset center})? _restore;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scroll = Scrollable.maybeOf(context)?.position;
    if (scroll != _scroll) {
      _scroll?.isScrollingNotifier.removeListener(_onScroll);
      _scroll = scroll;
      scroll?.isScrollingNotifier.addListener(_onScroll);
    }
  }

  @override
  void didUpdateWidget(covariant MangaUpscaleGlitch old) {
    super.didUpdateWidget(old);
    if (!identical(widget.data, old.data)) {
      spreadUpscaleGlitch.report(this, old.data, null);
    }
    if (widget.data != old.data || widget.cropBorders != old.cropBorders) {
      if (widget.data == old.data && _enhanced != null) _captureView(0.5);
      _cancel();
      releaseDecodedPageGlitch(_enhanced);
      _enhanced = null;
      _downloaded = false;
      _failure = null;
      if (widget.data != old.data) _restore = null;
      _cacheChecked = false;
      _checkingCache = false;
      _cacheEpoch++;
    } else if (!widget.visible && _enhanced == null) {
      _cancel();
    } else if (widget.visible && !old.visible && _enhanced == null) {
      _cacheChecked = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive) return;
    _background = state != AppLifecycleState.resumed;
    if (_background) {
      _cancel();
    } else {
      _schedule();
    }
  }

  void _cancel() {
    _idle?.cancel();
    _idle = null;
    _settleJob = false;
    final job = _job;
    if (job != null) UpscaleEngineGlitch.instance.cancel(job);
    _job = null;
    _stage = null;
  }

  UpscaleJobGlitch _newJob() => UpscaleJobGlitch(
    onStage: (stage) {
      if (mounted && _stage != stage) setState(() => _stage = stage);
    },
  );

  void _onScroll() {
    if (_scroll?.isScrollingNotifier.value == true && _enhanced == null) {
      _idle?.cancel();
      _idle = null;
      _settleJob = _job != null;
      if (_job == null) _cacheChecked = false;
    }
    _schedule();
  }

  bool _onScreen() {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize || !box.attached) return false;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    return rect.overlaps(Offset.zero & MediaQuery.sizeOf(context));
  }

  void _schedule() {
    if (_downloaded ||
        _mode == MangaUpscaleModeGlitch.off ||
        _background ||
        _enhanced != null ||
        _failure != null) {
      return;
    }
    if (!_cacheChecked) {
      if (!_checkingCache) unawaited(_checkCache());
      return;
    }
    if (!widget.visible || _idle != null) return;
    if (_job != null && !_settleJob) return;
    _idle = Timer(const Duration(milliseconds: 350), () {
      _idle = null;
      if (!mounted || _scroll?.isScrollingNotifier.value == true) return;
      final settle = _settleJob;
      _settleJob = false;
      if (widget.controller == null && !_onScreen()) {
        if (settle) _cancel();
        return;
      }
      if (_job == null) unawaited(_start());
    });
  }

  Future<void> _checkCache() async {
    _checkingCache = true;
    final epoch = _cacheEpoch;
    final path =
        widget.data.resolvedFilePath ??
        widget.data.localImagePath ??
        (widget.data.isLocale == true
            ? await widget.data.getLocalFilePath
            : null);
    final alreadyUpscaled = path != null && await isUpscaledImageGlitch(path);
    if (!mounted || epoch != _cacheEpoch) return;
    if (alreadyUpscaled) {
      setState(() {
        _downloaded = true;
        _checkingCache = false;
        _cacheChecked = true;
      });
      return;
    }
    UpscaleCacheEntryGlitch? cached;
    UChapDataPreload? enhanced;
    try {
      cached = path == null
          ? null
          : await UpscaleEngineGlitch.instance.cachedResult(
              path,
              _mode.nativeMode,
            );
      if (cached?.path != null) {
        enhanced = await _preparePage(cached!.path!, path!);
      }
    } catch (_) {
      cached = null;
    }
    if (!mounted || epoch != _cacheEpoch) return;
    _checkingCache = false;
    _cacheChecked = true;
    final result = cached;
    if (result != null) {
      setState(() {
        _failure = result.failure;
        if (result.path != null) {
          _job ??= _newJob();
          unawaited(
            UpscaleEngineGlitch.instance.run(_job!, path!, _mode.nativeMode),
          );
          _captureView(2);
          _enhanced = enhanced;
          _shown = false;
        }
      });
    }
    _schedule();
  }

  Future<void> _start() async {
    final data = widget.data;
    final run = ref.read(upscaleRunnerProviderGlitch);
    final mode = _mode;
    final job = _newJob();
    _job = job;
    setState(() {});
    String? result;
    UChapDataPreload? enhanced;
    try {
      final path =
          await data.getLocalFilePath ??
          (await loadImageFileGlitch(widget.image))?.path;
      if (!job.cancelled && path != null) {
        result = await run(job, path, mode.nativeMode);
        if (result != null && !job.cancelled) {
          enhanced = await _preparePage(result, path);
        }
      }
    } catch (error) {
      result = null;
      job.failure = 'source';
      debugPrint('[GlitchUpscale] source ${error.runtimeType}');
    }
    await UpscaleEngineGlitch.instance.waitUntilIdle(job);
    if (!mounted || job.cancelled || widget.data != data) return;
    if (result != null) _captureView(2);
    setState(() {
      _downloaded = job.failure == 'already_upscaled';
      _failure = result == null && !_downloaded
          ? (job.failure ?? 'source')
          : null;
      if (result != null) {
        _enhanced = enhanced;
        _shown = false;
      }
    });
  }

  Future<UChapDataPreload> _preparePage(String result, String original) async {
    final data = widget.data;
    final crop = widget.cropBorders && data.srcRect == null
        ? await cropRectGlitch(original, normalized: false)
        : null;
    if (widget.cropBorders && data.srcRect == null && crop == null) {
      throw StateError('Original crop unavailable');
    }
    return upscaledPageGlitch(data, result, cropRect: crop);
  }

  bool _readySync() {
    final path = widget.data.resolvedFilePath ?? widget.data.localImagePath;
    return path != null &&
        UpscaleEngineGlitch.instance.isReadySync(path, _mode.nativeMode);
  }

  void _captureView(double ratio) {
    final controller = widget.controller;
    final center = controller?.center;
    if (controller != null && controller.isReady && center != null) {
      _restore = (scale: controller.scale / ratio, center: center * ratio);
    }
  }

  void _ready() {
    if (_enhanced != null && !_shown) {
      _shown = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    }
    final restore = _restore;
    _restore = null;
    if (restore != null) {
      widget.controller?.setScaleAndCenter(restore.scale, restore.center);
    }
  }

  @override
  Widget build(BuildContext context) {
    final showDownloadLabel =
        ref
            .watch(
              upscaleOptionProviderGlitch(UpscaleOptionGlitch.downloadLabel),
            )
            .asData
            ?.value ??
        UpscaleOptionGlitch.downloadLabel.defaultValue;
    final mode =
        ref
            .watch(
              effectiveMangaUpscaleProviderGlitch(widget.data.chapter?.mangaId),
            )
            .asData
            ?.value ??
        MangaUpscaleModeGlitch.off;
    if (_mode != mode) {
      if (_enhanced != null) _captureView(0.5);
      _cancel();
      releaseDecodedPageGlitch(_enhanced);
      _enhanced = null;
      _shown = false;
      _failure = null;
      _mode = mode;
      _cacheChecked = false;
      _checkingCache = false;
      _cacheEpoch++;
    }
    if (showDownloadLabel &&
        mode == MangaUpscaleModeGlitch.off &&
        !_downloaded &&
        !_cacheChecked &&
        !_checkingCache) {
      unawaited(_checkCache());
    }
    _schedule();
    final child = widget.builder(
      _enhanced ?? widget.data,
      _enhanced == null ? 1 : 2,
      _ready,
    );
    final ko = context.koGlitch;
    final label = _failure != null
        ? switch (_failure) {
            'size_limit' => ko ? '원본 · 보정 크기 제한' : 'Original · Size limit',
            'unsupported' =>
              ko
                  ? '원본 · 지원하지 않는 형식 또는 기기'
                  : 'Original · Unsupported image or device',
            'remote' => ko ? '원본 · 원격 서버 오류' : 'Original · Remote server error',
            'remote_only' =>
              ko ? '원본 · 원격 업스케일 필요' : 'Original · Remote upscale required',
            _ => ko ? '원본 · 보정 실패' : 'Original · Enhancement failed',
          }
        : RemoteUpscaleConfigStoreGlitch.current.modelOr(mode).title(ko);
    final stage = _downloaded || (_enhanced != null ? _shown : _readySync())
        ? UpscaleStageGlitch.ready
        : _failure != null
        ? null
        : _stage ??
              (_job == null
                  ? UpscaleStageGlitch.waiting
                  : UpscaleStageGlitch.processing);
    final status = _downloaded || mode != MangaUpscaleModeGlitch.off;
    final spread = SpreadStatusScopeGlitch.of(context);
    spreadUpscaleGlitch.report(
      this,
      widget.data,
      spread && status
          ? (
              label: _downloaded
                  ? (ko ? '다운로드 업스케일' : 'Download upscaled')
                  : label,
              downloaded: _downloaded,
              stage: stage,
            )
          : null,
    );
    return Stack(
      fit: StackFit.passthrough,
      children: [
        child,
        Positioned.fill(
          child: PageTranslateOverlayGlitch(
            data: widget.data,
            image: widget.image,
            controller: widget.controller,
            visible: widget.visible,
          ),
        ),
        if (status && !spread)
          Positioned(
            right: ShioriSpace.s12,
            bottom: ShioriSpace.s8,
            child: PageCurlOverlayGlitch(
              child: UpscaleStatusGlitch(
                label: _downloaded
                    ? (ko ? '다운로드 업스케일' : 'Download upscaled')
                    : label,
                downloaded: _downloaded,
                stage: stage,
              ),
            ),
          ),
      ],
    );
  }

  @override
  void dispose() {
    spreadUpscaleGlitch.report(this, widget.data, null);
    _cancel();
    _scroll?.isScrollingNotifier.removeListener(_onScroll);
    WidgetsBinding.instance.removeObserver(this);
    releaseDecodedPageGlitch(_enhanced);
    super.dispose();
  }
}
