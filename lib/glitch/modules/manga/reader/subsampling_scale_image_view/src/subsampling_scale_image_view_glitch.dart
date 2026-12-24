// ignore_for_file: invalid_use_of_protected_member
part of '../../../../../../modules/manga/reader/subsampling_scale_image_view/src/subsampling_scale_image_view.dart';

extension _SubsamplingScaleImageViewGlitch on _SubsamplingScaleImageViewState {
  double get _devicePixelRatioGlitch =>
      MediaQuery.maybeOf(context)?.devicePixelRatio ?? 1;

  Future<bool> _loadCachedFileGlitch(ImageProvider provider) async {
    final downloaded = await loadImageFileGlitch(
      provider,
      onChunk: (chunk) {
        if (mounted && widget.image == provider) {
          setState(() => _loadingProgress = chunk);
        }
      },
    );
    if (!mounted || widget.image != provider) return true;
    if (downloaded == null) return false;
    _resolvedFilePath = downloaded.path;
    await _initImage();
    return true;
  }

  int _baseSampleSizeGlitch(double effWidth) => baseSampleSizeGlitch(
    effWidth: effWidth.toInt(),
    fitScale: _scale,
    parentScale: widget.parentScale,
    devicePixelRatio: _devicePixelRatioGlitch,
  );

  int _targetSampleSizeGlitch(int effWidth, double reqWidth) =>
      sampleSizeForWidthGlitch(
        effWidth: effWidth,
        drawnLogicalWidth: reqWidth,
        devicePixelRatio: _devicePixelRatioGlitch,
      );

  bool _isBaseTileGlitch(Tile tile) =>
      tile.sampleSize == _tilingEngine.fullImageSampleSize;

  void _loadTileGlitch(Tile tile) {
    if (_resolvedFilePath == null) return;
    tile.loading = true;
    final decodeEpoch = tile.beginDecodeGlitch();
    final engine = _tilingEngine;
    bool current() =>
        mounted &&
        tile.isCurrentDecodeGlitch(decodeEpoch) &&
        identical(engine, _tilingEngine) &&
        (engine.tileMap[tile.sampleSize]?.contains(tile) ?? false);

    final transformer = CoordinateTransformer(
      scale: _scale,
      vTranslate: _vTranslate,
      rotation: widget.rotation,
      sWidth: _sWidth,
      sHeight: _sHeight,
    );

    var fileRect = tile.sRect;
    if (widget.srcRect != null) {
      fileRect = fileRect.translate(widget.srcRect!.left, widget.srcRect!.top);
    }

    final params = DecodeParams(
      filePath: _resolvedFilePath!,
      left: fileRect.left.toInt(),
      top: fileRect.top.toInt(),
      right: fileRect.right.toInt(),
      bottom: fileRect.bottom.toInt(),
      sampleSize: tile.sampleSize,
      cropBorders: widget.cropBorders,
    );
    final fitScale = FitResizeGlitch.current && _isBaseTileGlitch(tile)
        ? _calcMinScaleForType(
                transformer.effectiveSWidth.toDouble(),
                transformer.effectiveSHeight.toDouble(),
              ) *
              widget.parentScale
        : null;
    final dpr = _devicePixelRatioGlitch;
    ffiImageDecoder.decodeRegionAsync(params, cancelToken: tile).then((
      result,
    ) async {
      if (result == null) return;
      if (result.pointerAddress == null && !current()) return;
      if (result.pointerAddress != null) {
        final int left = fileRect.left.toInt();
        final int top = fileRect.top.toInt();
        final int right = fileRect.right.toInt();
        final int bottom = fileRect.bottom.toInt();
        final int destWidth = (right - left) ~/ tile.sampleSize;
        final int destHeight = (bottom - top) ~/ tile.sampleSize;

        final pointer = Pointer<Uint8>.fromAddress(result.pointerAddress!);
        final bytes = pointer.asTypedList(destWidth * destHeight * 4);

        if (!current()) {
          calloc.free(pointer);
          return;
        }

        final fit = fitScale == null
            ? null
            : fitDecodeSizeGlitch(
                decodedWidth: destWidth,
                decodedHeight: destHeight,
                drawnLogicalWidth: tile.sRect.width * fitScale,
                drawnLogicalHeight: tile.sRect.height * fitScale,
                devicePixelRatio: dpr,
              );
        try {
          final img = await rgbaImageGlitch(
            bytes,
            destWidth,
            destHeight,
            targetWidth: fit?.width,
            targetHeight: fit?.height,
          );
          if (!current()) {
            img.dispose();
            return;
          }
          tile.image = img;
          tile.loading = false;
          if (_loadState != LoadState.completed && engine.isBaseLayerReady()) {
            _releaseRetainedImageGlitch();
            _loadState = LoadState.completed;
            final base = engine.tileMap[engine.fullImageSampleSize]!;
            if (base.every((part) => part.image != null)) {
              sampleReaderEdgeGlitch(
                widget.imageIdentityGlitch ?? widget.preloadData,
                [for (final part in base) (part.image!, part.sRect)],
                ui.Size(_sWidth.toDouble(), _sHeight.toDouble()),
              );
            }
            _notifyStateChanged();
            widget.onReady?.call();
            widget.onImageLoaded?.call(_sWidth, _sHeight);
          }
          _scheduleBatchRebuild();
        } catch (e) {
          if (current()) {
            tile.loading = false;
            widget.onTileError?.call(e.toString());
          }
        } finally {
          calloc.free(pointer);
        }
      } else {
        tile.loading = false;
        final msg = result.error ?? 'Unknown error';
        if (msg != 'Cancelled') {
          if (kDebugMode) {
            debugPrint('SubsamplingScaleImageView: Tile decoding failed: $msg');
          }
          widget.onTileError?.call(msg);
        }
      }
    });
  }
}
