import 'dart:math';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:mangayomi/glitch/modules/reader_common/page_curl_glitch.dart';
import 'package:mangayomi/glitch/modules/reader_common/reader_motion_glitch.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/modules/reader_common/engine/reader_page_controller.dart';
import 'package:shiori/shiori.dart';
import 'package:super_sliver_list/super_sliver_list.dart';

part '../../../glitch/modules/reader_common/reader_sequence_glitch.dart'; // GLITCH

enum ReaderItemKind { page, boundary, loading, blocked, end }

/// One thing the reader shows: a page of a chapter, or a page standing in for it.
typedef ReaderItem = ({int chapter, ReaderItemKind kind, int part});

/// A place in the sequence. [inner] is whatever the content needs to find it again after a new layout.
class ReaderAnchor {
  const ReaderAnchor(this.item, this.pixel, [this.inner, this.extent = 0]);
  final ReaderItem item;
  final double pixel;
  final Object? inner;

  /// How long the item was. An item that keeps its shape in a new layout, as an image does, is entered as deep again;
  /// 0 where the content finds the place itself.
  final double extent;
}

/// A chapter the sequence holds: the one being read and its neighbours.
class ReaderEntry {
  ReaderEntry(this.chapter);
  final Chapter chapter;
  Object? error;
  bool pending = false, confirmed = false;

  /// The reader came near it, or is in it: only then is it loaded.
  bool reached = false;
  bool? blocked;

  /// Laid out upward from the origin: what joins or changes above it never moves the screen.
  bool up = false;
  void dispose() {}
}

class _Strip {
  final list = ListController();
}

/// A chapter's list, and after its layout the way back for the item under the reader if that layout moved it: the
/// frame is drawn with the reader where it was.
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
    // A list that grows away from the origin counts its corrections the other way round.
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

/// The chapter being read joined to its neighbours as one run of items, in a paged or a scrolling viewport.
///
/// The content (text, images) subclasses this and says how a chapter is laid out and drawn.
abstract class ReaderSequence<E extends ReaderEntry> extends ChangeNotifier {
  // The reader.
  BuildContext get context;
  bool get mounted;
  bool get dragging;
  Chapter get current;
  ScrollController get scroll;
  ReaderPageController get pages;
  List<Chapter> readingList();
  bool get skipBoundary;

  /// The page after the last chapter is left out as well.
  bool get skipEnd => skipBoundary;
  bool get reverse;
  Axis get axis;
  bool get turnAnimated;

  /// The colour pages are drawn on when they paint none of their own.
  Color? get paper => null;

  /// The page on show is zoomed: a drag pans it and does not turn.
  bool get zoomed => false;

  /// Pages next to the one on show are built too, so that they are ready when turned to.
  bool get neighbours => false;

  /// The scrolling view places a chapter by its items, as the paged one does, and not by the pixel.
  bool get byItem => false;
  ScrollPhysics get scrollPhysics => const BouncingScrollPhysics();
  ScrollCacheExtent? get cacheExtent => null;

  /// The viewport along the way the scrolling view scrolls.
  double get extent => axis == Axis.horizontal ? width : height;

  // The content.
  E create(Chapter chapter);
  void prepare(E entry);

  /// Pages of a chapter in the current view; null until it is laid out for it.
  int? count(E entry);
  bool missingBefore(E entry);
  double estimate(E entry, int part);
  double progressAt(E entry, int part);
  Object layoutKey(BuildContext context);
  Widget page(BuildContext context, E entry, int part);
  Widget boundary(BuildContext context, E entry, ReaderItemKind kind);
  List<Widget> companions(List<E> queue) => const [];

  /// What goes around the content and moves with it: margins, a page number. Each page wears its own, the scrolling view wears one.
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
  List<Chapter> chapters = [];
  final keys = <ReaderItem, GlobalKey>{};
  final _strips = <int, _Strip>{};
  final _order = <int?, int>{};
  int? _orderedFor;
  int order(int? id) => _order[id] ?? -1;
  int get active => current.id!;

  bool initialized = false, restoring = false, disposed = false;
  bool continuous = true, spread = false, curl = false;

  /// Reading direction: the last chapter change went to a later chapter.
  bool forward = true;
  double width = 0, height = 0;
  Size _inside = Size.zero;
  final _viewKey = GlobalKey();
  BuildContext? layoutContext;
  Object? revision, _layout;

  /// Where the reader was before a new layout began; kept until every chapter is laid out again.
  ReaderAnchor? layoutAnchor;

  /// A change of layout is still being worked out, chapter by chapter.
  bool get relaying => entries.values.any((e) => e.pending);
  int? destination;
  double _destinationProgress = 0;
  bool _destinationAnimate = false;
  bool _scheduled = false, _restorePending = false, _placed = false;
  ReaderAnchor? _pendingAnchor, _restoringAnchor;
  List<E> _queue = [];

  bool laid(E? entry) => entry != null && count(entry) != null;
  bool get ready => laid(entries[active]);

  /// A turn in flight: chapter work waits for it. A scroll is one only under the finger; once it coasts, its chapter
  /// takes over so that progress is saved while the reader scrolls on.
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
    if (_scheduled || disposed) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!disposed && mounted) notifyListeners();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  /// The chapter's list starts over: extents remembered for the old layout would misplace the new one.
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
    // A chapter joins on the side where nothing on screen has to move for it.
    return create(chapter)
      ..up =
          before.every((e) => e.up) &&
          (after.any((e) => e.up) || (before.isEmpty && after.isNotEmpty));
  });

  List<ReaderItem> _own(int id) => [
    for (final item in items)
      if (item.chapter == id) item,
  ];

  void _reach(E entry) {
    if (entry.reached) return;
    entry.reached = true;
    _queue = [..._queue, entry];
    prepare(entry);
    rebuild();
  }

  /// Reaches a neighbour once what stands at that end of the chapter being read is on screen: the page between the
  /// two, or the neighbour's loading page. With no page between them, the chapter after is reached a page early,
  /// from the last page.
  void _approach([_ScrollGeometryGlitch<E>? geometry]) { // GLITCH
    if (!initialized || restoring || entries.values.every((e) => e.reached)) {
      return;
    }
    final own = geometry?.own(active) ?? _own(active); // GLITCH
    final first = own.indexWhere((i) => i.kind == ReaderItemKind.page);
    if (first < 0) return;
    final end =
        own.lastIndexWhere((i) => i.kind == ReaderItemKind.page) +
        (skipBoundary ? 0 : 1);
    double before, after;
    if (continuous) {
      final tops = scroll.hasClients ? geometry?.tops(active) ?? _tops(active) : null; // GLITCH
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

  /// Extents of a chapter's items as its list has them; a list that is new or changed starts from estimates.
  List<double> _extents(E entry, [List<ReaderItem>? items]) { // GLITCH
    final own = items ?? _own(entry.chapter.id!); // GLITCH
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

  /// Scroll pixels of the top of each item of a chapter, and of its end, counted from the origin.
  List<double>? _tops(int id, [_ScrollGeometryGlitch<E>? geometry]) { // GLITCH
    final entry = entries[id];
    if (entry == null) return null;
    List<double> sizes(E e) => geometry?.extents(e) ?? _extents(e); // GLITCH
    double length(E e) => sizes(e).fold(0.0, (a, b) => a + b); // GLITCH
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
      for (final extent in [...sizes(entry), 0.0]) (top += extent) - extent, // GLITCH
    ];
  }

  /// The side of an item that faces the origin: what joins or leaves on the way there moves it, nothing else does.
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

  /// Where an item of the scrolling view starts in scroll pixels, and how long it is.
  (double, double)? _place(ReaderItem? item) {
    final index = item != null && continuous
        ? _own(item.chapter).indexOf(item)
        : -1;
    final tops = index < 0 ? null : _tops(item!.chapter);
    return tops == null ? null : (tops[index], tops[index + 1] - tops[index]);
  }

  /// Where a chapter's pages start in scroll pixels, and how long they are.
  (double, double)? span(int id) {
    final tops = _tops(id);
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

  /// The item at the leading edge of the scrolling view.
  ReaderAnchor? _under([_ScrollGeometryGlitch<E>? geometry]) { // GLITCH
    if (!scroll.hasClients) return null;
    ReaderAnchor? anchor;
    final offset = scroll.offset;
    for (final entry in _ordered) {
      final own = geometry?.own(entry.chapter.id!) ?? _own(entry.chapter.id!); // GLITCH
      final tops = own.isEmpty ? null : geometry?.tops(entry.chapter.id!) ?? _tops(entry.chapter.id!); // GLITCH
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

  /// The item under the reader and where it started when the reader last moved or a layout last looked.
  (ReaderItem, double)? _stood;

  /// How far the offset was already moved for what changed since.
  double _made = 0;

  void _stand([_ScrollGeometryGlitch<E>? geometry]) { // GLITCH
    final under = _under(geometry); // GLITCH
    _stood = under == null ? null : (under.item, scroll.offset - under.pixel);
    _made = 0;
  }

  /// How far the offset still has to move for the item under the reader to stay where it is on screen, after a
  /// chapter's list was laid out and moved its offset by [made] itself. An image that takes its size once it is
  /// loaded, a chapter that joins or leaves: whatever changes above the reader moves the offset along.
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

  /// The item an old one became: a chapter that was still loading opens on the page next to where the reader came from.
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
      // The next frame draws the reader where it belongs: the cover can go.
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

  /// Progress the reader opens the current chapter at.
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
    // The page this progress was reported from: never a later one, in single pages and in spreads alike.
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

  /// The turn came to rest: the chapter under the reader takes over and what it no longer needs is let go.
  void settled() {
    WidgetsBinding.instance.addPostFrameCallback((_) => positionChanged());
    rebuild();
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

  void positionChanged([int? page]) {
    if (disposed ||
        restoring ||
        destination != null ||
        !initialized ||
        items.isEmpty) {
      return;
    }
    var item = page == null
        ? capture()?.item
        : page >= 0 && page < items.length
        ? items[page]
        : null;
    if (item == null) return;
    _approach();
    if (item.kind != ReaderItemKind.page) {
      // Reached in one move, what follows the chapter being read stands for its last page, and the first item of all
      // for the start of its chapter: the one before it can then join.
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
      rebuild();
    }
    double progress;
    if (continuous) {
      final span = scroll.hasClients ? this.span(active) : null;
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
        // The other kind of view takes another place in the tree: the spot is read while this one still stands where it was drawn.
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
          // An animated turn aims at a pixel, so the items stay as they are until it lands; settled() then catches up.
          final flying = paged && !changed && !dragging && turning;
          if (!flying) _hold();
          if (changed) {
            for (final entry in _queue) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!disposed) prepare(entry);
              });
            }
          }
          if (!flying) _arrange();
          // Chapters joined, left or changed between the origin and the reader: the page under the reader stays, in the same frame.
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
              // Until the reader stands where it should, the chapter's own loading page covers the move.
              if (!ready || !_placed) _cover(context, paged),
              ...companions(_queue),
            ],
          );
        });
      },
    );
  }

  void _spot() {
    // The spot of an earlier change holds only while that change is still being laid out.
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

  /// Tells the sequence how much room the content inside a sheet has.
  Widget _room(Widget child) => LayoutBuilder(
    builder: (context, constraints) {
      if (_inside != constraints.biggest) {
        _inside = constraints.biggest;
        rebuild();
      }
      return child;
    },
  );

  /// The view, laid out for the room inside a sheet: one sheet around the scrolling view, one around each page.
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

  /// Holds the chapter being read and the ones next to it, and lets go of the rest once the finger is up. Those the
  /// reader has reached are queued for loading.
  void _hold() {
    if (_orderedFor != active) {
      if (_orderedFor != null && !continuous && skipBoundary) { // GLITCH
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
    // The chapter being read first, then the one the reader is heading for, then the one behind.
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

  /// Lists the items of every held chapter and keeps the page under the reader where it is.
  void _arrange() {
    final at = order(active);
    final old = items;
    final next = <ReaderItem>[];
    for (final entry in _ordered) {
      final id = entry.chapter.id!;
      void add(ReaderItemKind kind, [int part = 0]) =>
          next.add((chapter: id, kind: kind, part: part));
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
    for (final id in entries.keys) {
      final before = [
        for (final item in old)
          if (item.chapter == id) item,
      ];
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

  Widget _item(BuildContext context, ReaderItem item) {
    final entry = entries[item.chapter]!;
    final isPage = item.kind == ReaderItemKind.page;
    final child = isPage
        ? page(context, entry, item.part)
        : boundary(context, entry, item.kind);
    return KeyedSubtree(
      key: keys.putIfAbsent(item, GlobalKey.new),
      child: continuous
          ? (isPage
                ? child
                : SizedBox(
                    width: axis == Axis.horizontal ? width : null,
                    height: axis == Axis.horizontal ? null : height,
                    child: child,
                  ))
          : PageCurlItemGlitch(
              controller: pages,
              index: items.indexOf(item),
              on: curl,
              spread: spread,
              paper: paper,
              child: sheet(context, item, _room(child)),
            ),
    );
  }

  Widget _paged() => NotificationListener<ScrollUpdateNotification>(
    onNotification: (notification) {
      // The end of the chapter comes on show as the turn to it begins, not at its middle.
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
      itemBuilder: (context, index) => _item(context, items[index]),
    ),
  );

  static const _origin = ValueKey('reader-origin');

  Widget _strip(E entry) {
    final own = _own(entry.chapter.id!);
    final strip = _strips.putIfAbsent(entry.chapter.id!, _Strip.new);
    // A list that grows upward counts its items from the origin.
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
            _scrollUpdatedGlitch(); // GLITCH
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
