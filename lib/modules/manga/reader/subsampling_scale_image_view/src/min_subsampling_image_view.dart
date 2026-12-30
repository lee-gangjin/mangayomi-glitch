import 'tiling_engine.dart' show boundedPageSampleGlitch, sampleSizeForWidthGlitch, webtoonDecodeWidthCapGlitch; // GLITCH
import 'package:mangayomi/services/reader/decoded_image_budget.dart'; // GLITCH
import 'package:flutter/widgets.dart'; // GLITCH
import 'package:mangayomi/glitch/modules/manga/reader/unfolded_margin_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/utils/rgba_image_glitch.dart'; // GLITCH
import 'package:mangayomi/modules/manga/reader/reader_pages.dart'; // GLITCH
import 'package:mangayomi/modules/widgets/custom_extended_image_provider.dart'; // GLITCH
import 'dart:async';
import 'dart:ffi' hide Size; // GLITCH
import 'dart:ui' as ui;

import 'package:ffi/ffi.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/modules/manga/reader/u_chap_data_preload.dart';
import 'package:mangayomi/modules/manga/reader/widgets/reader_page_states.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/modules/more/settings/reader/reader_screen.dart';
import 'package:mangayomi/utils/extensions/build_context_extensions.dart';
import 'package:mangayomi/utils/extensions/others.dart';
import 'package:mangayomi/modules/manga/reader/subsampling_scale_image_view/subsampling_scale_image_view.dart';


class MinSubsamplingImage extends ConsumerStatefulWidget {
  final Object? imageIdentityGlitch; // GLITCH
  final UChapDataPreload data;
  final BoxFit fit;
  final Color? color;
  final BlendMode? colorBlendMode;
  final bool cropBorders;
  final bool isHorizontal;
  final Function(bool) failedToLoadImage;

  final Widget? Function(SubsamplingImageState)? loadStateChanged;
  final int rotation;
  final Function(double width, double height)? onImageLoaded;

  const MinSubsamplingImage({
    super.key,
    this.imageIdentityGlitch, // GLITCH
    required this.data,
    required this.fit,
    this.color,
    this.colorBlendMode,
    required this.cropBorders,
    required this.isHorizontal,
    required this.failedToLoadImage,
    this.loadStateChanged,
    this.rotation = 0,
    this.onImageLoaded,
  });

  @override
  ConsumerState<MinSubsamplingImage> createState() =>
      _MinSubsamplingImageState();
}

class _MinSubsamplingImageState extends ConsumerState<MinSubsamplingImage> {
  ui.Image? _uiImage;
  Rect? _uiRectGlitch; // GLITCH
  bool _isLoading = true;
  bool _hasError = false;
  ImageStreamListener? _streamListener;
  ImageStream? _imageStream;
  ImageChunkEvent? _loadingProgress;

  @override
  void initState() {
    super.initState();
    if (widget.data.decodedImage != null) {
      _uiImage = widget.data.decodedImage!.clone();
      _uiRectGlitch = decodedSourceRectGlitch[widget.data]; // GLITCH
      _isLoading = false;
      _hasError = false;
    } else {
      _loadImage();
    }
  }

  @override
  void didUpdateWidget(MinSubsamplingImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final bool dataChanged = widget.data != oldWidget.data;
    if (dataChanged) {
      _cleanStream();
      ffiImageDecoder.cancel(this);
      if (_keepsImageGlitch(oldWidget)) return _reloadKeepingImageGlitch(); // GLITCH
      _uiImage?.dispose();
      _uiImage = null;
      if (widget.data.decodedImage != null) {
        _uiImage = widget.data.decodedImage!.clone();
        _uiRectGlitch = decodedSourceRectGlitch[widget.data]; // GLITCH
        _isLoading = false;
        _hasError = false;
        return;
      }
      _loadImage(refresh: false);
      return;
    }
    if (widget.cropBorders != oldWidget.cropBorders) {
      _loadImage(refresh: true, evictCache: false);
      return;
    }
    final bool imageLoaded =
        _uiImage == null && widget.data.decodedImage != null;
    if (imageLoaded) {
      _uiImage?.dispose();
      _uiImage = widget.data.decodedImage!.clone();
      _uiRectGlitch = decodedSourceRectGlitch[widget.data]; // GLITCH
      _isLoading = false;
      _hasError = false;
      return;
    }
  }

  @override
  void dispose() {
    _cleanStream();
    ffiImageDecoder.cancel(this);
    _uiImage?.dispose();
    super.dispose();
  }

  void _cleanStream() {
    if (_streamListener != null && _imageStream != null) {
      _imageStream!.removeListener(_streamListener!);
    }
    _streamListener = null;
    _imageStream = null;
  }

  Future<void> _loadImage({
    bool refresh = false,
    bool evictCache = false,
  }) async {
    _cleanStream();
    ffiImageDecoder.cancel(this);

    if (evictCache) {
      widget.data.decodedImage?.dispose();
      widget.data.decodedImage = null;
      widget.data.resolvedFilePath = null;
      _uiImage?.dispose();
      _uiImage = null;
      try {
        final provider = capWebtoonProviderGlitch(context, widget.data.getImageProvider(ref, true), sourceRect: widget.data.srcRect); // GLITCH
        await provider.evict();
      } catch (_) {}
    } else if (refresh) {
      widget.data.decodedImage?.dispose();
      widget.data.decodedImage = null;
    }

    if (widget.data.decodedImage != null && !refresh && !evictCache) {
      if (_uiImage == null) _uiRectGlitch = decodedSourceRectGlitch[widget.data]; // GLITCH
      _uiImage ??= widget.data.decodedImage!.clone();
      if (mounted) {
        setState(() {
          _isLoading = false;
          _hasError = false;
          _loadingProgress = null;
        });
        widget.failedToLoadImage(false);
      }
      return;
    }
    if (mounted) {
      setState(() {
        _isLoading = true;
        _hasError = false;
        _loadingProgress = null;
      });
    }

    // GLITCH
    final data = widget.data;
    await Future<void>.value();
    if (!mounted || widget.data != data) return;
    String? path = data.resolvedFilePath ?? await data.getLocalFilePath;
    if (!mounted || widget.data != data) return;
    if (path == null && widget.cropBorders) {
      path = (await loadImageFileGlitch(
        data.getImageProvider(ref, true),
        onChunk: (chunk) {
          if (mounted && widget.data == data) {
            setState(() => _loadingProgress = chunk);
          }
        },
      ))?.path;
      if (!mounted || widget.data != data) return;
    }
    if (path != null) {
      widget.data.resolvedFilePath = path;
    }
    if (path != null && (widget.cropBorders || widget.data.srcRect != null)) {
      await _loadFromPath(path);
    } else {
      final provider = capWebtoonProviderGlitch(
        context,
        widget.data.getImageProvider(ref, true),
        sourceRect: widget.data.srcRect,
      );
      _imageStream = provider.resolve(ImageConfiguration.empty);
      _streamListener = ImageStreamListener(
        (info, syncCall) => withReaderImageGlitch(info.image, () async {
          if (!mounted || widget.data != data) return;
          _cleanStream();
          final cachedPath =
              widget.data.resolvedFilePath ??
              await widget.data.getLocalFilePath;
          if (!mounted || widget.data != data) return;
          if (cachedPath != null) {
            widget.data.resolvedFilePath = cachedPath;
          }
          if (widget.cropBorders || widget.data.srcRect != null) {
            if (cachedPath != null) {
              await _loadFromPath(cachedPath);
              return;
            }
          }
          if (mounted) {
            final shown = shownSizeGlitch(
              widget.data.srcRect,
              info.image.width.toDouble(),
              info.image.height.toDouble(),
            );
            widget.data.loadedWidth = shown.width;
            widget.data.loadedHeight = shown.height;
            widget.data.decodedImage?.dispose();
            widget.data.decodedImage = info.image.clone();
            decodedSourceRectGlitch[widget.data] = widget.data.srcRect;
            final old = _uiImage;
            setState(() {
              _uiImage = info.image.clone();
              _uiRectGlitch = decodedSourceRectGlitch[widget.data];
              _isLoading = false;
              _loadingProgress = null;
            });
            old?.dispose();
            widget.failedToLoadImage(false);
            widget.onImageLoaded?.call(shown.width, shown.height);
          }
        }),
        onChunk: (ImageChunkEvent event) {
          if (mounted) {
            setState(() {
              _loadingProgress = event;
            });
          }
        },
        onError: (err, stack) {
          _cleanStream();
          if (mounted) {
            setState(() {
              _hasError = true;
              _isLoading = false;
              _loadingProgress = null;
            });
            widget.failedToLoadImage(true);
          }
        },
      );
      _imageStream!.addListener(_streamListener!);
    }
  }

  Future<void> _loadFromPath(String path) async {
    if (!mounted) return;
    final data = widget.data;

    try {
      final region = widget.data.srcRect;
      final cropBorders = widget.cropBorders && region == null;
      final dims = region != null
          ? [region.width.round(), region.height.round()]
          : await ffiImageDecoder.getImageDimensionsAsync(
              path,
              cropBorders: cropBorders,
              cancelToken: this,
            );

      if (dims == null || dims.length < 2) {
        return;
      }

      final int croppedWidth = dims[0];
      final int croppedHeight = dims[1];
      final int left = region?.left.round() ?? 0;
      final int top = region?.top.round() ?? 0;

      if (!mounted || widget.data != data) return;

      final shown = shownSizeGlitch(
        widget.data.srcRect,
        croppedWidth.toDouble(),
        croppedHeight.toDouble(),
      );
      final bool isRotated = widget.rotation == 90 || widget.rotation == 270;
      final double aspect = isRotated
          ? (shown.height / shown.width)
          : (shown.width / shown.height);
      double targetWidth;
      double targetHeight;

      if (widget.isHorizontal) {
        final screenHeight =
            MediaQuery.of(context).size.height -
            MediaQuery.of(context).padding.top -
            MediaQuery.of(context).padding.bottom;
        targetHeight = screenHeight;
        targetWidth = screenHeight * aspect;
      } else {
        final screenWidth = UnfoldedPageGlitch.widthOf(context);
        targetWidth = screenWidth;
        targetHeight = screenWidth / aspect;
      }

      widget.data.loadedWidth = targetWidth;
      widget.data.loadedHeight = targetHeight;

      final int sampleSize = webtoonSampleSizeGlitch(
        context,
        croppedWidth,
        croppedHeight,
      );

      final result = await ffiImageDecoder.decodeRegionAsync(
        DecodeParams(
          filePath: path,
          left: left,
          top: top,
          right: left + croppedWidth,
          bottom: top + croppedHeight,
          sampleSize: sampleSize,
          cropBorders: cropBorders,
        ),
        cancelToken: this,
      );

      if (result == null || result.error == 'Cancelled') {
        return;
      }

      if (result.pointerAddress == null || result.error != null) {
        throw Exception(result.error ?? "Failed to decode region");
      }

      final decodedWidth = croppedWidth ~/ sampleSize;
      final decodedHeight = croppedHeight ~/ sampleSize;

      final pointer = Pointer<Uint8>.fromAddress(result.pointerAddress!);
      final bytes = pointer.asTypedList(decodedWidth * decodedHeight * 4);

      late final ui.Image img;
      try {
        if (!mounted || widget.data != data) return;
        img = await rgbaImageGlitch(bytes, decodedWidth, decodedHeight);
      } finally {
        calloc.free(pointer);
      }

      if (mounted && widget.data == data) {
        widget.data.resolvedFilePath = path;
        widget.data.decodedImage?.dispose();
        widget.data.decodedImage = img.clone();
        decodedSourceRectGlitch[widget.data] = null;
        final old = _uiImage;
        setState(() {
          _uiImage = img;
          _uiRectGlitch = decodedSourceRectGlitch[widget.data];
          _isLoading = false;
          _hasError = false;
        });
        old?.dispose();
        widget.failedToLoadImage(false);
        widget.onImageLoaded?.call(shown.width, shown.height);
      } else {
        img.dispose();
      }
    } catch (e) {
      if (e.toString().contains('Cancelled')) return;
      if (mounted && widget.data == data) {
        setState(() {
          _hasError = true;
          _isLoading = false;
          _loadingProgress = null;
        });
        widget.failedToLoadImage(true);
      }
    }
  }

  Widget _sourceRectImageGlitch() {
    final Widget image = SourceRectImageGlitch(
      image: _uiImage!,
      srcRect: _uiRectGlitch!,
      color: widget.color,
      colorBlendMode: widget.colorBlendMode,
    );
    final quarterTurns = (widget.rotation ~/ 90) % 4;
    return quarterTurns == 0
        ? image
        : RotatedBox(quarterTurns: quarterTurns, child: image);
  }

  bool _keepsImageGlitch(MinSubsamplingImage oldWidget) =>
      widget.imageIdentityGlitch != null &&
      widget.imageIdentityGlitch == oldWidget.imageIdentityGlitch;

  void _reloadKeepingImageGlitch() {
    if (widget.data.decodedImage != null) {
      _uiImage?.dispose();
      _uiImage = widget.data.decodedImage!.clone();
      _uiRectGlitch = decodedSourceRectGlitch[widget.data];
      _isLoading = false;
      _hasError = false;
      return;
    }
    _loadImage(refresh: false);
  }

  @override
  Widget build(BuildContext context) {
    if (_uiImage == null && widget.data.decodedImage != null) {
      _uiImage?.dispose();
      _uiImage = widget.data.decodedImage!.clone();
      _uiRectGlitch = decodedSourceRectGlitch[widget.data]; // GLITCH
      _isLoading = false;
      _hasError = false;
    }

    final backgroundColor = ref.watch(backgroundColorStateProvider);
    final subsamplingState = SubsamplingImageState(
      loadState: _isLoading
          ? LoadState.loading
          : _hasError
          ? LoadState.failed
          : LoadState.completed,
      loadingProgress: _loadingProgress,
      reLoadCallback: () {
        widget.failedToLoadImage(false);
        _loadImage(refresh: true, evictCache: true);
      },
    );

    if (widget.loadStateChanged != null && _uiImage == null) { // GLITCH
      final customWidget = widget.loadStateChanged!(subsamplingState);
      if (customWidget != null) return customWidget;
    }

    final hasDimensions =
        widget.data.loadedHeight != null &&
        widget.data.loadedWidth != null &&
        widget.data.loadedWidth! > 0 &&
        widget.data.loadedHeight! > 0;

    final placeholderHeight = hasDimensions
        ? (widget.isHorizontal
              ? context.height(0.8)
              : UnfoldedPageGlitch.widthOf(context) * // GLITCH
                    (widget.data.loadedHeight! / widget.data.loadedWidth!))
        : context.height(0.8);
    final placeholderWidth = widget.isHorizontal
        ? (hasDimensions
              ? context.height(0.8) *
                    (widget.data.loadedWidth! / widget.data.loadedHeight!)
              : (widget.data.loadedWidth ?? context.width(0.8)))
        : double.infinity;

    if (_isLoading && _uiImage == null) {
      final double progress = _loadingProgress?.expectedTotalBytes != null
          ? _loadingProgress!.cumulativeBytesLoaded /
                _loadingProgress!.expectedTotalBytes!
          : 0;
      return Container(
        color: getBackgroundColor(backgroundColor),
        height: placeholderHeight,
        width: placeholderWidth,
        child: ReaderPageLoading(progress: progress),
      );
    }

    if (_uiImage == null) { // GLITCH
      return Container(
        color: getBackgroundColor(backgroundColor),
        height: placeholderHeight,
        width: placeholderWidth,
        child: ReaderPageError(
          onRetry: () {
            widget.failedToLoadImage(false);
            _loadImage(refresh: true, evictCache: true);
          },
        ),
      );
    }

    if (_uiRectGlitch != null) return _sourceRectImageGlitch(); // GLITCH
    final Widget rawImage = RawImage(
      image: _uiImage,
      fit: widget.fit,
      color: widget.color,
      colorBlendMode: widget.colorBlendMode,
      filterQuality: FilterQuality.medium,
    );

    if (widget.rotation != 0) {
      final quarterTurns = (widget.rotation ~/ 90) % 4;
      if (quarterTurns != 0) {
        return RotatedBox(quarterTurns: quarterTurns, child: rawImage);
      }
    }

    return rawImage;
  }
}

// GLITCH
ImageProvider capWebtoonProviderGlitch(
  BuildContext context,
  ImageProvider provider, {
  Rect? sourceRect,
}) {
  if (sourceRect != null) return provider;
  final view = View.of(context);
  final width = UnfoldedPageGlitch.widthOf(context);
  final cap = webtoonDecodeWidthCapGlitch(
    viewportLogicalWidth: width,
    devicePixelRatio: view.devicePixelRatio,
  );
  return ResizeImage(
    provider,
    width: cap,
    policy: ResizeImagePolicy.fit,
    allowUpscaling: false,
  ).inheritReaderImageGlitch(provider);
}

int webtoonSampleSizeGlitch(
  BuildContext context,
  int croppedWidth,
  int croppedHeight,
) {
  final cap = webtoonDecodeWidthCapGlitch(
    viewportLogicalWidth: UnfoldedPageGlitch.widthOf(context),
    devicePixelRatio: View.of(context).devicePixelRatio,
  );
  final sample = sampleSizeForWidthGlitch(
    effWidth: croppedWidth,
    drawnLogicalWidth: cap.toDouble(),
    devicePixelRatio: 1,
  );
  return boundedPageSampleGlitch(croppedWidth, croppedHeight, sample);
}

// GLITCH
final decodedSourceRectGlitch = Expando<Rect>();

Size shownSizeGlitch(Rect? srcRect, double width, double height) {
  if (srcRect == null || srcRect.isEmpty) return Size(width, height);
  return Size(srcRect.width, srcRect.height);
}

class SourceRectImageGlitch extends StatelessWidget {
  const SourceRectImageGlitch({
    super.key,
    required this.image,
    required this.srcRect,
    this.color,
    this.colorBlendMode,
  });

  final ui.Image image;
  final Rect srcRect;
  final Color? color;
  final BlendMode? colorBlendMode;

  @override
  Widget build(BuildContext context) {
    final rect = clampSourceRectGlitch(
      srcRect,
      image.width.toDouble(),
      image.height.toDouble(),
    );
    if (rect.isEmpty) return const SizedBox.shrink();
    return AspectRatio(
      aspectRatio: rect.width / rect.height,
      child: CustomPaint(
        painter: SourceRectPainterGlitch(image, rect, color, colorBlendMode),
      ),
    );
  }
}

Rect clampSourceRectGlitch(Rect srcRect, double width, double height) =>
    srcRect.intersect(Rect.fromLTWH(0, 0, width, height));

class SourceRectPainterGlitch extends CustomPainter {
  SourceRectPainterGlitch(this.image, this.srcRect, this.color, this.mode);

  final ui.Image image;
  final Rect srcRect;
  final Color? color;
  final BlendMode? mode;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..filterQuality = FilterQuality.medium;
    if (color != null && mode != null) {
      paint.colorFilter = ColorFilter.mode(color!, mode!);
    }
    canvas.drawImageRect(image, srcRect, Offset.zero & size, paint);
  }

  @override
  bool shouldRepaint(SourceRectPainterGlitch old) =>
      old.image != image ||
      old.srcRect != srcRect ||
      old.color != color ||
      old.mode != mode;
}
