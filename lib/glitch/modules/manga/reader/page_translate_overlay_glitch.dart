import 'package:mangayomi/glitch/repositories/page_translation_cache_glitch.dart';
export 'package:mangayomi/glitch/modules/reader_common/page_translate_settings_glitch.dart';

import 'package:mangayomi/glitch/utils/locale_glitch.dart';

import 'dart:async';

import 'package:mangayomi/glitch/modules/reader_common/page_curl_glitch.dart';

import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:mangayomi/glitch/services/isolate_service_glitch.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/modules/manga/reader/providers/reader_controller_provider.dart';
import 'package:mangayomi/modules/manga/reader/subsampling_scale_image_view/subsampling_scale_image_view.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/services/http/custom_extended_image_provider.dart';
import 'package:mangayomi/services/reader/u_chap_data_preload.dart';
import 'package:mangayomi/glitch/services/translate/ai_api_glitch.dart';
import 'package:mangayomi/glitch/services/translate/device_ocr_glitch.dart';
import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/glitch/services/translate/geniex_translate_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/crop_rect_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/translate_status_glitch.dart';
import 'package:mangayomi/glitch/modules/manga/reader/spread_status_glitch.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/utils/extensions/others.dart';
import 'package:mangayomi/glitch/utils/toast_glitch.dart';

class PageTranslateOverlayGlitch extends ConsumerStatefulWidget {
  const PageTranslateOverlayGlitch({
    super.key,
    required this.data,
    required this.image,
    this.controller,
    this.visible = true,
  });
  final UChapDataPreload data;
  final ImageProvider image;
  final SubsamplingScaleImageViewController? controller;
  final bool visible;

  @override
  ConsumerState<PageTranslateOverlayGlitch> createState() =>
      _PageTranslateOverlayGlitchState();
}

class _PageTranslateOverlayGlitchState
    extends ConsumerState<PageTranslateOverlayGlitch> {
  List<TranslatedBlockGlitch>? _blocks;
  Rect? _crop;
  String? _requested;
  GlitchRequestCancellation? _cancellation;
  TranslateStageGlitch? _stage;
  static final _prepared = <String, Future<void>>{};
  final _showSource = <int>{};
  static bool _warned = false;
  Widget? _painted;
  List<TranslatedBlockGlitch>? _paintedBlocks;
  Rect? _paintedCrop;
  Size? _paintedSize;
  int _toggle = 0, _paintedToggle = -1;

  bool _cacheDeleted = false;
  int _cacheVersion = 0;
  ScrollPosition? _scroll;
  bool _onScreen = false, _visibilityScheduled = false, _enabled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scroll = widget.controller == null
        ? Scrollable.maybeOf(context)?.position
        : null;
    if (scroll != _scroll) {
      _scroll?.removeListener(_checkVisibility);
      _scroll = scroll;
      scroll?.addListener(_checkVisibility);
    }
    _checkVisibility();
  }

  void _checkVisibility() {
    if (_scroll == null || !_enabled || _visibilityScheduled) return;
    _visibilityScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _visibilityScheduled = false;
      if (!mounted) return;
      final box = context.findRenderObject();
      if (box is! RenderBox || !box.hasSize) return;
      final RenderObject? viewport = RenderAbstractViewport.maybeOf(box);
      if (viewport is! RenderBox || !viewport.hasSize) return;
      final rect = MatrixUtils.transformRect(
        box.getTransformTo(viewport),
        Offset.zero & box.size,
      );
      final visible = rect.overlaps(Offset.zero & viewport.size);
      if (_onScreen == visible) return;
      setState(() {
        _onScreen = visible;
        if (visible) _cacheDeleted = false;
      });
    });
  }

  @override
  void initState() {
    super.initState();
    _cacheVersion = pageTranslationCacheGlitch.version(
      pageCacheOwnerGlitch(widget.data.chapter),
    );
    pageTranslationCacheGlitch.addListener(_cacheChanged);
  }

  void _cacheChanged() {
    final current = pageTranslationCacheGlitch.version(
      pageCacheOwnerGlitch(widget.data.chapter),
    );
    if (current == _cacheVersion) return;
    _cacheVersion = current;
    _cancel();
    if (mounted) {
      setState(() {
        _cacheDeleted = true;
        _blocks = null;
        _painted = null;
        _paintedBlocks = null;
      });
    }
  }

  @override
  void didUpdateWidget(covariant PageTranslateOverlayGlitch old) {
    super.didUpdateWidget(old);
    if (!identical(widget.data, old.data)) {
      spreadTranslateGlitch.report(this, old.data, null);
    }
    if (widget.data != old.data || (!old.visible && widget.visible)) {
      _cacheDeleted = false;
      _cacheVersion = pageTranslationCacheGlitch.version(
        pageCacheOwnerGlitch(widget.data.chapter),
      );
    }
    if (widget.data != old.data || (!widget.visible && _blocks == null)) {
      _cancel();
      _blocks = null;
      _crop = null;
      _requested = null;
      _showSource.clear();
    }
  }

  void _cancel() {
    _cancellation?.cancel();
    _cancellation = null;
    _requested = null;
    _stage = null;
  }

  @override
  void dispose() {
    spreadTranslateGlitch.report(this, widget.data, null);
    _scroll?.removeListener(_checkVisibility);
    pageTranslationCacheGlitch.removeListener(_cacheChanged);
    _cancel();
    super.dispose();
  }

  Future<void> _start(
    String source,
    String target,
    bool crop,
    String ocr,
    String translator,
    bool compatible,
    bool consistencySummary,
  ) async {
    final key =
        '$source|$target|$crop|$ocr|$translator|$compatible|$consistencySummary|${widget.data.hashCode}';
    if (_requested == key) return;
    _cancel();
    var held = true;
    void drop() {
      if (!held) return;
      held = false;
      translateForegroundGlitch.value--;
    }

    final cancellation = _cancellation = GlitchRequestCancellation()
      ..listen(drop);
    translateForegroundGlitch.value++;
    try {
      await _translate(
        key,
        cancellation,
        source,
        target,
        crop,
        ocr,
        translator,
        compatible,
        consistencySummary,
      );
    } finally {
      drop();
    }
  }

  Future<void> _translate(
    String key,
    GlitchRequestCancellation cancellation,
    String source,
    String target,
    bool crop,
    String ocr,
    String translator,
    bool compatible,
    bool consistencySummary,
  ) async {
    _blocks = null;
    _requested = key;
    final data = widget.data;
    final ko = context.koGlitch;
    final spinner = toastSpinnerGlitch(context);
    if (ocr == PageTranslateSettingGlitch.ocrDevice &&
        !deviceOcrMissingToldGlitch &&
        !await deviceOcrReadyGlitch()) {
      deviceOcrMissingToldGlitch = true;
      botToast(
        ko ? '기기 글자 인식 모델이 없어 기본 글자 인식을 사용합니다.' : 'The device text recognition model is not installed; the platform recognizer is used.',
        second: 4,
      );
    }
    final platformTranslate =
        translator == PageTranslateSettingGlitch.translatorPlatform;
    final geniexTranslate =
        translator == PageTranslateSettingGlitch.translatorGeniex;
    final assistant =
        ocr != PageTranslateSettingGlitch.ocrPlatform &&
        !platformTranslate &&
        !geniexTranslate;
    try {
      final supported =
          assistant ||
          (geniexTranslate
              ? await geniexSupportedGlitch()
              : await ref.read(pageTranslateSupportedProviderGlitch.future));
      cancellation.throwIfCancelled();
      if (!supported) {
        if (!_warned) {
          _warned = true;
          botToast(
            ko
                ? '이 기기에서는 오버레이 번역을 지원하지 않습니다.'
                : 'Overlay translation is not supported on this device.',
            second: 5,
          );
        }
        if (mounted) setState(() => _stage = TranslateStageGlitch.failed);
        return;
      }
      cancellation.throwIfCancelled();
      final path =
          await data.getLocalFilePath ??
          (await loadImageFileGlitch(widget.image))?.path;
      cancellation.throwIfCancelled();
      if (path == null) {
        if (mounted) setState(() => _stage = TranslateStageGlitch.failed);
        return;
      }
      final cropRect = crop ? await cropRectGlitch(path) : null;
      cancellation.throwIfCancelled();
      if (mounted && widget.data == data && _requested == key) _crop = cropRect;
      final pair = '$source|$target';
      final prepare = platformTranslate && Platform.isAndroid;
      if (prepare && !_prepared.containsKey(pair)) {
        final dismiss = botToast(
          ko ? '번역 모델 준비 중' : 'Preparing translation model',
          second: 600,
          leading: spinner,
        );
        _prepared[pair] = prepareTranslateGlitch(
          source,
          target,
        ).whenComplete(dismiss);
        try {
          await _prepared[pair];
          cancellation.throwIfCancelled();
          botToast(ko ? '번역 모델 준비 완료' : 'Translation model ready', second: 3);
        } catch (error) {
          if (error is! GlitchRequestCancelled) _prepared.remove(pair);
          rethrow;
        }
      } else if (prepare) {
        await _prepared[pair];
      }
      cancellation.throwIfCancelled();
      final manga = data.chapter?.manga.value;
      final blocks = await translatePageGlitch(
        path,
        source: source,
        target: target,
        ocr: ocr,
        translator: translator,
        compatible: compatible,
        consistencySummary: consistencySummary,
        contextChapter: data.chapter,
        pageCount: data.chapterUrlModel?.uChapDataPreload.length,
        cancellation: cancellation,
        series: manga == null ? null : '${manga.source}/${manga.name}',
        chapter: assistantChapterGlitch(data.chapter),
        cacheOwner: pageCacheOwnerGlitch(data.chapter),
        page: data.index ?? data.pageIndex,
        onStage: (stage) {
          if (mounted &&
              widget.data == data &&
              _requested == key &&
              identical(_cancellation, cancellation)) {
            setState(() => _stage = translateStageFromGlitch(stage));
          }
        },
      );
      if (mounted &&
          widget.data == data &&
          _requested == key &&
          identical(_cancellation, cancellation)) {
        setState(() {
          _blocks = blocks;
          _stage = TranslateStageGlitch.ready;
        });
      }
    } catch (error) {
      if (error is GlitchRequestCancelled ||
          !mounted ||
          widget.data != data ||
          !identical(_cancellation, cancellation) ||
          _requested != key) {
        return;
      }
      setState(() => _stage = TranslateStageGlitch.failed);
      debugPrint('[GlitchTranslate] ${error.runtimeType}: $error');
      if (mounted && widget.data == data && _requested == key) {
        final message =
            aiApiErrorTextGlitch(error, ko: ko) ??
            switch (error) {
              HttpException(message: 'assistant_not_configured') =>
                ko
                    ? '글리치 어시스턴트 서버 주소가 설정되지 않았습니다.'
                    : 'Configure the Glitch Assistant server address.',
              HttpException(message: 'assistant_update_required') =>
                ko
                    ? '글리치 어시스턴트 업데이트와 PaddleOCR + Nova 설치가 필요합니다.'
                    : 'Update Glitch Assistant and install PaddleOCR + Nova.',
              HttpException(message: 'unavailable') =>
                ko
                    ? '글리치 어시스턴트에 번역 모델 설치가 필요합니다.'
                    : 'Install a translation model on Glitch Assistant.',
              HttpException(message: 'no_text_regions') =>
                ko ? '글자 영역을 찾지 못했습니다.' : 'No text regions were detected.',
              HttpException(message: 'no_text_recognized') =>
                ko
                    ? '글자 영역에서 문자를 읽지 못했습니다.'
                    : 'No text was recognized in the detected regions.',
              PlatformException(code: 'load') =>
                ko
                    ? '기기 글자 인식 모델을 불러오지 못했습니다.'
                    : 'The device text recognition model could not be loaded.',
              _ => '$error',
            };
        toastError(
          error,
          message:
              '${ko ? '오버레이 번역 실패' : 'Overlay translation failed'}: $message',
          source: 'translate',
        );
      }
    }
  }

  TranslateStageGlitch? _pill;

  @override
  Widget build(BuildContext context) {
    final spread = SpreadStatusScopeGlitch.of(context);
    _pill = null;
    final child = _overlay(context, spread);
    spreadTranslateGlitch.report(this, widget.data, spread ? _pill : null);
    return child;
  }

  Widget _overlay(BuildContext context, bool spread) {
    final setting = ref
        .watch(
          effectivePageTranslateProviderGlitch(widget.data.chapter?.mangaId),
        )
        .asData
        ?.value;
    _enabled = setting?.enabled ?? false;
    _checkVisibility();
    if (_cacheDeleted) return const SizedBox.shrink();
    if (setting == null || !setting.enabled) {
      _cancel();
      return const SizedBox.shrink();
    }
    final crop = ref.watch(cropBordersStateProvider);
    if (widget.data.srcRect != null ||
        !widget.visible ||
        (_scroll != null && !_onScreen)) {
      if (_blocks == null) _cancel();
      return const SizedBox.shrink();
    }
    final target = setting.resolvedTarget(Localizations.localeOf(context));
    final source = setting.resolvedSource(
      widget.data.chapter?.manga.value?.lang,
    );
    if (source == target) {
      _cancel();
      return const SizedBox.shrink();
    }
    unawaited(
      _start(
        source,
        target,
        crop,
        setting.ocr,
        setting.translator,
        setting.compatible,
        setting.effectiveConsistencySummary,
      ),
    );
    final blocks = _blocks;
    final stage =
        _stage ??
        (blocks == null
            ? TranslateStageGlitch.preparing
            : TranslateStageGlitch.ready);
    _pill = stage;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        if (blocks != null && blocks.isNotEmpty) _layer(blocks),
        if (!spread)
          Positioned(
            left: 8,
            bottom: 8,
            child: PageCurlOverlayGlitch(
              child: TranslateStatusGlitch(current: stage),
            ),
          ),
      ],
    );
  }

  Widget _layer(List<TranslatedBlockGlitch> blocks) {
    final controller = widget.controller;
    if (controller != null) {
      return AnimatedBuilder(
        animation: controller,
        builder: (context, _) {
          if (!controller.isReady) return const SizedBox.shrink();
          if (!identical(_paintedBlocks, blocks) ||
              _paintedCrop != _crop ||
              _paintedSize != controller.imageSize ||
              _paintedToggle != _toggle) {
            _paintedBlocks = blocks;
            _paintedCrop = _crop;
            _paintedSize = controller.imageSize;
            _paintedToggle = _toggle;
            _painted = RepaintBoundary(
              child: _paint(blocks, Offset.zero & controller.imageSize),
            );
          }
          final translation = controller.translation;
          return Transform(
            transform: Matrix4.identity()
              ..translateByDouble(translation.dx, translation.dy, 0, 1)
              ..scaleByDouble(controller.scale, controller.scale, 1, 1),
            child: _painted,
          );
        },
      );
    }
    final fit = getBoxFit(ref.watch(scaleTypeStateProvider));
    return LayoutBuilder(
      builder: (context, constraints) {
        final box = constraints.biggest;
        final decoded = widget.data.decodedImage;
        final dest = decoded == null
            ? box
            : applyBoxFit(
                fit,
                Size(decoded.width.toDouble(), decoded.height.toDouble()),
                box,
              ).destination;
        final offset = Offset(
          (box.width - dest.width) / 2,
          (box.height - dest.height) / 2,
        );
        return _paint(blocks, offset & dest);
      },
    );
  }

  Widget _paint(List<TranslatedBlockGlitch> blocks, Rect image) => Stack(
    clipBehavior: Clip.none,
    children: [
      for (var i = 0; i < blocks.length; i++)
        Positioned.fromRect(
          rect: _box(blocks[i].rect, image),
          child: GestureDetector(
            onTap: () => setState(() {
              if (!_showSource.remove(i)) _showSource.add(i);
              _toggle++;
            }),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: blocks[i].plain ? Colors.white : Colors.transparent,
                borderRadius: BorderRadius.circular(ShioriShape.badge),
              ),
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: _fitted(
                  _showSource.contains(i) ? blocks[i].source : blocks[i].target,
                  _box(blocks[i].rect, image).size,
                  image.width,
                  caption: !blocks[i].plain,
                ),
              ),
            ),
          ),
        ),
    ],
  );

  Rect _box(Rect block, Rect image) {
    final crop = _crop;
    if (crop != null) {
      block = Rect.fromLTWH(
        (block.left - crop.left) / crop.width,
        (block.top - crop.top) / crop.height,
        block.width / crop.width,
        block.height / crop.height,
      );
    }
    final rect = Rect.fromLTWH(
      image.left + block.left * image.width,
      image.top + block.top * image.height,
      block.width * image.width,
      block.height * image.height,
    );
    return rect.inflate(2);
  }

  Widget _fitted(
    String text,
    Size box,
    double imageWidth, {
    required bool caption,
  }) {
    final width = math.max(1.0, box.width - 4);
    final fontSize = math.max(1.0, math.min(imageWidth * 0.025, width / 2));
    final content = Padding(
      padding: EdgeInsets.all(caption ? 2 : 0),
      child: Text(
        text.replaceAll(RegExp(r'\s*\n\s*'), ' '),
        textAlign: TextAlign.center,
        textWidthBasis: TextWidthBasis.longestLine,
        style: TextStyle(color: Colors.black, fontSize: fontSize, height: 1.15),
      ),
    );
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: width),
        child: caption
            ? DecoratedBox(
                decoration: BoxDecoration(
                  // shiori: near-opaque caption card so the translation reads over any artwork
                  color: Colors.white.withValues(alpha: .9),
                  borderRadius: BorderRadius.circular(ShioriShape.badge),
                ),
                child: content,
              )
            : content,
      ),
    );
  }
}
