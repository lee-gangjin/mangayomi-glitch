import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/glitch/modules/more/settings/live_sync_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/unsynced_glitch.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:material_ui/material_ui.dart';

final _atGlitch = DateTime(2026, 11, 20, 9, 30).millisecondsSinceEpoch;

List<LiveSyncUnsyncedItemGlitch> _itemsGlitch() => [
  LiveSyncUnsyncedItemGlitch(
    reason: 'invalid_identity',
    kind: 'work',
    title: 'Odd Work',
    source: 'Source A',
    at: _atGlitch,
    mangaId: 7,
    rowId: 1,
    blocked: 'server',
  ),
  const LiveSyncUnsyncedItemGlitch(
    reason: 'invalid_identity',
    kind: 'chapter',
    title: 'Odd Work',
    chapter: 'Chapter 3',
    source: 'Source A',
    mangaId: 7,
    rowId: 2,
    retry: true,
  ),
  const LiveSyncUnsyncedItemGlitch(
    reason: 'missing_local_source',
    kind: 'history',
    title: 'Lost Work',
    chapter: 'Chapter 9',
    mangaId: 8,
    rowId: 3,
    retry: true,
  ),
  const LiveSyncUnsyncedItemGlitch(
    reason: 'duplicate',
    kind: 'work',
    title: 'Twin',
    source: 'Source B',
    other: 'Twin again (/t/1)',
    mangaId: 9,
    blocked: 'manual',
  ),
  const LiveSyncUnsyncedItemGlitch(
    reason: 'invalid_field',
    kind: 'category',
    title: 'Shelf',
    rowId: 4,
    blocked: 'manual',
  ),
];

void main() {
  setUpAll(() => initializeDateFormatting());

  Future<List<Set<int>>> show(
    WidgetTester tester,
    List<LiveSyncUnsyncedItemGlitch> items, {
    String locale = 'en',
    List<(Set<int>, bool)>? dismissed,
  }) async {
    final retried = <Set<int>>[];
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => LiveSyncUnsyncedScreenGlitch(
            retry: (rows) async => retried.add(rows),
            dismiss: (rows, report) async => dismissed?.add((rows, report)),
          ),
        ),
        GoRoute(
          path: '/manga-reader/detail',
          builder: (_, state) => Text('detail ${state.extra}'),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          liveSyncUnsyncedProviderGlitch.overrideWith(
            (ref) => Stream.value(items),
          ),
        ],
        child: MaterialApp.router(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: Locale(locale),
          routerConfig: router,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    return retried;
  }

  ShioriSectionHeader header(WidgetTester tester, String title) =>
      tester.widget<ShioriSectionHeader>(
        find.byWidgetPredicate(
          (widget) => widget is ShioriSectionHeader && widget.title == title,
        ),
      );

  testWidgets('groups, counts and row texts in English', (tester) async {
    await show(tester, _itemsGlitch());
    expect(find.text('Items not synced'), findsOneWidget);
    expect(
      header(tester, 'The work or chapter address cannot be synced.').count,
      2,
    );
    expect(header(tester, 'Duplicate of another item').count, 1);
    expect(header(tester, 'Rejected by the server: invalid_field').count, 1);
    expect(find.byType(ShioriSectionHeader), findsNWidgets(4));
    expect(
      find.text('Source A · 11/20/2026 09:30 · Server update required'),
      findsOneWidget,
    );
    expect(find.text('Chapter 3 · Source A'), findsOneWidget);
    expect(find.text('Reading record · Chapter 9'), findsOneWidget);
    expect(
      find.text(
        'Source B · Other item: Twin again (/t/1) · Retry not available',
      ),
      findsOneWidget,
    );
    expect(find.text('Category · Retry not available'), findsOneWidget);
    expect(find.byTooltip('Retry'), findsNWidgets(2));
  });

  testWidgets('groups and row texts in Korean', (tester) async {
    await show(tester, _itemsGlitch(), locale: 'ko');
    expect(find.text('동기화되지 않는 항목'), findsOneWidget);
    expect(header(tester, '작품 또는 회차 주소가 동기화 가능한 형식이 아닙니다.').count, 2);
    expect(header(tester, '같은 작품이 중복되어 있음').count, 1);
    expect(header(tester, '서버가 거부했습니다: invalid_field').count, 1);
    expect(find.textContaining('서버 업데이트 필요'), findsOneWidget);
    expect(find.text('읽기 기록 · Chapter 9'), findsOneWidget);
    expect(
      find.text('Source B · 다른 항목: Twin again (/t/1) · 다시 시도 불가'),
      findsOneWidget,
    );
    expect(find.text('카테고리 · 다시 시도 불가'), findsOneWidget);
    expect(find.byTooltip('다시 시도'), findsNWidgets(2));
    expect(find.byTooltip('모두 다시 시도'), findsOneWidget);
  });

  testWidgets('a work row opens that work and a category row does not', (
    tester,
  ) async {
    await show(tester, _itemsGlitch());
    await tester.tap(find.text('Shelf'));
    await tester.pumpAndSettle();
    expect(find.text('Shelf'), findsOneWidget);
    await tester.tap(find.text('Twin'));
    await tester.pumpAndSettle();
    expect(find.text('detail 9'), findsOneWidget);
  });

  testWidgets('retry sends one row or every retryable row', (tester) async {
    final retried = await show(tester, _itemsGlitch());
    await tester.tap(find.byTooltip('Retry').first);
    await tester.pump();
    await tester.tap(find.byTooltip('Retry all'));
    await tester.pump();
    expect(retried, [
      {2},
      {2, 3},
    ]);
  });

  testWidgets(
    'clear removes one stored row, or every stored row once confirmed',
    (tester) async {
      final dismissed = <(Set<int>, bool)>[];
      await show(tester, [
        ..._itemsGlitch(),
        const LiveSyncUnsyncedItemGlitch(
          reason: 'missing_local_work',
          kind: 'chapter',
          title: 'Reported',
          blocked: 'report',
        ),
      ], dismissed: dismissed);
      expect(find.byTooltip('Clear'), findsNWidgets(4));
      await tester.tap(find.byTooltip('Clear').first);
      await tester.pump();
      await tester.tap(find.byTooltip('Clear all'));
      await tester.pumpAndSettle();
      expect(dismissed, hasLength(1));
      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();
      expect(dismissed.map((d) => d.$1), [
        {1},
        {1, 2, 3, 4},
      ]);
      expect(dismissed.map((d) => d.$2), [false, true]);
    },
  );

  testWidgets('no retry action when nothing can be retried', (tester) async {
    await show(tester, [_itemsGlitch()[3]]);
    expect(find.byType(IconButton), findsNothing);
  });

  testWidgets('empty state in both languages', (tester) async {
    await show(tester, const []);
    expect(find.text('No unsynced items'), findsOneWidget);
    await show(tester, const [], locale: 'ko');
    expect(find.text('동기화되지 않는 항목 없음'), findsOneWidget);
  });

  test('reason texts cover the journal reasons', () {
    for (final (code, ko, en) in [
      ('duplicate', '같은 작품이 중복되어 있음', 'Duplicate of another item'),
      (
        'invalid_identity',
        '작품 또는 회차 주소가 동기화 가능한 형식이 아닙니다.',
        'The work or chapter address cannot be synced.',
      ),
      (
        'identity_conflict',
        '다른 항목과 주소가 겹칩니다.',
        'The address is used by another item.',
      ),
      (
        'missing_work',
        '서버가 거부했습니다: missing_work',
        'Rejected by the server: missing_work',
      ),
    ]) {
      expect(liveSyncUnsyncedReasonTextGlitch(code, true), ko);
      expect(liveSyncUnsyncedReasonTextGlitch(code, false), en);
    }
    expect(
      liveSyncUnsyncedReasonTextGlitch('batch_too_large', false),
      liveSyncUnsyncedReasonTextGlitch('local_change_too_large', false),
    );
    for (final code in [
      'missing_local_source',
      'missing_local_work',
      'local_change_too_large',
      'stale_deleted',
      'identity_changed',
      'replacement_dependency_missing',
    ]) {
      expect(
        liveSyncUnsyncedReasonTextGlitch(code, false),
        isNot(startsWith('Rejected by the server')),
      );
    }
  });
}
