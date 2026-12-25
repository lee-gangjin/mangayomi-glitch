import 'package:mangayomi/glitch/modules/manga/reader/unfolded_margin_glitch.dart'; // GLITCH
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/modules/reader_common/utils/reader_motion.dart';
import 'package:mangayomi/modules/manga/reader/utils/webtoon_scroll_physics.dart';
import 'package:shiori/shiori.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/modules/manga/reader/widgets/double_page_view.dart';
import 'package:mangayomi/modules/manga/reader/image_view_vertical.dart';
import 'package:mangayomi/modules/manga/reader/u_chap_data_preload.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/models/settings.dart';

/// A specialized [ScaleGestureRecognizer] for the webtoon reader.
///
/// When unzoomed ([canPanCallback] returns false), single-pointer pans are
/// rejected from the gesture arena so that normal 1-finger vertical scrolls
/// pass directly to the underlying scrollable widget without competition,
/// delay, or stutter.
///
/// Two-finger pinches (and 1-finger panning when already zoomed) are accepted
/// as normal scale gestures.
class WebtoonScaleGestureRecognizer extends ScaleGestureRecognizer {
  WebtoonScaleGestureRecognizer({
    super.debugOwner,
    super.supportedDevices,
    super.allowedButtonsFilter,
    this.canPanCallback,
  });

  bool Function()? canPanCallback;

  @visibleForTesting
  GestureDisposition resolveDisposition(GestureDisposition disposition) {
    if (disposition == GestureDisposition.accepted) {
      final canPan = canPanCallback?.call() ?? false;
      if (!canPan && pointerCount < 2) {
        return GestureDisposition.rejected;
      }
    }
    return disposition;
  }

  @override
  void resolve(GestureDisposition disposition) {
    super.resolve(resolveDisposition(disposition));
  }

  /// How far a pointer must move, while zoomed, before the pan claims the
  /// gesture. Under the list's own drag slop, so a zoomed page pans instead
  /// of the list scrolling, but above the jitter of a tap, so a double tap
  /// can still reset the zoom.
  static const double zoomedPanSlop = kTouchSlop / 2;

  final Map<int, Offset> _pointerDownAt = {};

  @override
  void addAllowedPointer(PointerDownEvent event) {
    _pointerDownAt[event.pointer] = event.position;
    super.addAllowedPointer(event);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerMoveEvent && canPanCallback?.call() == true) {
      final downAt = _pointerDownAt[event.pointer];
      if (downAt != null &&
          (event.position - downAt).distance > zoomedPanSlop) {
        resolve(GestureDisposition.accepted);
      }
    }
    super.handleEvent(event);
  }

  @override
  void stopTrackingPointer(int pointer) {
    _pointerDownAt.remove(pointer);
    super.stopTrackingPointer(pointer);
  }
}

/// Main widget for virtual reading using SuperListView from super_sliver_list
/// Pinch, double-tap and quick-scale zoom around the scrolling view of the reader.
class ImageViewWebtoon extends ConsumerStatefulWidget {
  final ScrollController scrollController;
  final Axis scrollDirection;
  final bool zoomOutDisabled;
  final bool doubleTapZoomEnabled;
  final Widget child;

  const ImageViewWebtoon({
    super.key,
    required this.scrollController,
    required this.scrollDirection,
    required this.child,
    this.zoomOutDisabled = false,
    this.doubleTapZoomEnabled = true,
  });

  @override
  ConsumerState<ImageViewWebtoon> createState() => _ImageViewWebtoonState();
}

class _ImageViewWebtoonState extends ConsumerState<ImageViewWebtoon>
    with TickerProviderStateMixin {
  double _scale = 1.0;
  double _baseScale = 1.0;
  Offset _offset = Offset.zero;
  Offset _baseOffset = Offset.zero;
  Offset _pinchStartFocalPoint = Offset.zero;
  Offset _lastGlobalFocalPoint = Offset.zero;
  int _previousPointerCount = 0;

  // QuickScale (one-finger double-tap and drag zoom)
  bool _isQuickScaling = false;
  double _quickScaleLastY = 0.0;
  double _quickScaleLastDistance = -1.0;
  Offset? _quickScaleCenter;

  late final ValueNotifier<Matrix4> _transformNotifier;
  late final AnimationController _zoomAnimationController;

  double _animStartScale = 1.0;
  double _animTargetScale = 1.0;
  Offset _animStartOffset = Offset.zero;
  Offset _animTargetOffset = Offset.zero;
  Curve _animCurve = Curves.decelerate;

  Offset _doubleTapPosition = Offset.zero;

  @override
  void initState() {
    super.initState();
    _transformNotifier = ValueNotifier(Matrix4.identity());
    final doubleTapAnimationValue = ref.read(
      doubleTapAnimationSpeedStateProvider,
    );
    _zoomAnimationController = AnimationController(
      vsync: this,
      duration: ReaderMotion.stripDoubleTapZoom(doubleTapAnimationValue),
    );
    _zoomAnimationController.addListener(() {
      final t = _zoomAnimationController.value;
      final curveVal = _animCurve.transform(t);
      _scale =
          _animStartScale + (_animTargetScale - _animStartScale) * curveVal;
      _offset =
          Offset.lerp(_animStartOffset, _animTargetOffset, curveVal) ?? _offset;
      _updateMatrix();
    });
  }

  void _updateMatrix() {
    _transformNotifier.value = Matrix4.diagonal3Values(_scale, _scale, 1.0)
      ..setTranslationRaw(_offset.dx, _offset.dy, 0.0);
  }

  Duration _doubleTapAnimationDuration() => ReaderMotion.stripDoubleTapZoom(
    ref.read(doubleTapAnimationSpeedStateProvider),
  );

  /// Decelerating by default, as a double tap and a fling do: the strip
  /// leaves at the speed it was given.
  void _animateTo(
    double targetScale,
    Offset targetOffset, {
    Duration? duration,
    Curve curve = Curves.decelerate,
  }) {
    if (_zoomAnimationController.isAnimating) {
      _zoomAnimationController.stop();
    }
    _animStartScale = _scale;
    _animTargetScale = targetScale;
    _animStartOffset = _offset;
    _animTargetOffset = targetOffset;
    _animCurve = curve;

    _zoomAnimationController.duration =
        duration ?? _doubleTapAnimationDuration();
    _zoomAnimationController.forward(from: 0.0);
  }

  void _animateZoomToFocalPoint(double targetScale, Offset localFocalPoint) {
    final screenWidth = MediaQuery.of(context).size.width;
    final screenHeight = MediaQuery.of(context).size.height;

    final focalX = localFocalPoint.dx - screenWidth / 2;
    final focalY = localFocalPoint.dy - screenHeight / 2;

    double targetDx;
    double targetDy;

    if (targetScale <= 1.0) {
      targetDx = 0.0;
      targetDy = 0.0;
    } else {
      targetDx = focalX - (focalX - _offset.dx) * (targetScale / _scale);
      targetDy = focalY - (focalY - _offset.dy) * (targetScale / _scale);

      final maxDx = (screenWidth * (targetScale - 1)) / 2;
      final maxDy = (screenHeight * (targetScale - 1)) / 2;

      targetDx = targetDx.clamp(-maxDx, maxDx);
      targetDy = targetDy.clamp(-maxDy, maxDy);
    }

    _animateTo(targetScale, Offset(targetDx, targetDy));
  }

  void _handleScaleStart(ScaleStartDetails details) {
    if (_zoomAnimationController.isAnimating) {
      _zoomAnimationController.stop();
    }
    _baseScale = _scale;
    _baseOffset = _offset;
    _pinchStartFocalPoint = details.localFocalPoint;
    _lastGlobalFocalPoint = details.focalPoint;
    _previousPointerCount = details.pointerCount;
    if (details.pointerCount > 1) {
      _isQuickScaling = false;
    }
    _quickScaleLastDistance = -1.0;
  }

  void _handleScaleUpdate(ScaleUpdateDetails details) {
    if (_zoomAnimationController.isAnimating) return;

    // If unzoomed and only 1 pointer is touching, ignore scale updates so
    // that normal scrolling remains 100% native without matrix recalculation.
    if (_scale <= 1.01 && details.pointerCount <= 1 && !_isQuickScaling) {
      return;
    }

    if (details.pointerCount != _previousPointerCount) {
      _baseScale = _scale;
      _baseOffset = _offset;
      _pinchStartFocalPoint = details.localFocalPoint;
      _lastGlobalFocalPoint = details.focalPoint;
      _previousPointerCount = details.pointerCount;
    }

    final screenWidth = MediaQuery.of(context).size.width;
    final screenHeight = MediaQuery.of(context).size.height;
    final isVertical = widget.scrollDirection == Axis.vertical;

    double newScale = _scale;
    double newDx = _offset.dx;
    double newDy = _offset.dy;

    if (_isQuickScaling && _quickScaleCenter != null) {
      final double dy = details.localFocalPoint.dy;
      final double dist = (dy - _pinchStartFocalPoint.dy).abs() * 2 + 20;

      if (_quickScaleLastDistance < 0) _quickScaleLastDistance = dist;
      final bool isUpwards = dy < _quickScaleLastY;
      _quickScaleLastY = dy;

      final double spanDiff =
          (1 - (dist / _quickScaleLastDistance)).abs() * 0.5;
      if (spanDiff > 0.02) {
        final double multiplier = isUpwards ? (1 + spanDiff) : (1 - spanDiff);
        newScale = (_scale * multiplier).clamp(
          widget.zoomOutDisabled ? 1.0 : 0.5,
          5.0,
        );

        final focalX = _quickScaleCenter!.dx - screenWidth / 2;
        final focalY = _quickScaleCenter!.dy - screenHeight / 2;
        newDx = focalX - (focalX - _baseOffset.dx) * (newScale / _baseScale);
        newDy = focalY - (focalY - _baseOffset.dy) * (newScale / _baseScale);
      }
      _quickScaleLastDistance = dist;
    } else if (details.pointerCount > 1 && details.scale != 1.0) {
      newScale = (_baseScale * details.scale).clamp(
        widget.zoomOutDisabled ? 1.0 : 0.5,
        5.0,
      );

      final focalX = details.localFocalPoint.dx - screenWidth / 2;
      final focalY = details.localFocalPoint.dy - screenHeight / 2;
      newDx = focalX - (focalX - _baseOffset.dx) * (newScale / _baseScale);
      newDy = focalY - (focalY - _baseOffset.dy) * (newScale / _baseScale);
    } else if (details.pointerCount == 1 && !_isQuickScaling) {
      final globalDelta = details.focalPoint - _lastGlobalFocalPoint;
      _lastGlobalFocalPoint = details.focalPoint;
      final proposedOffset = _offset + globalDelta;

      final maxDx =
          (screenWidth * (_scale - 1).clamp(0.0, double.infinity)) / 2;
      final maxDy =
          (screenHeight * (_scale - 1).clamp(0.0, double.infinity)) / 2;

      final clampedOffset = Offset(
        proposedOffset.dx.clamp(-maxDx, maxDx),
        proposedOffset.dy.clamp(-maxDy, maxDy),
      );
      final overflow = proposedOffset - clampedOffset;
      newDx = clampedOffset.dx;
      newDy = clampedOffset.dy;

      final parentOverflow = isVertical ? overflow.dy : overflow.dx;
      if (parentOverflow != 0 && widget.scrollController.hasClients) {
        final target = (widget.scrollController.offset - parentOverflow).clamp(
          0.0,
          widget.scrollController.position.maxScrollExtent,
        );
        widget.scrollController.jumpTo(target);
      }
    }

    final maxDx = (screenWidth * (newScale - 1)) / 2;
    final maxDy = (screenHeight * (newScale - 1)) / 2;

    final clampedDx = newScale > 1.0 ? newDx.clamp(-maxDx, maxDx) : 0.0;
    final clampedDy = newScale > 1.0 ? newDy.clamp(-maxDy, maxDy) : 0.0;

    _scale = newScale;
    _offset = Offset(clampedDx, clampedDy);
    _updateMatrix();
  }

  void _handleScaleEnd(ScaleEndDetails details) {
    // A one-finger pan, not the end of a pinch or a double-tap-drag zoom.
    final wasPanning = _previousPointerCount == 1 && !_isQuickScaling;
    _isQuickScaling = false;

    // 1. Rebound spring if zoomed out below 1.0
    if (_scale < 1.0) {
      _animateTo(
        1.0,
        Offset.zero,
        duration: ShioriMotion.standard,
        curve: Curves.easeOutCubic,
      );
      return;
    }

    // 2. Fling inertia momentum if panning while zoomed
    if (_scale > 1.0) {
      final velocity = details.velocity.pixelsPerSecond;
      if (velocity.distance > 400) {
        final screenWidth = MediaQuery.of(context).size.width;
        final screenHeight = MediaQuery.of(context).size.height;
        final maxDx =
            (screenWidth * (_scale - 1).clamp(0.0, double.infinity)) / 2;
        final maxDy =
            (screenHeight * (_scale - 1).clamp(0.0, double.infinity)) / 2;

        final targetDx = (_offset.dx + velocity.dx * ReaderMotion.flingTravel)
            .clamp(-maxDx, maxDx);
        final targetDy = (_offset.dy + velocity.dy * ReaderMotion.flingTravel)
            .clamp(-maxDy, maxDy);

        if ((Offset(targetDx, targetDy) - _offset).distance > 8) {
          _animateTo(
            _scale,
            Offset(targetDx, targetDy),
            duration: ReaderMotion.flingDuration,
          );
        }

        // The drag scrolled the strip once the page met its edge; the
        // fling carries on the same way instead of stopping there.
        if (wasPanning) {
          final isVertical = widget.scrollDirection == Axis.vertical;
          final stripVelocity = stripFlingVelocity(
            offset: isVertical ? _offset.dy : _offset.dx,
            maxOffset: isVertical ? maxDy : maxDx,
            velocity: isVertical ? velocity.dy : velocity.dx,
          );
          if (stripVelocity != 0) {
            glideStrip(widget.scrollController, stripVelocity);
          }
        }
      }
    }
  }

  void _handleDoubleTapDown(TapDownDetails details) {
    _doubleTapPosition = details.localPosition;
    _isQuickScaling = true;
    _quickScaleLastY = details.localPosition.dy;
    _quickScaleLastDistance = -1.0;
    _quickScaleCenter = details.localPosition;
  }

  void _toggleScale(Offset localFocalPoint) {
    if (!widget.doubleTapZoomEnabled || !mounted) return;
    if (_zoomAnimationController.isAnimating) return;

    _isQuickScaling = false;

    if (_scale <= 1.05) {
      _animateZoomToFocalPoint(2.5, localFocalPoint);
    } else {
      _animateZoomToFocalPoint(1.0, localFocalPoint);
    }
  }

  @override
  void dispose() {
    _zoomAnimationController.dispose();
    _transformNotifier.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RawGestureDetector(
      behavior: HitTestBehavior.translucent,
      gestures: <Type, GestureRecognizerFactory>{
        WebtoonScaleGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<WebtoonScaleGestureRecognizer>(
              () => WebtoonScaleGestureRecognizer(),
              (instance) {
                instance.canPanCallback = () => _scale > 1.01;
                instance
                  ..onStart = _handleScaleStart
                  ..onUpdate = _handleScaleUpdate
                  ..onEnd = _handleScaleEnd;
              },
            ),
        if (widget.doubleTapZoomEnabled)
          DoubleTapGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<DoubleTapGestureRecognizer>(
                () => DoubleTapGestureRecognizer(),
                (instance) {
                  instance
                    ..onDoubleTapDown = _handleDoubleTapDown
                    ..onDoubleTap = () {
                      _toggleScale(_doubleTapPosition);
                    }
                    ..onDoubleTapCancel = () {
                      _isQuickScaling = false;
                    };
                },
              ),
      },
      child: ValueListenableBuilder<Matrix4>(
        valueListenable: _transformNotifier,
        child: widget.child,
        builder: (context, matrix, child) {
          return Transform(
            transform: matrix,
            alignment: Alignment.center,
            child: child,
          );
        },
      ),
    );
  }
}

/// One item of the scrolling view: a page, or the two pages of a spread.
class WebtoonItem extends ConsumerWidget {
  const WebtoonItem({
    super.key,
    required this.unit,
    required this.index,
    required this.spread,
    required this.horizontal,
    required this.gap,
    required this.backgroundColor,
    required this.onLongPressData,
    required this.onFailedToLoadImage,
    required this.onImageLoaded,
  });

  final List<UChapDataPreload> unit;

  /// Place of the first page in the reader's list of pages.
  final int index;
  final bool spread, horizontal, gap;
  final BackgroundColor backgroundColor;
  final Function(UChapDataPreload data) onLongPressData;
  final void Function(UChapDataPreload page, bool failed) onFailedToLoadImage;
  final void Function(int index, double width, double height) onImageLoaded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final page = unit.first;
    Widget item;
    if (spread) {
      item = DoublePageView.vertical(
        key: ValueKey(
          'double-${page.widgetKey(index)}-${unit.elementAtOrNull(1)?.widgetKey(index + 1) ?? "none"}',
        ),
        pages: [page, unit.elementAtOrNull(1)],
        backgroundColor: backgroundColor,
        onFailedToLoadImage: (failed) => onFailedToLoadImage(page, failed),
        onLongPressData: onLongPressData,
      );
    } else {
      final side = ref.watch(webtoonSidePaddingStateProvider);
      final rotate =
          ref.watch(dualPageRotateToFitStateProvider) &&
          page.loadedHeight != null &&
          (page.loadedWidth ?? 0) > page.loadedHeight!;
      item = Padding(
        key: ValueKey('single-${page.widgetKey(index)}'),
        padding: horizontal || UnfoldedPageGlitch.maybeWidthOf(context) != null // GLITCH
            ? EdgeInsets.zero
            : EdgeInsets.symmetric(
                horizontal: MediaQuery.sizeOf(context).width * side / 100,
              ),
        child: ImageViewVertical(
          data: page,
          failedToLoadImage: (failed) => onFailedToLoadImage(page, failed),
          onLongPressData: onLongPressData,
          isHorizontal: horizontal,
          rotation: !rotate
              ? 0
              : ref.watch(dualPageRotateToFitInvertStateProvider)
              ? 270
              : 90,
          onImageLoaded: (width, height) => onImageLoaded(index, width, height),
        ),
      );
    }
    if (!gap) return item;
    return Padding(
      padding: horizontal
          ? const EdgeInsets.only(right: ShioriSpace.s8)
          : const EdgeInsets.only(bottom: ShioriSpace.s8),
      child: item,
    );
  }
}
