import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/modules/reader_common/engine/reader_page_controller.dart';
import 'package:mangayomi/modules/reader_common/engine/reader_sequence.dart';

part '../../glitch/modules/reader_common/reader_sequence_glitch.dart'; // GLITCH

class _Entry extends ReaderEntry {
  _Entry(super.chapter);
  int? pages;
}

/// Five chapters of plain boxes: the engine with no text or image code behind it.
class _Sequence extends ReaderSequence<_Entry> {
  _Sequence(this.host);
  final State host;
  final list = [
    for (var i = 1; i <= 5; i++)
      Chapter(name: 'c$i', mangaId: 1, updatedAt: 0)..id = i,
  ];
  int at = 3;
  final activated = <int>[];
  final prepared = <int>[];
  double progress = 0;
  int? missing;

  /// Heights of pages at the width the tests open with; a page keeps its shape when the view is resized.
  final heights = <String, double>{};

  @override
  BuildContext get context => host.context;
  @override
  bool get mounted => host.mounted;
  @override
  bool dragging = false;
  @override
  Chapter get current => list[at - 1];
  @override
  final scroll = ScrollController();
  @override
  final pages = ReaderPageController();
  @override
  List<Chapter> readingList() => list;
  @override
  bool skipBoundary = false;
  @override
  bool get reverse => false;
  @override
  Axis get axis => continuous ? Axis.vertical : Axis.horizontal;
  @override
  bool get turnAnimated => true;
  @override
  double get openingProgress => 0;
  @override
  _Entry create(Chapter chapter) => _Entry(chapter);
  @override
  void prepare(_Entry entry) => prepared.add(entry.chapter.id!);
  @override
  int? count(_Entry entry) => entry.pages;
  @override
  bool missingBefore(_Entry entry) => entry.chapter.id == missing;
  @override
  double estimate(_Entry entry, int part) => 300;
  @override
  double progressAt(_Entry entry, int part) => part / entry.pages!;
  @override
  Object layoutKey(BuildContext context) => 0;
  @override
  Widget page(BuildContext context, _Entry entry, int part) {
    final name = '${entry.chapter.name} p$part';
    return AspectRatio(
      aspectRatio: 400 / (heights[name] ?? 500),
      child: Text(name),
    );
  }

  void size(Map<String, double> pages) {
    heights.addAll(pages);
    notifyListeners();
  }

  @override
  Widget boundary(BuildContext context, _Entry entry, ReaderItemKind kind) =>
      Text('${entry.chapter.name} ${kind.name}');
  @override
  void activate(_Entry entry) {
    at = entry.chapter.id!;
    activated.add(at);
  }

  @override
  void report(_Entry entry, int part, double progress) =>
      this.progress = progress;

  void lay(int id, int pages) {
    entries[id]!.pages = pages;
    notifyListeners();
  }
}

class _Host extends StatefulWidget {
  const _Host({required this.paged, this.skip = false});
  final bool paged, skip;
  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  late final sequence = _Sequence(this)..skipBoundary = widget.skip;
  @override
  Widget build(BuildContext context) => MaterialApp(
    home: NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n is ScrollStartNotification && n.dragDetails != null) {
          sequence.dragging = true;
        } else if (n is ScrollEndNotification) {
          sequence.dragging = false;
          sequence.settled();
        } else if (n is ScrollUpdateNotification && !widget.paged) {
          sequence.positionChanged();
        }
        return false;
      },
      child: sequence.build(
        layoutRevision: 0,
        paged: widget.paged,
        spread: false,
        curl: false,
      ),
    ),
  );
}

void main() {
  Future<_Sequence> open(
    WidgetTester tester, {
    required bool paged,
    int pages = 4,
    bool skip = false,
  }) async {
    tester.view.physicalSize = const Size(400, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_Host(paged: paged, skip: skip));
    final sequence = tester.state<_HostState>(find.byType(_Host)).sequence;
    sequence.lay(3, pages);
    await tester.pumpAndSettle();
    return sequence;
  }

  _singlePageGlitch((tester) => open(tester, paged: true, skip: true)); // GLITCH

  Offset where(WidgetTester tester, String text) =>
      tester.getTopLeft(find.text(text));

  // With the page between two chapters left out, the last page stands at the end; the chapter before still waits
  // for its loading page.
  for (final skip in [false, true]) {
    final between = skip
        ? 'no page between chapters'
        : 'a page between chapters';
    testWidgets(
      'scroll, $between: a neighbour is prepared once the end is on screen',
      (tester) async {
        final sequence = await open(
          tester,
          paged: false,
          pages: 12,
          skip: skip,
        );
        bool shown(String text) =>
            find.text(text).evaluate().isNotEmpty &&
            where(tester, text).dy < 600 &&
            tester.getBottomLeft(find.text(text)).dy > 0;
        expect(where(tester, 'c3 p0').dy, 0);
        expect(sequence.prepared, [3]);
        final end = skip ? 'c3 p11' : 'c4 boundary';
        while (!shown(end)) {
          expect(sequence.prepared, [3]);
          sequence.scroll.jumpTo(sequence.scroll.offset + 100);
          await tester.pump();
        }
        expect(sequence.prepared, [3, 4]);
        sequence.jump(3, 0);
        await tester.pumpAndSettle();
        expect(sequence.prepared, [3, 4]);
        sequence.scroll.jumpTo(sequence.scroll.offset - 50);
        await tester.pump();
        expect(shown(skip ? 'c2 loading' : 'c3 boundary'), true);
        expect(sequence.prepared, [3, 4, 2]);
        // The chapter joins late: the page on show stays where it is.
        final held = where(tester, 'c3 p0');
        sequence.lay(2, 6);
        await tester.pump();
        expect(where(tester, 'c3 p0'), held);
      },
    );

    testWidgets(
      'paged, $between: a neighbour is prepared once the end is on screen',
      (tester) async {
        final sequence = await open(tester, paged: true, skip: skip);
        expect(sequence.prepared.toSet(), {3});
        Future<void> turn(bool forward) async {
          sequence.turn(forward);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 50));
        }

        await turn(true);
        await tester.pumpAndSettle();
        await turn(true);
        expect(sequence.prepared.toSet(), {3});
        await tester.pumpAndSettle();
        expect(find.text('c3 p2'), findsOneWidget);
        // The last page comes on show.
        await turn(true);
        expect(sequence.prepared.contains(4), skip);
        await tester.pumpAndSettle();
        await turn(true);
        expect(sequence.prepared.toSet(), {3, 4});
        await tester.pumpAndSettle();
        sequence.jump(3, 0);
        await tester.pumpAndSettle();
        expect(find.text('c3 p0'), findsOneWidget);
        expect(sequence.prepared.toSet(), {3, 4});
        await turn(false);
        expect(sequence.prepared.toSet(), {3, 4, 2});
        await tester.pumpAndSettle();
      },
    );
  }

  testWidgets('a chapter behind missing ones waits to be gone to', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const _Host(paged: true));
    final sequence = tester.state<_HostState>(find.byType(_Host)).sequence;
    sequence.missing = 4;
    sequence.entries[4]!.blocked = null;
    sequence.lay(3, 1);
    await tester.pumpAndSettle();
    expect(find.text('c3 p0'), findsOneWidget);
    expect(sequence.prepared, isNot(contains(4)));
    sequence.go(sequence.list[3]);
    expect(sequence.prepared.last, 4);
    sequence.lay(4, 2);
    await tester.pumpAndSettle();
    expect(find.text('c4 p0'), findsOneWidget);
  });

  testWidgets(
    'scroll: chapters join, change and leave without moving the page',
    (tester) async {
      final sequence = await open(tester, paged: false);
      // The previous chapter is laid out while its loading page is half on screen.
      sequence.scroll.jumpTo(-250);
      await tester.pump();
      final first = where(tester, 'c3 boundary');
      expect(find.text('c2 loading'), findsOneWidget);
      sequence.lay(2, 6);
      await tester.pump();
      expect(where(tester, 'c3 boundary'), first);
      expect(find.text('c2 p5'), findsOneWidget);
      expect(find.text('c2 loading'), findsNothing);

      // Reading on: the next chapter takes over once the finger is up, while the scroll still coasts, and nothing jumps.
      sequence.scroll.jumpTo(2300);
      await tester.pumpAndSettle();
      sequence.lay(4, 4);
      await tester.pump();
      expect(sequence.activated, [2, 3], reason: 'a jump lands at once');
      final gesture = await tester.startGesture(const Offset(200, 300));
      await gesture.moveBy(const Offset(0, -30));
      await tester.pump();
      for (var i = 0; i < 12; i++) {
        final held = sequence.scroll.offset;
        await gesture.moveBy(const Offset(0, -100));
        await tester.pump();
        expect(sequence.scroll.offset, held + 100);
        await tester.pump();
        expect(sequence.scroll.offset, held + 100);
      }
      expect(find.text('c4 p0'), findsOneWidget);
      expect(sequence.activated, [2, 3]);
      await gesture.up();
      await tester.pump(const Duration(milliseconds: 16));
      expect(sequence.activated, [2, 3, 4]);
      await tester.pumpAndSettle();
      expect(sequence.entries.keys, containsAll([3, 4, 5]));
      expect(sequence.entries.containsKey(2), false);
      final shown = find.textContaining('c4 p').first;
      final before = tester.getTopLeft(shown);
      sequence.lay(5, 2);
      await tester.pump();
      expect(tester.getTopLeft(shown), before);
    },
  );

  testWidgets('scroll: a page that takes its size late moves nothing on show', (
    tester,
  ) async {
    final sequence = await open(tester, paged: false);
    // Below the origin, pages above the reader grow and shrink as their images arrive.
    sequence.scroll.jumpTo(600 + 500 * 2 + 120);
    await tester.pump();
    expect(where(tester, 'c3 p2').dy, -120);
    sequence.size({'c3 p0': 900, 'c3 p1': 200});
    await tester.pump();
    expect(where(tester, 'c3 p2').dy, -120);

    // Under the finger and while the scroll coasts on, the same.
    final gesture = await tester.startGesture(const Offset(200, 300));
    await gesture.moveBy(const Offset(0, -30));
    await tester.pump();
    final held = where(tester, 'c3 p2').dy;
    await gesture.moveBy(const Offset(0, -40));
    sequence.size({'c3 p1': 700});
    await tester.pump();
    expect(where(tester, 'c3 p2').dy, held - 40);
    await gesture.up();
    await tester.pumpAndSettle();
    await tester.fling(
      find.byType(CustomScrollView),
      const Offset(0, -60),
      600,
    );
    await tester.pump(const Duration(milliseconds: 16));
    final coasting = where(tester, 'c3 p2').dy;
    sequence.size({'c3 p1': 300});
    await tester.pump(const Duration(milliseconds: 16));
    final moved = where(tester, 'c3 p2').dy - coasting;
    expect(moved, lessThan(0));
    expect(moved, greaterThan(-100));
    expect(sequence.scroll.position.activity!.velocity, greaterThan(0));
    await tester.pumpAndSettle();

    // Above the origin a chapter grows upward: there the pages below the reader are the ones on its way to the origin.
    sequence.scroll.jumpTo(-250);
    await tester.pump();
    sequence.lay(2, 6);
    await tester.pumpAndSettle();
    sequence.reveal((
      chapter: 2,
      kind: ReaderItemKind.page,
      part: 3,
    ), pixel: 80);
    await tester.pump();
    expect(where(tester, 'c2 p3').dy, -80);
    sequence.size({'c2 p4': 950, 'c2 p5': 260});
    await tester.pump();
    expect(where(tester, 'c2 p3').dy, -80);
    expect(sequence.at, 2);
  });

  testWidgets('scroll: a resized view stays as deep into its page', (
    tester,
  ) async {
    final sequence = await open(tester, paged: false);
    sequence.size({'c3 p1': 2000});
    await tester.pump();
    sequence.scroll.jumpTo(600 + 500 + 1000);
    await tester.pump();
    expect(where(tester, 'c3 p1').dy, -1000);
    tester.view.physicalSize = const Size(800, 600);
    await tester.pumpAndSettle();
    expect(where(tester, 'c3 p1').dy, -2000);
  });

  testWidgets(
    'paged: a chapter laid out behind keeps the page under the finger',
    (tester) async {
      final sequence = await open(tester, paged: true);
      expect(find.text('c3 p0'), findsOneWidget);
      final gesture = await tester.startGesture(const Offset(200, 300));
      await gesture.moveBy(const Offset(60, 0));
      await gesture.moveBy(const Offset(60, 0));
      await tester.pump();
      final held = where(tester, 'c3 p0');
      sequence.lay(2, 6);
      await tester.pump();
      expect(where(tester, 'c3 p0'), held);
      await gesture.moveBy(const Offset(300, 0));
      await tester.pump();
      expect(sequence.activated, isEmpty);
      await gesture.up();
      await tester.pumpAndSettle();
      // The boundary page is a page like any other: one more turn reaches the chapter behind it.
      expect(find.text('c3 boundary'), findsOneWidget);
      sequence.turn(false);
      await tester.pumpAndSettle();
      expect(find.text('c2 p5'), findsOneWidget);
      expect(sequence.activated, [2]);
    },
  );

  testWidgets('paged: a chapter laid out behind does not derail a turn', (
    tester,
  ) async {
    final sequence = await open(tester, paged: true);
    sequence.turn(true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    sequence.lay(2, 6);
    await tester.pumpAndSettle();
    expect(find.text('c3 p1'), findsOneWidget);
    expect(find.text('c2 p5'), findsNothing);
    sequence.turn(false);
    await tester.pumpAndSettle();
    sequence.turn(false);
    await tester.pumpAndSettle();
    expect(find.text('c3 boundary'), findsOneWidget);
    // A jump to the progress a page reported lands on that page.
    sequence.jump(3, 3 / 4);
    await tester.pumpAndSettle();
    expect(find.text('c3 p3'), findsOneWidget);
  });
}
