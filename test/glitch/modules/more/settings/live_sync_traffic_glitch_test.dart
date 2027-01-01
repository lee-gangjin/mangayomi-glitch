import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/modules/more/settings/live_sync_traffic_glitch.dart';
import 'package:mangayomi/services/live_sync/traffic_glitch.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/modules/widgets/error_state.dart';
import 'package:material_ui/material_ui.dart';

const _mbGlitch = 1024 * 1024;

LiveSyncTrafficReportGlitch _serverGlitch() =>
    const LiveSyncTrafficReportGlitch([
      LiveSyncTrafficDayGlitch(
        '2026-10-20',
        LiveSyncTrafficCountGlitch(9 * _mbGlitch, 9 * _mbGlitch, 9),
      ),
      LiveSyncTrafficDayGlitch(
        '2026-11-10',
        LiveSyncTrafficCountGlitch(_mbGlitch, 2 * _mbGlitch, 10),
        devices: {
          'd1': LiveSyncTrafficCountGlitch(_mbGlitch, 2 * _mbGlitch, 10),
        },
        kinds: {
          'push': LiveSyncTrafficCountGlitch(_mbGlitch, 2 * _mbGlitch, 10),
        },
      ),
      LiveSyncTrafficDayGlitch(
        '2026-11-24',
        LiveSyncTrafficCountGlitch(2 * _mbGlitch, 10 * _mbGlitch, 20),
        devices: {
          'd1': LiveSyncTrafficCountGlitch(_mbGlitch, _mbGlitch, 5),
          'gone': LiveSyncTrafficCountGlitch(_mbGlitch, 9 * _mbGlitch, 15),
        },
        kinds: {
          'pull': LiveSyncTrafficCountGlitch(_mbGlitch, 9 * _mbGlitch, 15),
          'push': LiveSyncTrafficCountGlitch(_mbGlitch, _mbGlitch, 5),
        },
      ),
    ], allDevices: true);

void main() {
  Future<void> show(
    WidgetTester tester,
    FutureOr<LiveSyncTrafficReportGlitch> Function() report, {
    String locale = 'en',
    Duration offset = Duration.zero,
  }) async {
    LiveSyncTrafficStoreGlitch.offset = () => offset;
    addTearDown(
      () => LiveSyncTrafficStoreGlitch.offset =
          LiveSyncTrafficStoreGlitch.localOffset,
    );
    tester.view.physicalSize = const Size(1200, 6000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          liveSyncTrafficProviderGlitch.overrideWith((ref) => report()),
          liveSyncTrafficDeviceNamesProviderGlitch.overrideWithValue(const {
            'd1': 'Pixel',
          }),
        ],
        child: MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: Locale(locale),
          home: LiveSyncTrafficScreenGlitch(
            now: () => DateTime.utc(2026, 11, 25, 8),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  ShioriSettingRow row(WidgetTester tester, String key) =>
      tester.widget<ShioriSettingRow>(find.byKey(ValueKey(key)));

  testWidgets('server data shows volumes, totals, insights and breakdowns', (
    tester,
  ) async {
    await show(tester, _serverGlitch);
    expect(find.text('Data usage'), findsOneWidget);
    expect(
      tester
          .widget<ShioriSectionHeader>(
            find.byKey(const ValueKey('live-sync-traffic-scope')),
          )
          .title,
      'All devices',
    );
    final week = row(tester, 'live-sync-traffic-week');
    expect(week.title, 'Last 7 days · 12.0 MB');
    expect(week.subtitle, 'Sent 2.0 MB · Received 10.0 MB · 20 requests');
    final month = row(tester, 'live-sync-traffic-month');
    expect(month.title, 'Last 30 days · 15.0 MB');
    expect(month.subtitle, 'Sent 3.0 MB · Received 12.0 MB · 30 requests');
    expect(
      row(tester, 'live-sync-traffic-busiest').subtitle,
      '2026-11-24 · 12.0 MB',
    );
    expect(row(tester, 'live-sync-traffic-average').subtitle, '512.0 KB');
    expect(
      row(tester, 'live-sync-traffic-top-device').subtitle,
      'Unknown device · 67%',
    );
    expect(
      row(tester, 'live-sync-traffic-top-kind').subtitle,
      'Change download · 67%',
    );
    expect(find.text('Pixel · 5.0 MB'), findsOneWidget);
    expect(find.text('Unknown device · 10.0 MB'), findsOneWidget);
    expect(find.text('Change upload · 5.0 MB'), findsOneWidget);
    expect(find.text('2026-11-24 · 12.0 MB'), findsNWidgets(2));
    expect(find.text('2026-11-10 · 3.0 MB'), findsOneWidget);
    expect(find.textContaining('2026-10-20'), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('live-sync-traffic-chart')),
        matching: find.byType(Expanded),
      ),
      findsNWidgets(30),
    );
  });

  testWidgets('days a server reports in UTC are labelled away from UTC', (
    tester,
  ) async {
    await show(
      tester,
      () => const LiveSyncTrafficReportGlitch(
        [
          LiveSyncTrafficDayGlitch(
            '2026-11-25',
            LiveSyncTrafficCountGlitch(2048, 1024, 3),
          ),
        ],
        allDevices: true,
        utc: true,
      ),
      offset: const Duration(hours: 9),
    );
    expect(
      tester
          .widget<ShioriSectionHeader>(
            find.byKey(const ValueKey('live-sync-traffic-scope')),
          )
          .title,
      'All devices · dates in UTC',
    );
  });

  testWidgets('local data is labelled as this device, in Korean', (
    tester,
  ) async {
    await show(
      tester,
      () => const LiveSyncTrafficReportGlitch([
        LiveSyncTrafficDayGlitch(
          '2026-11-25',
          LiveSyncTrafficCountGlitch(2048, 1024, 3),
        ),
      ], allDevices: false),
      locale: 'ko',
    );
    expect(find.text('데이터 사용량'), findsOneWidget);
    expect(
      tester
          .widget<ShioriSectionHeader>(
            find.byKey(const ValueKey('live-sync-traffic-scope')),
          )
          .title,
      '이 기기',
    );
    final week = row(tester, 'live-sync-traffic-week');
    expect(week.title, '최근 7일 · 3.0 KB');
    expect(week.subtitle, '보냄 2.0 KB · 받음 1.0 KB · 요청 3회');
    expect(
      find.byKey(const ValueKey('live-sync-traffic-top-device')),
      findsNothing,
    );
    expect(find.text('기기별'.toUpperCase()), findsNothing);
  });

  testWidgets('no data in the last 30 days is an empty state', (tester) async {
    await show(
      tester,
      () => const LiveSyncTrafficReportGlitch([
        LiveSyncTrafficDayGlitch(
          '2026-09-01',
          LiveSyncTrafficCountGlitch(1, 1, 1),
        ),
      ], allDevices: false),
    );
    expect(find.byType(ShioriEmptyState), findsOneWidget);
    expect(find.text('No data'), findsOneWidget);
  });

  testWidgets('loading and failure use the shared states', (tester) async {
    final pending = Completer<LiveSyncTrafficReportGlitch>();
    await show(tester, () => pending.future);
    expect(find.byType(ShioriLoading), findsOneWidget);
    pending.completeError(StateError('offline'));
    await tester.pump();
    await tester.pump();
    expect(find.byType(ErrorState), findsOneWidget);
    expect(find.text('Could not load data usage.'), findsOneWidget);
  });
}
