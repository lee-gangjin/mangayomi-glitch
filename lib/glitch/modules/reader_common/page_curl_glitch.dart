import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/glitch/providers/page_curl_glitch.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/glitch/services/app_exit_glitch.dart';
import 'package:shiori/shiori.dart';

bool pageCurlOnGlitch(
  BuildContext context,
  WidgetRef ref,
  ReaderMode mode, {
  bool zoomed = false,
  bool novel = false,
}) =>
    ref.watch(readerTransitionGlitch(mode, novel: novel)) ==
        PageTransitionGlitch.flipbook &&
    !zoomed &&
    !ShioriMotion.reducedOf(context);

Rect curlSheetRectGlitch(Size size, bool spread) =>
    Rect.fromLTRB(spread ? size.width / 2 : 0, 0, size.width, size.height);

typedef CurlFoldGlitch = ({
  Offset point,
  Offset normal,
  double radius,
  double spine,
  double sheet,
  double lift,
  double reverse,
});

({int sheet, int under, double progress, bool mirror}) curlTurnGlitch(
  (int, double) pair,
  int from,
  bool reverse,
) {
  final (lo, p) = pair;
  final backward = from > lo;
  return (
    sheet: backward ? lo + 1 : lo,
    under: backward ? lo : lo + 1,
    progress: backward ? 1 - p : p,
    mirror: reverse != backward,
  );
}

CurlFoldGlitch curlFoldGlitch(
  Size size,
  bool spread,
  double p,
  double tilt,
  double pivotY, [
  bool faced = false,
]) {
  final paper = curlSheetRectGlitch(size, spread);
  final spine = paper.left;
  final sheet = paper.width;
  pivotY = pivotY.clamp(paper.top, paper.bottom);
  final rise = math.min(1.0, p / PageCurlGlitch.rise);
  final fall = math.min(1.0, (1 - p) / PageCurlGlitch.fall);
  final radius = sheet * PageCurlGlitch.radius * rise * (spread ? fall : 1);
  final fold = spread
      ? paper.right - p * sheet
      : paper.right * (1 - (p + p * p) / 2);
  final room = math.max(0.0, fold - spine);
  var slope = math.tan(tilt);
  slope = slope > 0
      ? math.min(slope, room / math.max(1.0, paper.bottom - pivotY))
      : math.max(slope, -room / math.max(1.0, pivotY - paper.top));
  final angle = math.atan(slope);
  final normal = Offset(math.cos(angle), math.sin(angle));
  return (
    point: Offset(fold, pivotY) - normal * (math.pi * radius / 2),
    normal: normal,
    radius: radius,
    spine: spine,
    sheet: sheet,
    lift: rise * fall,
    reverse: !spread
        ? 0
        : faced
        ? 1
        : 1 - fall,
  );
}

class PageCurlGlitch {
  PageCurlGlitch._(this.controller);

  static const double radius = 0.08;
  static const double rise = 0.15;
  static const double fall = 0.3;
  static const double cornerTilt = 0.42;
  static const double maxTilt = 0.78;
  static const double tiltIn = 0.1;
  static const double tiltSoft = 0.25;
  static const double settled = 1e-4;

  static final _of = Expando<PageCurlGlitch>();
  static PageCurlGlitch of(PageController controller) =>
      _of[controller] ??= PageCurlGlitch._(controller);

  static ui.FragmentProgram? program;
  static Future<void>? _loading;
  static Future<void> load() =>
      _loading ??= ui.FragmentProgram.fromAsset('shaders/page_curl_glitch.frag')
          .then((value) {
            program = value;
          }, onError: (_) {});

  static bool turn(PageController controller, int index) {
    if (!(_of[controller]?.on ?? false)) return false;
    controller.animateToPage(
      index,
      duration: ShioriMotion.readerCurl,
      curve: Curves.easeInOut,
    );
    return true;
  }

  final PageController controller;
  final images = <int, ui.Image>{};
  final _items = <int, _PageCurlItemGlitchState>{};
  ui.FragmentShader? shader;
  bool on = false;
  int? composited;
  int? _from;
  int? _pointer;
  double _grabY = 0;
  double _fingerY = 0;
  ({double tilt, double p, double y})? _released;

  (int, double)? get pair {
    if (AppExitGlitch.clearing.value ||
        !on ||
        controller.positions.length != 1) {
      return null;
    }
    final position = controller.position;
    if (!position.hasPixels ||
        !position.hasViewportDimension ||
        position.viewportDimension <= 0) {
      return null;
    }
    final page = position.pixels / position.viewportDimension;
    final lo = page.floor();
    final p = page - lo;
    return p < settled || p > 1 - settled ? null : (lo, p);
  }

  bool get mirror => controller.position.axisDirection == AxisDirection.left;

  ({int sheet, int under, double progress, bool mirror})? get frame {
    final turning = pair;
    return turning == null
        ? null
        : curlTurnGlitch(turning, _from ?? controller.initialPage, mirror);
  }

  void down(PointerDownEvent event) {
    _pointer = event.pointer;
    _grabY = _fingerY = event.localPosition.dy;
    _released = null;
  }

  void move(PointerMoveEvent event) {
    if (event.pointer != _pointer) return;
    if (_fingerY == event.localPosition.dy) return;
    _fingerY = event.localPosition.dy;
    // Horizontal progress already comes from the controller. Only the
    // compositing page needs a repaint for changes in vertical tilt.
    final turning = pair;
    if (turning != null) _items[turning.$1 + 1]?._painter.changed();
  }

  void up(PointerEvent event, Size size, bool spread) {
    if (event.pointer != _pointer) return;
    final turning = frame;
    if (turning != null && !size.isEmpty) {
      final (tilt, y) = this.tilt(size, spread, turning.progress);
      _released = (tilt: tilt, p: turning.progress, y: y);
    }
    _pointer = null;
  }

  void _release() {
    shader?.dispose();
    shader = null;
  }

  void _rest() {
    _release();
    if (controller.positions.length == 1 &&
        controller.position.hasContentDimensions) {
      final position = controller.position;
      _from = (position.pixels / position.viewportDimension).round();
    }
    composited = null;
    if (_pointer == null) _released = null;
  }

  (double, double) tilt(Size size, bool spread, double p) {
    final released = _released;
    if (_pointer != null) {
      final sheet = spread ? size.width / 2 : size.width;
      final travel = spread ? p * sheet : size.width * (p + p * p) / 2;
      final drag = math.atan2(_grabY - _fingerY, 2 * travel + sheet * tiltSoft);
      final corner = 2 * _grabY / size.height - 1;
      final bias = corner * corner.abs() * cornerTilt * (1 - p);
      return (
        ((drag + bias) * math.min(1.0, p / tiltIn)).clamp(-maxTilt, maxTilt),
        ((_grabY + _fingerY) / 2).clamp(0.0, size.height),
      );
    }
    if (released != null) {
      final left = math.min(
        p / math.max(settled, released.p),
        (1 - p) / math.max(settled, 1 - released.p),
      );
      return (released.tilt * math.min(1.0, left), released.y);
    }
    return (cornerTilt * (1 - p), size.height);
  }
}

class PageCurlItemGlitch extends StatefulWidget {
  const PageCurlItemGlitch({
    super.key,
    required this.controller,
    required this.index,
    required this.on,
    this.spread = false,
    this.paper,
    this.printed,
    required this.child,
  });

  final PageController controller;
  final int index;
  final bool on;
  final bool spread;

  /// A page of text paints no colour of its own: this fills it and the back of its sheet, which is otherwise paper white.
  final Color? paper;
  final bool Function(bool left)? printed;
  final Widget child;

  @override
  State<PageCurlItemGlitch> createState() => _PageCurlItemGlitchState();
}

class _PageCurlItemGlitchState extends State<PageCurlItemGlitch> {
  final _overlays = <_RenderCurlOverlayGlitch>{};
  final _snapshot = SnapshotController();
  late final _painter = _PageCurlPainterGlitch(this);
  late PageCurlGlitch _curl;

  @override
  void initState() {
    super.initState();
    _attach();
  }

  @override
  void didUpdateWidget(PageCurlItemGlitch old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      _detach(old.controller, old.index);
      _attach();
    } else {
      if (old.index != widget.index) {
        _leave(old.index);
        _take();
      }
      _curl.on = widget.on;
      _sync();
    }
  }

  @override
  void dispose() {
    _detach(widget.controller, widget.index);
    _snapshot.dispose();
    _painter.dispose();
    super.dispose();
  }

  void _attach() {
    _curl = PageCurlGlitch.of(widget.controller)..on = widget.on;
    _take();
    widget.controller.addListener(_sync);
    AppExitGlitch.clearing.addListener(_sync);
    _sync();
  }

  void _detach(PageController controller, int index) {
    controller.removeListener(_sync);
    AppExitGlitch.clearing.removeListener(_sync);
    _leave(index);
  }

  void _take() {
    if (!identical(_curl._items[widget.index], this)) {
      _curl.images.remove(widget.index);
    }
    _curl._items[widget.index] = this;
  }

  void _leave(int index) {
    if (!identical(_curl._items[index], this)) return;
    _curl._items.remove(index);
    _curl.images.remove(index);
    if (_curl._items.isEmpty) _curl._release();
  }

  void _sync() {
    if (widget.on && PageCurlGlitch.program == null) PageCurlGlitch.load();
    final pair = _curl.pair;
    final turning =
        pair != null &&
        (widget.index == pair.$1 || widget.index == pair.$1 + 1);
    if (!turning) {
      _curl.images.remove(widget.index);
      if (pair == null) _curl._rest();
    } else if (_snapshot.allowSnapshotting &&
        (widget.index != pair.$1 || !_painter.hidden)) {
      _painter.changed();
    }
    _snapshot.allowSnapshotting = turning;
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: widget.on ? _curl.down : null,
    onPointerMove: widget.on ? _curl.move : null,
    onPointerUp: widget.on ? _up : null,
    onPointerCancel: widget.on ? _up : null,
    child: SnapshotWidget(
      controller: _snapshot,
      mode: SnapshotMode.permissive,
      painter: _painter,
      child: widget.child,
    ),
  );

  void _up(PointerEvent event) => _curl.up(
    event,
    mounted ? context.size ?? Size.zero : Size.zero,
    widget.spread,
  );
}

class _PageCurlPainterGlitch extends SnapshotPainter {
  _PageCurlPainterGlitch(this.state);

  final _PageCurlItemGlitchState state;

  bool hidden = false;
  void changed() => notifyListeners();

  @override
  void paint(
    PaintingContext context,
    Offset offset,
    Size size,
    PaintingContextCallback painter,
  ) => painter(context, offset);

  @override
  void paintSnapshot(
    PaintingContext context,
    Offset offset,
    Size size,
    ui.Image image,
    Size sourceSize,
    double pixelRatio,
  ) {
    final curl = state._curl;
    final index = state.widget.index;
    final spread = state.widget.spread;
    final pair = curl.pair;
    if (!identical(curl.images[index], image)) {
      curl.images[index] = image;
      // Only a late lower snapshot needs a second pass on its neighbour.
      if (pair != null && index == pair.$1 && curl.images[index + 1] != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (identical(curl.images[index], image)) {
            curl._items[index + 1]?._painter.changed();
          }
        });
      }
    }
    hidden = pair != null && index == pair.$1 && curl.composited == index;
    if (hidden) return;
    final sheet = pair == null ? null : curl.images[pair.$1];
    final program = PageCurlGlitch.program;
    final canvas = context.canvas;
    final destination = pair == null
        ? offset
        : Offset(
            offset.dx + (curl.mirror ? 1 : -1) * (1 - pair.$2) * size.width,
            offset.dy,
          );
    final waiting =
        pair != null &&
        program != null &&
        sheet == null &&
        index == pair.$1 + 1 &&
        index == (curl._from ?? curl.controller.initialPage);
    if (pair == null ||
        index != pair.$1 + 1 ||
        sheet == null ||
        program == null) {
      canvas.drawImageRect(
        image,
        Offset.zero & sourceSize,
        (waiting ? destination : offset) & size,
        Paint()..filterQuality = FilterQuality.low,
      );
      if (waiting) {
        curl.composited = pair.$1;
        _paintOverlays(context, destination, curl);
      }
      return;
    }
    final frame = curlTurnGlitch(
      pair,
      curl._from ?? curl.controller.initialPage,
      curl.mirror,
    );
    final p = frame.progress;
    final mirror = frame.mirror;
    final (tilt, pivot) = curl.tilt(size, spread, p);
    curl.composited = pair.$1;
    final fold = curlFoldGlitch(
      size,
      spread,
      p,
      tilt,
      pivot,
      curl._items[frame.under]?.widget.printed?.call(!mirror) ?? false,
    );
    final background = state.widget.paper ?? state.context.shiori.color.ink0;
    final paper = state.widget.paper ?? ShioriNeutrals.light.ground;
    final shader = (curl.shader ??= program.fragmentShader())
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      ..setFloat(2, fold.point.dx)
      ..setFloat(3, fold.point.dy)
      ..setFloat(4, fold.normal.dx)
      ..setFloat(5, fold.normal.dy)
      ..setFloat(6, fold.radius)
      ..setFloat(7, fold.spine)
      ..setFloat(8, fold.sheet)
      ..setFloat(9, mirror ? 1 : 0)
      ..setFloat(10, spread ? 1 : 0)
      ..setFloat(11, fold.lift)
      ..setFloat(12, background.r)
      ..setFloat(13, background.g)
      ..setFloat(14, background.b)
      ..setFloat(15, paper.r)
      ..setFloat(16, paper.g)
      ..setFloat(17, paper.b)
      ..setFloat(18, fold.spine)
      ..setFloat(19, 0)
      ..setFloat(20, size.width)
      ..setFloat(21, size.height)
      ..setFloat(22, fold.reverse)
      ..setImageSampler(0, curl.images[frame.sheet]!)
      ..setImageSampler(1, curl.images[frame.under]!);
    canvas
      ..save()
      ..translate(destination.dx, destination.dy)
      ..drawRect(Offset.zero & size, Paint()..shader = shader)
      ..restore();
    _paintOverlays(context, destination, curl);
  }

  void _paintOverlays(
    PaintingContext context,
    Offset destination,
    PageCurlGlitch curl,
  ) {
    final owner =
        curl._items[curl._from ?? curl.controller.initialPage] ??
        curl._items[curl.frame!.sheet]!;
    if (owner._overlays.isEmpty) return;
    final root = owner.context.findRenderObject()!;
    for (final overlay in owner._overlays) {
      context.pushTransform(
        false,
        destination,
        overlay.getTransformTo(root),
        overlay.paintOverlay,
      );
    }
  }

  @override
  bool shouldRepaint(covariant SnapshotPainter oldDelegate) => false;
}

class PageCurlOverlayGlitch extends SingleChildRenderObjectWidget {
  const PageCurlOverlayGlitch({super.key, required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderCurlOverlayGlitch(
        context.findAncestorStateOfType<_PageCurlItemGlitchState>(),
      );

  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderProxyBox renderObject,
  ) {
    (renderObject as _RenderCurlOverlayGlitch).item = context
        .findAncestorStateOfType<_PageCurlItemGlitchState>();
  }
}

class _RenderCurlOverlayGlitch extends RenderProxyBox {
  _RenderCurlOverlayGlitch(this._owner);
  _PageCurlItemGlitchState? _owner;

  set item(_PageCurlItemGlitchState? value) {
    if (identical(_owner, value)) return;
    _owner?._overlays.remove(this);
    _owner = value;
    if (attached) _owner?._overlays.add(this);
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _owner?._overlays.add(this);
  }

  @override
  void detach() {
    _owner?._overlays.remove(this);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_owner?._curl.pair == null || PageCurlGlitch.program == null) {
      super.paint(context, offset);
    }
  }

  void paintOverlay(PaintingContext context, Offset offset) =>
      super.paint(context, offset);
}
