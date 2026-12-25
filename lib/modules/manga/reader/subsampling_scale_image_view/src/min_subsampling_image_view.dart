import 'package:mangayomi/glitch/modules/manga/reader/unfolded_margin_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/utils/rgba_image_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/modules/manga/reader/decoded_page_cache_glitch.dart'; // GLITCH
import 'package:mangayomi/modules/widgets/custom_extended_image_provider.dart'; // GLITCH
import 'package:mangayomi/glitch/modules/manga/reader/subsampling_scale_image_view/src/source_rect_image_glitch.dart'; // GLITCH
import '../../../../../glitch/modules/manga/reader/subsampling_scale_image_view/src/webtoon_decode_cap_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/modules/manga/reader/fit_resize_glitch.dart'; // GLITCH
import 'dart:async';
import 'dart:ffi';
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

part '../../../../../glitch/modules/manga/reader/subsampling_scale_image_view/src/min_subsampling_image_view_glitch.dart'; // GLITCH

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
        final provider = capWebtoonProviderGlitch(context, widget.data.getImageProvider(ref, true), fitHeight: widget.isHorizontal, sourceRect: widget.data.srcRect); // GLITCH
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

    return _loadImageTailGlitch(); // GLITCH
  }

  Future<void> _loadFromPath(String path) async {
    return _loadFromPathGlitch(path); // GLITCH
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
