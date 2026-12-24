// ignore_for_file: invalid_use_of_protected_member
part of '../../../../../../modules/manga/reader/subsampling_scale_image_view/src/min_subsampling_image_view.dart';

extension _MinSubsamplingImageGlitch on _MinSubsamplingImageState {
  bool _keepsImageGlitch(MinSubsamplingImage oldWidget) =>
      widget.imageIdentityGlitch != null &&
      widget.imageIdentityGlitch == oldWidget.imageIdentityGlitch;

  void _sampleEdgeGlitch(ui.Image image) {
    final full = Offset.zero & ui.Size(image.width + 0.0, image.height + 0.0);
    final rect = decodedSourceRectGlitch[widget.data];
    sampleReaderEdgeGlitch(widget.imageIdentityGlitch ?? widget.data, [
      (image, rect == null ? full : full.shift(-rect.topLeft)),
    ], (rect ?? full).size);
  }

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

  Future<void> _loadImageTailGlitch() async {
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
        fitHeight: widget.isHorizontal,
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
            _sampleEdgeGlitch(info.image);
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

  Future<void> _loadFromPathGlitch(String path) async {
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
      final dpr = MediaQuery.devicePixelRatioOf(context);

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
        final fit = !FitResizeGlitch.current
            ? null
            : fitDecodeSizeGlitch(
                decodedWidth: decodedWidth,
                decodedHeight: decodedHeight,
                drawnLogicalWidth: targetWidth,
                drawnLogicalHeight: targetHeight,
                devicePixelRatio: dpr,
              );
        img = await rgbaImageGlitch(
          bytes,
          decodedWidth,
          decodedHeight,
          targetWidth: fit?.width,
          targetHeight: fit?.height,
        );
      } finally {
        calloc.free(pointer);
      }

      if (mounted && widget.data == data) {
        widget.data.resolvedFilePath = path;
        widget.data.decodedImage?.dispose();
        widget.data.decodedImage = img.clone();
        decodedSourceRectGlitch[widget.data] = null;
        _sampleEdgeGlitch(img);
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
}
