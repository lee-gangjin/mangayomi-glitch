import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/glitch/providers/page_curl_glitch.dart';
import 'package:mangayomi/modules/manga/reader/subsampling_scale_image_view/src/subsampling_image_painter.dart';
import 'package:shiori/shiori.dart';

import 'page_curl_diagnostics_glitch.dart';
import 'subsampling_scale_image_view/src/source_rect_image_glitch.dart';

Rect curlMirrorRectGlitch(Rect rect, double width) =>
    Rect.fromLTRB(width - rect.right, rect.top, width - rect.left, rect.bottom);

Rect curlImageRectGlitch(
  Size image,
  Size view,
  BoxFit? fit,
  Alignment alignment,
) => alignment.inscribe(
  applyBoxFit(fit ?? BoxFit.scaleDown, image, view).destination,
  Offset.zero & view,
);

List<Rect> curlImageBoundsGlitch(RenderBox root) {
  final rects = <Rect>[];
  void visit(RenderObject object) {
    if (object is _RenderCurlOverlayGlitch) return;
    Rect? rect;
    if (object is RenderImage && object.image != null) {
      rect = curlImageRectGlitch(
        Size(
          object.image!.width / object.scale,
          object.image!.height / object.scale,
        ),
        object.size,
        object.fit,
        object.alignment.resolve(object.textDirection),
      );
    } else if (object is RenderSubsamplingImage) {
      final rotated = object.rotation == 90 || object.rotation == 270;
      rect =
          object.vTranslate &
          Size(
            (rotated ? object.sHeight : object.sWidth) * object.scale,
            (rotated ? object.sWidth : object.sHeight) * object.scale,
          );
    } else if (object is RenderCustomPaint &&
        object.painter is SourceRectPainterGlitch) {
      rect = Offset.zero & object.size;
    }
    if (rect != null && object is RenderBox) {
      rect = MatrixUtils.transformRect(
        object.getTransformTo(root),
        rect.intersect(Offset.zero & object.size),
      ).intersect(Offset.zero & root.size);
      if (!rect.isEmpty) rects.add(rect);
    } else {
      object.visitChildren(visit);
    }
  }

  root.visitChildren(visit);
  return rects;
}

bool pageCurlOnGlitch(
  BuildContext context,
  WidgetRef ref,
  Axis axis,
  bool zoomed,
) =>
    axis == Axis.horizontal &&
    !zoomed &&
    !ShioriMotion.reducedOf(context) &&
    (ref.watch(pageCurlProviderGlitch).asData?.value ?? false);

Rect curlSheetRectGlitch(
  Size size,
  List<Rect> images,
  bool spread,
  bool mirror,
) {
  var bounds = Rect.zero;
  for (var rect in images) {
    if (mirror) rect = curlMirrorRectGlitch(rect, size.width);
    if (spread && rect.left < size.width / 2) {
      rect = rect.expandToInclude(curlMirrorRectGlitch(rect, size.width));
    }
    bounds = bounds.isEmpty ? rect : bounds.expandToInclude(rect);
  }
  if (bounds.isEmpty) bounds = Offset.zero & size;
  return Rect.fromLTRB(
    spread ? size.width / 2 : bounds.left,
    bounds.top,
    bounds.right,
    bounds.bottom,
  );
}

typedef CurlFoldGlitch = ({
  Offset point,
  Offset normal,
  double radius,
  double spine,
  double sheet,
  double lift,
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
  double pivotY, {
  Rect? paper,
}) {
  paper ??= Offset.zero & size;
  final spine = spread ? size.width / 2 : paper.left;
  final sheet = paper.right - spine;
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
  final moved = ValueNotifier(0);
  ui.FragmentShader? shader;
  bool on = false;
  int? composited;
  int? _from;
  int? _pointer;
  double _grabY = 0;
  double _fingerY = 0;
  ({double tilt, double p, double y})? _released;
  PageCurlDiagnosticsGlitch? _diagnostics;

  (int, double)? get pair {
    if (!on || controller.positions.length != 1) return null;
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
    _fingerY = event.localPosition.dy;
    moved.value++;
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

  void rest(int index) {
    images.remove(index);
    if (pair != null) return;
    _diagnostics?.end();
    if (controller.positions.length == 1 &&
        controller.position.hasContentDimensions) {
      _from = controller.page?.round();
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
    required this.child,
  });

  final PageController controller;
  final int index;
  final bool on;
  final bool spread;
  final Widget child;

  @override
  State<PageCurlItemGlitch> createState() => _PageCurlItemGlitchState();
}

class _PageCurlItemGlitchState extends State<PageCurlItemGlitch> {
  final _snapshot = SnapshotController();
  late final _painter = _PageCurlPainterGlitch(this);
  late PageCurlGlitch _curl;
  List<Rect> _bounds = [];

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
        _curl.images.remove(old.index);
        _curl._items.remove(old.index);
        _curl._items[widget.index] = this;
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
    _curl._items[widget.index] = this;
    widget.controller.addListener(_sync);
    _curl.moved.addListener(_sync);
    if (widget.on) PageCurlGlitch.load();
    _sync();
  }

  void _detach(PageController controller, int index) {
    controller.removeListener(_sync);
    _curl.moved.removeListener(_sync);
    _curl.images.remove(index);
    _curl._items.remove(index);
    if (_curl._items.isEmpty) {
      _curl._diagnostics?.dispose();
      _curl._diagnostics = null;
    }
  }

  void _sync() {
    if (widget.on) PageCurlGlitch.load();
    final pair = _curl.pair;
    final turning =
        pair != null &&
        (widget.index == pair.$1 || widget.index == pair.$1 + 1);
    if (!widget.on || !PageCurlDiagnosticsGlitch.enabled()) {
      _curl._diagnostics?.dispose();
      _curl._diagnostics = null;
    } else if (turning) {
      final from = _curl._from ?? widget.controller.initialPage;
      (_curl._diagnostics ??= PageCurlDiagnosticsGlitch()).start(
        (pair.$1, from),
        previous: from > pair.$1,
        rtl: _curl.mirror,
        spread: widget.spread,
      );
    }
    if (!turning) _curl.rest(widget.index);
    _snapshot.allowSnapshotting = turning;
    if (turning) _painter.changed();
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: widget.on ? _curl.down : null,
    onPointerMove: widget.on ? _curl.move : null,
    onPointerUp: widget.on ? _up : null,
    onPointerCancel: widget.on ? _up : null,
    child: _snapshotWidget(),
  );

  Widget _snapshotWidget() {
    final child = SnapshotWidget(
      controller: _snapshot,
      mode: SnapshotMode.permissive,
      painter: _painter,
      child: widget.child,
    );
    return widget.on && PageCurlDiagnosticsGlitch.enabled()
        ? PageCurlCaptureGlitch(
            diagnostics: () => _curl._diagnostics,
            index: widget.index,
            child: child,
          )
        : child;
  }

  void _up(PointerEvent event) => _curl.up(
    event,
    mounted ? context.size ?? Size.zero : Size.zero,
    widget.spread,
  );
}

class _PageCurlPainterGlitch extends SnapshotPainter {
  _PageCurlPainterGlitch(this.state);

  final _PageCurlItemGlitchState state;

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
    if (!identical(curl.images[index], image)) {
      state._bounds = curlImageBoundsGlitch(
        state.context.findRenderObject()! as RenderBox,
      );
      if (state._bounds.isEmpty) state._bounds = [Offset.zero & size];
      curl._diagnostics?.captured(index);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final pair = curl.pair;
        if (pair != null) curl._items[pair.$1 + 1]?._painter.changed();
      });
    }
    curl.images[index] = image;
    final pair = curl.pair;
    if (pair != null && index == pair.$1 && curl.composited == index) return;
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
    final frame = curl.frame!;
    final p = frame.progress;
    final mirror = frame.mirror;
    final (tilt, pivot) = curl.tilt(size, spread, p);
    curl.composited = pair.$1;
    final paperRect = curlSheetRectGlitch(
      size,
      [
        ...curl._items[frame.sheet]!._bounds,
        ...curl._items[frame.under]!._bounds,
      ],
      spread,
      mirror,
    );
    final fold = curlFoldGlitch(size, spread, p, tilt, pivot, paper: paperRect);
    final background = state.context.shiori.color.ink0;
    final paper = ShioriNeutrals.light.ground;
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
      ..setFloat(18, paperRect.left)
      ..setFloat(19, paperRect.top)
      ..setFloat(20, paperRect.right)
      ..setFloat(21, paperRect.bottom)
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
    final root = owner.context.findRenderObject()! as RenderBox;
    void paintOverlays(RenderObject object) {
      if (object is _RenderCurlOverlayGlitch) {
        context.pushTransform(
          false,
          destination,
          object.getTransformTo(root),
          object.paintOverlay,
        );
      } else {
        object.visitChildren(paintOverlays);
      }
    }

    root.visitChildren(paintOverlays);
  }

  @override
  bool shouldRepaint(covariant SnapshotPainter oldDelegate) => false;
}

class PageCurlOverlayGlitch extends SingleChildRenderObjectWidget {
  const PageCurlOverlayGlitch({super.key, required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderCurlOverlayGlitch(
        context.findAncestorStateOfType<_PageCurlItemGlitchState>()?._curl,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderProxyBox renderObject,
  ) {
    (renderObject as _RenderCurlOverlayGlitch).curl = context
        .findAncestorStateOfType<_PageCurlItemGlitchState>()
        ?._curl;
  }
}

class _RenderCurlOverlayGlitch extends RenderProxyBox {
  _RenderCurlOverlayGlitch(this.curl);
  PageCurlGlitch? curl;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (curl?.pair == null || PageCurlGlitch.program == null) {
      super.paint(context, offset);
    }
  }

  void paintOverlay(PaintingContext context, Offset offset) =>
      super.paint(context, offset);
}
