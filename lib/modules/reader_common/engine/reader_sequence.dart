import 'dart:math';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:mangayomi/glitch/modules/reader_common/page_curl_glitch.dart';
import 'package:mangayomi/glitch/modules/reader_common/reader_motion_glitch.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/modules/reader_common/engine/reader_page_controller.dart';
import 'package:shiori/shiori.dart';
import 'package:super_sliver_list/super_sliver_list.dart';

enum ReaderItemKind { page, boundary, loading, blocked, end }

typedef ReaderItem = ({int chapter, ReaderItemKind kind, int part});

class ReaderAnchor {
  const ReaderAnchor(this.item, this.pixel, [this.inner, this.extent = 0]);
  final ReaderItem item;
  final double pixel;
  final Object? inner;

  final double extent;
}

class ReaderEntry {
  ReaderEntry(this.chapter);
  final Chapter chapter;
  Object? error;
  bool pending = false, confirmed = false;

  bool reached = false;
  bool? blocked;

  bool up = false;
  void dispose() {}
}

class _Strip {
  final list = ListController();
}

class _Keep extends SingleChildRenderObjectWidget {
  const _Keep({super.key, required this.shift, super.child});
  final double Function(double made) shift;
  @override
  RenderObject createRenderObject(BuildContext context) => _RenderKeep(shift);
}

class _RenderKeep extends RenderProxySliver {
  _RenderKeep(this.shift);
  final double Function(double made) shift;
  @override
  void performLayout() {
    super.performLayout();
    final sign = constraints.growthDirection == GrowthDirection.forward
        ? 1
        : -1;
    final own = geometry!.scrollOffsetCorrection;
    final by = shift(sign * (own ?? 0));
    if (own == null && by != 0) {
      geometry = SliverGeometry(scrollOffsetCorrection: sign * by);
    }
  }
}

///
abstract class ReaderSequence<E extends ReaderEntry> extends ChangeNotifier {
  BuildContext get context;
  bool get mounted;
  bool get dragging;
  Chapter get current;
  ScrollController get scroll;
  ReaderPageController get pages;
  List<Chapter> readingList();
  bool get skipBoundary;

  bool get skipEnd => skipBoundary;
  bool get reverse;
  Axis get axis;
  bool get turnAnimated;

  Color? get paper => null;

  bool get zoomed => false;

  bool get neighbours => false;

  bool get followsScroll => false;

  bool get byItem => false;
  ScrollPhysics get scrollPhysics => const BouncingScrollPhysics();
  ScrollCacheExtent? get cacheExtent => null;

  double get extent => axis == Axis.horizontal ? width : height;

  E create(Chapter chapter);
  void prepare(E entry);

  int? count(E entry);
  bool missingBefore(E entry);
  double estimate(E entry, int part);
  double progressAt(E entry, int part);
  Object layoutKey(BuildContext context);
  Widget page(BuildContext context, E entry, int part);
  Widget boundary(BuildContext context, E entry, ReaderItemKind kind);
  bool printed(E entry, int part, bool left) => false;
  List<Widget> companions(List<E> queue) => const [];

  Widget sheet(BuildContext context, ReaderItem? item, Widget child) => child;
  ReaderAnchor pin(ReaderAnchor anchor) => anchor;
  int? partFor(ReaderAnchor anchor) => null;
  void align(ReaderAnchor anchor, ReaderItem item) {}
  void activate(E entry);
  void report(E entry, int part, double progress);
  void placed() {}
  void released(E entry) {}

  final entries = <int, E>{};
  List<ReaderItem> items = [];
  var _byChapter = <int, List<ReaderItem>>{};
  List<Chapter> chapters = [];
  final keys = <ReaderItem, GlobalKey>{};
  final _strips = <int, _Strip>{};
  final _order = <int?, int>{};
  int? _orderedFor;
  int order(int? id) => _order[id] ?? -1;
  int get active => current.id!;

  bool initialized = false, restoring = false, disposed = false;
  bool continuous = true, spread = false, curl = false;

  bool forward = true;
  double width = 0, height = 0;
  Size _inside = Size.zero;
  final _viewKey = GlobalKey();
  BuildContext? layoutContext;
  Object? revision, _layout;

  ReaderAnchor? layoutAnchor;

  bool get relaying => entries.values.any((e) => e.pending);
  int? destination;
  double _destinationProgress = 0;
  bool _destinationAnimate = false;
  bool _scheduled = false, _restorePending = false, _placed = false;
  bool _wanted = false, _flew = false;
  ReaderAnchor? _pendingAnchor, _restoringAnchor;
  List<E> _queue = [];

  bool laid(E? entry) => entry != null && count(entry) != null;
  bool get ready => laid(entries[active]);

  bool get turning => continuous
      ? _held
      : pages.hasClients && pages.position.isScrollingNotifier.value;
  bool _held = false;
  int get _page => ((pages.page ?? 0) + pages.lead).round();

  @override
  void dispose() {
    disposed = true;
    for (final entry in entries.values) {
      entry.dispose();
    }
    for (final strip in _strips.values) {
      strip.list.dispose();
    }
    super.dispose();
  }

  void rebuild() {
    _wanted = true;
    _schedule();
  }

  void _schedule() {
    if (_scheduled || disposed) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      final wanted = _wanted;
      _wanted = false;
      if (!disposed && mounted && (wanted || _stale)) notifyListeners();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  bool get _stale {
    if (_flew || !initialized || _orderedFor != active) return true;
    if (destination != null && laid(entries[destination])) return true;
    if (dragging) return false;
    final at = order(active);
    return entries.keys.any(
      (id) =>
          id != active &&
          id != destination &&
          (at < 0 || !_order.containsKey(id) || (order(id) - at).abs() > 1),
    );
  }

  void relaid(E entry) {
    final old = _strips.remove(entry.chapter.id);
    if (old != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => old.list.dispose());
    }
  }

  E hold(Chapter chapter) => entries.putIfAbsent(chapter.id!, () {
    final at = order(chapter.id);
    final before = entries.values.where((e) => order(e.chapter.id) < at);
    final after = entries.values.where((e) => order(e.chapter.id) > at);
    return create(chapter)
      ..up =
          before.every((e) => e.up) &&
          (after.any((e) => e.up) || (before.isEmpty && after.isNotEmpty));
  });

  List<ReaderItem> _own(int id) => _byChapter[id] ?? const [];

  void _reach(E entry) {
    if (entry.reached) return;
    entry.reached = true;
    _queue = [..._queue, entry];
    prepare(entry);
    rebuild();
  }

  void _approach([_ScrollGeometry<E>? geometry]) {
    if (!initialized || restoring || entries.values.every((e) => e.reached)) {
      return;
    }
    final own = _own(active);
    final first = own.indexWhere((i) => i.kind == ReaderItemKind.page);
    if (first < 0) return;
    final end =
        own.lastIndexWhere((i) => i.kind == ReaderItemKind.page) +
        (skipBoundary ? 0 : 1);
    double before, after;
    if (continuous) {
      final tops = scroll.hasClients
          ? geometry?.tops(active) ?? _tops(active)
          : null;
      if (tops == null) return;
      before = scroll.offset - tops[first];
      after = tops[end] - scroll.offset - extent;
    } else {
      if (!pages.hasClients) return;
      final at = (pages.page ?? 0) + pages.lead - items.indexOf(own.first);
      before = at - first;
      after = end - 1 - at;
    }
    for (final entry in entries.values.toList()) {
      final by = order(entry.chapter.id) - order(active);
      if (by.abs() == 1 &&
          entry.blocked != true &&
          (by < 0 ? before : after) < 0) {
        _reach(entry);
      }
    }
  }

  List<double> _extents(E entry) {
    final own = _own(entry.chapter.id!);
    final list = _strips[entry.chapter.id]?.list;
    final known =
        list != null && list.isAttached && list.numberOfItems == own.length;
    return [
      for (final (i, item) in own.indexed)
        known
            ? list.extentForIndex(entry.up ? own.length - 1 - i : i).$1
            : item.kind == ReaderItemKind.page
            ? estimate(entry, item.part)
            : extent,
    ];
  }

  List<double>? _tops(int id, [_ScrollGeometry<E>? geometry]) {
    final entry = entries[id];
    if (entry == null) return null;
    List<double> sizes(E e) => geometry?.extents(e) ?? _extents(e);
    double length(E e) => sizes(e).fold(0.0, (a, b) => a + b);
    final at = order(id);
    var top = 0.0;
    for (final other in entries.values) {
      final nearer = entry.up
          ? order(other.chapter.id) > at
          : order(other.chapter.id) < at;
      if (other.up == entry.up && nearer) top += length(other);
    }
    if (entry.up) top = -(top + length(entry));
    return [
      for (final extent in [...sizes(entry), 0.0]) (top += extent) - extent,
    ];
  }

  double? _edge(ReaderItem? item) {
    if (item == null) return null;
    if (!continuous) {
      final index = items.indexOf(item);
      return index < 0 ? null : index * pages.position.viewportDimension;
    }
    final index = _own(item.chapter).indexOf(item);
    final tops = index < 0 ? null : _tops(item.chapter);
    return tops?[entries[item.chapter]!.up ? index + 1 : index];
  }

  (double, double)? _place(ReaderItem? item) {
    final index = item != null && continuous
        ? _own(item.chapter).indexOf(item)
        : -1;
    final tops = index < 0 ? null : _tops(item!.chapter);
    return tops == null ? null : (tops[index], tops[index + 1] - tops[index]);
  }

  (double, double)? span(int id) => _span(id, null);
  (double, double)? _span(int id, _ScrollGeometry<E>? geometry) {
    final tops = geometry?.tops(id) ?? _tops(id);
    final own = _own(id);
    final first = own.indexWhere((i) => i.kind == ReaderItemKind.page);
    final last = own.lastIndexWhere((i) => i.kind == ReaderItemKind.page);
    if (tops == null || first < 0) return null;
    return (tops[first], tops[last + 1] - tops[first]);
  }

  List<E> get _ordered => entries.values.toList()
    ..sort((a, b) {
      if (a.up != b.up) return a.up ? -1 : 1;
      return order(a.chapter.id).compareTo(order(b.chapter.id));
    });

  ReaderAnchor? capture({bool exact = false}) {
    if (restoring && _restoringAnchor != null) return _restoringAnchor;
    if (!initialized || items.isEmpty) return null;
    final anchor = continuous
        ? _under()
        : pages.hasClients
        ? ReaderAnchor(items[_page.clamp(0, items.length - 1)], 0)
        : null;
    return anchor == null || !exact ? anchor : pin(anchor);
  }

  ReaderAnchor? _under([_ScrollGeometry<E>? geometry]) {
    if (!scroll.hasClients) return null;
    ReaderAnchor? anchor;
    final offset = scroll.offset;
    for (final entry in _ordered) {
      final own = _own(entry.chapter.id!);
      final tops = own.isEmpty
          ? null
          : geometry?.tops(entry.chapter.id!) ?? _tops(entry.chapter.id!);
      if (tops == null) continue;
      ReaderAnchor inside(int at) => ReaderAnchor(
        own[at],
        offset - tops[at],
        null,
        tops[at + 1] - tops[at],
      );
      anchor ??= inside(0);
      if (offset < tops.first) break;
      final at = tops.lastIndexWhere((top) => top <= offset);
      anchor = inside(min(at, own.length - 1));
      if (offset < tops.last) break;
    }
    return anchor;
  }

  void _scrollUpdated() {
    final geometry = _ScrollGeometry(this);
    _stand(geometry);
    _approach(geometry);
    if (followsScroll) _positionChanged(null, geometry);
  }

  (ReaderItem, double)? _stood;

  double _made = 0;

  void _stand([_ScrollGeometry<E>? geometry]) {
    final under = _under(geometry);
    _stood = under == null ? null : (under.item, scroll.offset - under.pixel);
    _made = 0;
  }

  double _shift(double made) {
    _made += made;
    if (made != 0) return 0;
    final stood = _stood;
    final top = stood == null ? null : _place(stood.$1)?.$1;
    if (top == null) {
      _stand();
      return 0;
    }
    final by = top - stood!.$2 - _made;
    _stood = (stood.$1, top);
    _made = 0;
    return by.abs() < Tolerance.defaultTolerance.distance ? 0 : by;
  }

  ReaderItem? _resolve(ReaderItem item, [int? part]) {
    final entry = entries[item.chapter];
    final pages = entry == null ? null : count(entry);
    if (pages == null) return items.contains(item) ? item : null;
    if (item.kind != ReaderItemKind.page && part == null) {
      if (item.kind != ReaderItemKind.loading) {
        return items.contains(item) ? item : null;
      }
      part = order(item.chapter) < order(active) ? pages - 1 : 0;
    }
    return (
      chapter: item.chapter,
      kind: ReaderItemKind.page,
      part: (part ?? item.part).clamp(0, max(0, pages - 1)),
    );
  }

  void restoreAfterBuild(ReaderAnchor? anchor) {
    if (restoring) {
      _restorePending = true;
      _pendingAnchor ??= _restoringAnchor ?? anchor;
      return;
    }
    restoring = true;
    _restoringAnchor = anchor;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (disposed || !mounted) return;
      if (dragging) {
        restoring = _restorePending = false;
        _pendingAnchor = _restoringAnchor = null;
        if (!_placed) notifyListeners();
        _placed = true;
        return;
      }
      int? arrived;
      if (!initialized || destination != null) {
        final id = destination ?? active;
        if (laid(entries[id])) {
          _jump(
            id,
            destination == null ? openingProgress : _destinationProgress,
            animate: _destinationAnimate,
          );
          arrived = id;
          initialized = true;
        }
      } else if (anchor != null) {
        final item = _resolve(anchor.item, partFor(anchor));
        if (item != null && items.contains(item)) {
          final extent = anchor.extent > 0 ? _place(item)?.$2 : null;
          reveal(
            item,
            pixel: extent == null
                ? anchor.pixel
                : anchor.pixel * extent / anchor.extent,
          );
          align(anchor, item);
        }
      }
      if (_placed != (initialized && ready)) {
        _placed = !_placed;
        notifyListeners();
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (disposed || !mounted) return;
        if (_restorePending) {
          _restorePending = restoring = false;
          final pending = _pendingAnchor;
          _pendingAnchor = null;
          restoreAfterBuild(pending);
          WidgetsBinding.instance.ensureVisualUpdate(); // GLITCH
          return;
        }
        if (destination == arrived) destination = null;
        restoring = false;
        _restoringAnchor = null;
        positionChanged();
        if (initialized) placed();
        if (destination != null) rebuild();
      });
      WidgetsBinding.instance.ensureVisualUpdate();
    });
  }

  double get openingProgress;

  void reveal(ReaderItem item, {double pixel = 0, bool animate = false}) {
    final motion = animate && !ShioriMotion.reducedOf(context);
    if (continuous) {
      final at = _place(item)?.$1;
      if (at == null || !scroll.hasClients) return;
      if (motion) {
        scroll.animateTo(
          at,
          duration: ShioriMotion.readerTurn,
          curve: ShioriMotion.readerCurve,
        );
      } else {
        scroll.jumpTo(at + pixel);
      }
    } else if (pages.hasClients && items.contains(item)) {
      final local = items.indexOf(item) - pages.lead;
      if (motion) {
        pages.animateToPage(
          local,
          duration: ShioriMotion.readerTurn,
          curve: ShioriMotion.readerCurve,
        );
      } else {
        pages.jumpToPage(local);
      }
    }
  }

  void jump(int id, double progress, {bool animate = false}) {
    if (!dragging && !restoring) {
      _jump(id, progress, animate: animate);
      return;
    }
    destination = id;
    _destinationProgress = progress;
    _destinationAnimate = animate;
    final position = continuous ? scroll : pages;
    if (dragging && position.hasClients) position.jumpTo(position.offset);
    restoreAfterBuild(null);
  }

  void _jump(int id, double progress, {bool animate = false}) {
    final entry = entries[id];
    if (!laid(entry)) return;
    layoutAnchor = null;
    final first = (chapter: id, kind: ReaderItemKind.page, part: 0);
    if (continuous && !byItem) {
      final span = this.span(id);
      if (span == null || !scroll.hasClients) return;
      final target = max(0.0, span.$2 - extent) * progress.clamp(0, 1);
      if (animate && target == 0) {
        reveal(first, animate: true);
      } else {
        scroll.jumpTo(span.$1 + target);
      }
      return;
    }
    var part = 0;
    while (part + 1 < count(entry!)! &&
        progressAt(entry, part + 1) <= progress + 1e-9) {
      part++;
    }
    reveal((
      chapter: id,
      kind: ReaderItemKind.page,
      part: part,
    ), animate: animate);
  }

  void turn(bool forward) {
    if (continuous) {
      final index = items.indexOf(capture()?.item ?? items.first);
      final next = items.elementAtOrNull(index + (forward ? 1 : -1));
      if (index >= 0 && next != null) reveal(next, animate: turnAnimated);
      return;
    }
    if (!pages.hasClients) return;
    final index = _page + (forward ? 1 : -1);
    if (index < 0 || index >= items.length) return;
    GlitchReaderMotion.turnPage(
      pages,
      index - pages.lead,
      animate: turnAnimated,
    );
  }

  void settled() {
    WidgetsBinding.instance.addPostFrameCallback((_) => positionChanged());
    _schedule();
  }

  void cancelNavigation() {
    layoutAnchor = null;
    destination = null;
  }

  Future<void> go(Chapter target, {double progress = 0}) async {
    if (disposed || destination == target.id) return;
    destination = null;
    _reach(hold(target)..confirmed = true);
    if (laid(entries[target.id])) {
      jump(
        target.id!,
        progress,
        animate: (order(target.id) - order(active)).abs() <= 1,
      );
      return;
    }
    destination = target.id;
    _destinationProgress = progress;
    _destinationAnimate = false;
    rebuild();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (disposed || destination != target.id) return;
      reveal((
        chapter: target.id!,
        kind: ReaderItemKind.loading,
        part: 0,
      ), animate: true);
    });
  }

  void positionChanged([int? page]) => _positionChanged(page, null);

  void _positionChanged(int? page, _ScrollGeometry<E>? shared) {
    if (disposed ||
        restoring ||
        destination != null ||
        !initialized ||
        items.isEmpty) {
      return;
    }
    var geometry = shared ?? (continuous ? _ScrollGeometry(this) : null);
    var item = page == null
        ? (continuous ? _under(geometry) : capture())?.item
        : page >= 0 && page < items.length
        ? items[page]
        : null;
    if (item == null) return;
    if (shared == null) _approach(geometry);
    if (item.kind != ReaderItemKind.page) {
      final at = items.indexOf(item);
      final held = entries[active];
      final pages = held == null ? null : count(held);
      final ended = item.kind == ReaderItemKind.end
          ? item.chapter
          : at > 0
          ? items[at - 1].chapter
          : null;
      if (ended == active && pages != null) {
        item = (chapter: active, kind: ReaderItemKind.page, part: pages - 1);
      } else if (at == 0 && item.chapter != active) {
        item = (chapter: item.chapter, kind: ReaderItemKind.page, part: 0);
      } else {
        return;
      }
    }
    final entry = entries[item.chapter];
    if (!laid(entry)) return;
    if (item.chapter != active) {
      if (turning) return;
      forward = order(item.chapter) > order(active);
      activate(entry!);
      geometry = null;
      rebuild();
    }
    double progress;
    if (continuous) {
      final span = scroll.hasClients ? _span(active, geometry) : null;
      if (span == null) return;
      progress = ((scroll.offset - span.$1) / max(1.0, span.$2 - extent)).clamp(
        0,
        1,
      );
    } else {
      pages.lead = max(0, items.indexOf(item) - item.part);
      progress = progressAt(entry!, item.part);
    }
    report(entry!, item.part, progress);
  }

  Widget build({
    required Object layoutRevision,
    required bool paged,
    required bool spread,
    required bool curl,
  }) {
    _layout = layoutRevision;
    return ListenableBuilder(
      listenable: this,
      builder: (context, _) {
        if (continuous == paged) _spot();
        return _sheeted(context, paged, (context) {
          layoutContext = context;
          final next = (
            _layout,
            layoutKey(context),
            _inside.width,
            _inside.height,
            paged,
            spread,
          );
          final changed = revision != next;
          if (changed && continuous != paged) _spot();
          final position = paged ? pages : scroll;
          final held = continuous != paged && initialized && position.hasClients
              ? capture()?.item
              : null;
          final before = _edge(held);
          if (continuous == paged) {
            _placed = false;
            _stood = null;
          }
          width = _inside.width;
          height = _inside.height;
          continuous = !paged;
          this.spread = spread;
          this.curl = curl;
          revision = next;
          final flying = paged && !changed && !dragging && turning;
          _flew = flying;
          if (!flying) _hold();
          if (changed) {
            for (final entry in _queue) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!disposed) prepare(entry);
              });
            }
          }
          if (!flying) _arrange();
          final after = held == null ? null : _edge(_resolve(held));
          if (before != null && after != null && after != before) {
            position.position.correctBy(after - before);
            _made += after - before;
          }
          if (changed ||
              !initialized ||
              (!flying && destination != null && laid(entries[destination]))) {
            restoreAfterBuild(changed ? layoutAnchor : null);
          }
          return Stack(
            fit: StackFit.expand,
            children: [
              if (ready) paged ? _paged() : _scrolling(),
              if (!ready || !_placed) _cover(context, paged),
              ...companions(_queue),
            ],
          );
        });
      },
    );
  }

  void _spot() {
    if (!relaying) layoutAnchor = null;
    layoutAnchor ??= capture(exact: true);
  }

  Widget _cover(BuildContext context, bool paged) {
    final cover = boundary(context, entries[active]!, ReaderItemKind.loading);
    return paged
        ? sheet(context, (
            chapter: active,
            kind: ReaderItemKind.loading,
            part: 0,
          ), _room(cover))
        : cover;
  }

  Widget _room(Widget child) => LayoutBuilder(
    builder: (context, constraints) {
      if (_inside != constraints.biggest) {
        _inside = constraints.biggest;
        rebuild();
      }
      return child;
    },
  );

  Widget _sheeted(BuildContext context, bool paged, WidgetBuilder view) {
    final laid = LayoutBuilder(
      key: _viewKey,
      builder: (context, constraints) {
        if (!paged) _inside = constraints.biggest;
        return view(context);
      },
    );
    return paged ? laid : sheet(context, null, laid);
  }

  void _hold() {
    if (_orderedFor != active) {
      if (_orderedFor != null && !continuous && skipBoundary) {
        // GLITCH
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!disposed && mounted) _approach();
        });
      }
      _orderedFor = active;
      chapters = readingList();
      _order
        ..clear()
        ..addAll({for (final (i, c) in chapters.indexed) c.id: i});
      for (final entry in entries.values) {
        entry.blocked = null;
      }
    }
    final at = order(active);
    hold(current).reached = true;
    final nearby = at < 0
        ? <Chapter>[]
        : chapters.sublist(max(0, at - 1), min(chapters.length, at + 2));
    nearby.forEach(hold);
    final retained = {active, ...nearby.map((c) => c.id), ?destination};
    for (final id in entries.keys.toList()) {
      if (dragging || retained.contains(id)) continue;
      final entry = entries.remove(id)!..dispose();
      relaid(entry);
      released(entry);
    }
    _queue = entries.values.where((e) => e.reached).toList()
      ..sort((a, b) {
        int rank(E e) => e.chapter.id == active
            ? 0
            : (order(e.chapter.id) > at) == forward
            ? 1
            : 2;
        return rank(a).compareTo(rank(b));
      });
  }

  void _arrange() {
    final at = order(active);
    final old = items;
    final next = <ReaderItem>[];
    final grouped = <int, List<ReaderItem>>{};
    for (final entry in _ordered) {
      final id = entry.chapter.id!;
      final own = grouped[id] = <ReaderItem>[];
      void add(ReaderItemKind kind, [int part = 0]) {
        final item = (chapter: id, kind: kind, part: part);
        next.add(item);
        own.add(item);
      }

      if (!entry.confirmed &&
          order(id) > at &&
          (entry.blocked ??= missingBefore(entry))) {
        add(ReaderItemKind.blocked);
        continue;
      }
      if (order(id) > 0 && !skipBoundary) add(ReaderItemKind.boundary);
      final pages = count(entry);
      for (var i = 0; i < (pages ?? 0); i++) {
        add(ReaderItemKind.page, i);
      }
      if (pages == null || entry.error != null) add(ReaderItemKind.loading);
      if (id == chapters.lastOrNull?.id && !skipEnd) {
        add(ReaderItemKind.end);
      }
    }
    items = next;
    final previous = _byChapter;
    _byChapter = grouped;
    for (final id in entries.keys) {
      final before = previous[id] ?? const [];
      if (before.isNotEmpty && !_same(before, _own(id))) relaid(entries[id]!);
    }
    if (_same(old, items)) return;
    keys.removeWhere((item, _) => !items.contains(item));
    final first = items.indexOf((
      chapter: active,
      kind: ReaderItemKind.page,
      part: 0,
    ));
    if (!continuous && first >= 0) pages.lead = first;
  }

  bool _same(List<ReaderItem> a, List<ReaderItem> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  Widget _item(BuildContext context, ReaderItem item, [int? pageIndex]) {
    final entry = entries[item.chapter]!;
    final isPage = item.kind == ReaderItemKind.page;
    final child = isPage
        ? page(context, entry, item.part)
        : boundary(context, entry, item.kind);
    return KeyedSubtree(
      key: keys.putIfAbsent(item, GlobalKey.new),
      child: pageIndex == null
          ? (isPage
                ? child
                : SizedBox(
                    width: axis == Axis.horizontal ? width : null,
                    height: axis == Axis.horizontal ? null : height,
                    child: child,
                  ))
          : PageCurlItemGlitch(
              controller: pages,
              index: pageIndex,
              on: curl,
              spread: spread,
              paper: paper,
              printed: isPage && spread
                  ? (left) => printed(entry, item.part, left)
                  : null,
              child: sheet(context, item, _room(child)),
            ),
    );
  }

  Widget _paged() => NotificationListener<ScrollUpdateNotification>(
    onNotification: (notification) {
      if (notification.depth == 0) _approach();
      return false;
    },
    child: PageView.builder(
      controller: pages,
      reverse: reverse,
      scrollDirection: axis,
      pageSnapping: false,
      allowImplicitScrolling: neighbours,
      physics: GlitchReaderMotion.pagePhysics(
        zoomed: zoomed,
        curl: curl,
        instant: !turnAnimated,
      ),
      itemCount: items.length,
      onPageChanged: positionChanged,
      findChildIndexCallback: (key) {
        final index = items.indexWhere((item) => keys[item] == key);
        return index < 0 ? null : index;
      },
      itemBuilder: (context, index) => _item(context, items[index], index),
    ),
  );

  static const _origin = ValueKey('reader-origin');

  Widget _strip(E entry) {
    final own = _own(entry.chapter.id!);
    final strip = _strips.putIfAbsent(entry.chapter.id!, _Strip.new);
    ReaderItem at(int index) => own[entry.up ? own.length - 1 - index : index];
    return _Keep(
      key: ObjectKey(strip),
      shift: _shift,
      child: SuperSliverList.builder(
        listController: strip.list,
        addAutomaticKeepAlives: false,
        findChildIndexCallback: (key) {
          final index = own.indexWhere((item) => keys[item] == key);
          return index < 0
              ? null
              : entry.up
              ? own.length - 1 - index
              : index;
        },
        extentEstimation: (index, _) {
          if (index == null) return 0;
          final item = at(index);
          return item.kind == ReaderItemKind.page
              ? estimate(entry, item.part)
              : extent;
        },
        itemCount: own.length,
        itemBuilder: (context, index) => _item(context, at(index)),
      ),
    );
  }

  Widget _scrolling() {
    final ordered = _ordered;
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (notification) {
        if (notification.depth == 0) positionChanged();
        return false;
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification.depth != 0) return false;
          final was = _held;
          _held = switch (notification) {
            ScrollStartNotification(:final dragDetails) => dragDetails != null,
            ScrollUpdateNotification(:final dragDetails) => dragDetails != null,
            ScrollEndNotification() => false,
            _ => _held,
          };
          if (was && !_held) positionChanged();
          if (notification is ScrollUpdateNotification) {
            _scrollUpdated();
          }
          return false;
        },
        child: CustomScrollView(
          controller: scroll,
          center: _origin,
          scrollDirection: axis,
          reverse: reverse,
          physics: scrollPhysics,
          scrollCacheExtent: cacheExtent,
          slivers: [
            for (final entry in ordered)
              if (entry.up) _strip(entry),
            const SliverToBoxAdapter(key: _origin, child: SizedBox.shrink()),
            for (final entry in ordered)
              if (!entry.up) _strip(entry),
          ],
        ),
      ),
    );
  }
}

class _ScrollGeometry<E extends ReaderEntry> {
  _ScrollGeometry(this.sequence);
  final ReaderSequence<E> sequence;
  final _sizes = <int, List<double>>{};
  final _positions = <int, List<double>>{};

  List<double> extents(E entry) =>
      _sizes.putIfAbsent(entry.chapter.id!, () => sequence._extents(entry));

  List<double>? tops(int id) => sequence.entries.containsKey(id)
      ? _positions.putIfAbsent(id, () => sequence._tops(id, this)!)
      : null;
}
