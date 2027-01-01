import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/services/live_sync/traffic_glitch.dart';
import 'package:mangayomi/utils/locale_glitch.dart';
import 'package:mangayomi/modules/widgets/error_state.dart';
import 'package:material_ui/material_ui.dart';

String liveSyncTrafficTitleGlitch(bool ko) => ko ? '데이터 사용량' : 'Data usage';

String liveSyncTrafficKindGlitch(String kind, bool ko) => switch (kind) {
  'push' => ko ? '변경 업로드' : 'Change upload',
  'pull' => ko ? '변경 수신' : 'Change download',
  'snapshot' => ko ? '전체 수신' : 'Full download',
  'replace' => ko ? '보관함 교체' : 'Library replacement',
  'events' => ko ? '실시간 알림' : 'Live events',
  'web' => ko ? '계정 웹 화면' : 'Account website',
  _ => ko ? '기타' : 'Other',
};

class LiveSyncTrafficScreenGlitch extends ConsumerWidget {
  const LiveSyncTrafficScreenGlitch({super.key, this.now = DateTime.now});
  final DateTime Function() now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ko = context.koGlitch;
    final report = ref.watch(liveSyncTrafficProviderGlitch);
    return Scaffold(
      appBar: AppBar(
        title: Text(liveSyncTrafficTitleGlitch(ko)),
        actions: [
          IconButton(
            tooltip: ko ? '새로고침' : 'Refresh',
            icon: const Icon(Symbols.refresh_rounded),
            onPressed: () => ref.invalidate(liveSyncTrafficProviderGlitch),
          ),
        ],
      ),
      body: report.when(
        skipLoadingOnRefresh: false,
        loading: () => const ShioriLoading(),
        error: (_, _) => ErrorState(
          message: ko ? '데이터 사용량을 불러오지 못했습니다.' : 'Could not load data usage.',
          onRetry: () => ref.invalidate(liveSyncTrafficProviderGlitch),
        ),
        data: (full) {
          final zone = LiveSyncTrafficStoreGlitch.offset();
          final today = liveSyncTrafficDayGlitch(
            now(),
            full.utc ? Duration.zero : zone,
          );
          final month = full.recent(today, liveSyncTrafficWindowDaysGlitch);
          if (month.days.isEmpty) {
            return ShioriEmptyState(
              icon: Symbols.data_usage_rounded,
              title: ko ? '데이터 없음' : 'No data',
            );
          }
          return _TrafficBodyGlitch(
            month: month,
            week: full.recent(today, DateTime.daysPerWeek),
            today: today,
            utc: full.utc && zone != Duration.zero,
            names: ref.watch(liveSyncTrafficDeviceNamesProviderGlitch),
          );
        },
      ),
    );
  }
}

class _TrafficBodyGlitch extends StatelessWidget {
  const _TrafficBodyGlitch({
    required this.month,
    required this.week,
    required this.today,
    required this.utc,
    required this.names,
  });
  final LiveSyncTrafficReportGlitch month, week;
  final String today;
  final bool utc;
  final Map<String, String> names;

  @override
  Widget build(BuildContext context) {
    final ko = context.koGlitch;
    String detail(LiveSyncTrafficCountGlitch c) => ko
        ? '보냄 ${formatBytesGlitch(c.sent)} · 받음 ${formatBytesGlitch(c.received)} · 요청 ${c.requests}회'
        : 'Sent ${formatBytesGlitch(c.sent)} · Received ${formatBytesGlitch(c.received)} · ${c.requests} requests';
    Widget row(String title, LiveSyncTrafficCountGlitch c, {Key? key}) =>
        ShioriSettingRow(
          key: key,
          title: '$title · ${formatBytesGlitch(c.bytes)}',
          subtitle: detail(c),
        );
    final total = month.total;
    final busiest = month.busiest!;
    final devices = month.breakdown((day) => day.devices);
    final kinds = month.breakdown((day) => day.kinds);
    String device(String id) =>
        names[id] ?? (ko ? '알 수 없는 기기' : 'Unknown device');
    String share(String name, LiveSyncTrafficCountGlitch c) =>
        '$name · ${(c.bytes * 100 / total.bytes).round()}%';
    return ListView(
      padding: EdgeInsets.only(
        bottom: MediaQuery.paddingOf(context).bottom + ShioriSpace.s24,
      ),
      children: [
        ShioriSectionHeader(
          key: const ValueKey('live-sync-traffic-scope'),
          title: [
            month.allDevices
                ? (ko ? '모든 기기' : 'All devices')
                : (ko ? '이 기기' : 'This device'),
            if (utc) ko ? '날짜 UTC' : 'dates in UTC',
          ].join(' · '),
          overline: true,
        ),
        row(
          ko ? '최근 7일' : 'Last 7 days',
          week.total,
          key: const ValueKey('live-sync-traffic-week'),
        ),
        row(
          ko ? '최근 30일' : 'Last 30 days',
          total,
          key: const ValueKey('live-sync-traffic-month'),
        ),
        _TrafficChartGlitch(month: month, today: today),
        ShioriSettingRow(
          key: const ValueKey('live-sync-traffic-busiest'),
          title: ko ? '최대 사용일' : 'Busiest day',
          subtitle:
              '${busiest.day} · ${formatBytesGlitch(busiest.count.bytes)}',
        ),
        ShioriSettingRow(
          key: const ValueKey('live-sync-traffic-average'),
          title: ko ? '일 평균' : 'Daily average',
          subtitle: formatBytesGlitch(
            total.bytes ~/ liveSyncTrafficWindowDaysGlitch,
          ),
        ),
        if (total.bytes > 0 && devices.isNotEmpty)
          ShioriSettingRow(
            key: const ValueKey('live-sync-traffic-top-device'),
            title: ko ? '사용량 최대 기기' : 'Top device',
            subtitle: share(device(devices.keys.first), devices.values.first),
          ),
        if (total.bytes > 0 && kinds.isNotEmpty)
          ShioriSettingRow(
            key: const ValueKey('live-sync-traffic-top-kind'),
            title: ko ? '사용량 최대 유형' : 'Top kind',
            subtitle: share(
              liveSyncTrafficKindGlitch(kinds.keys.first, ko),
              kinds.values.first,
            ),
          ),
        if (devices.isNotEmpty)
          ShioriSectionHeader(title: ko ? '기기별' : 'By device', overline: true),
        for (final entry in devices.entries)
          row(device(entry.key), entry.value),
        if (kinds.isNotEmpty)
          ShioriSectionHeader(title: ko ? '유형별' : 'By kind', overline: true),
        for (final entry in kinds.entries)
          row(liveSyncTrafficKindGlitch(entry.key, ko), entry.value),
        ShioriSectionHeader(title: ko ? '일별' : 'By day', overline: true),
        for (final day in month.days.reversed) row(day.day, day.count),
      ],
    );
  }
}

class _TrafficChartGlitch extends StatelessWidget {
  const _TrafficChartGlitch({required this.month, required this.today});
  final LiveSyncTrafficReportGlitch month;
  final String today;

  @override
  Widget build(BuildContext context) {
    final ko = context.koGlitch;
    final tokens = context.shiori;
    final end = DateTime.parse('${today}T00:00:00Z');
    final counts = {for (final day in month.days) day.day: day.count};
    final days = [
      for (var i = liveSyncTrafficWindowDaysGlitch - 1; i >= 0; i--)
        counts[liveSyncTrafficDayGlitch(end.subtract(Duration(days: i)))] ??
            const LiveSyncTrafficCountGlitch(),
    ];
    final peak = month.busiest!.count.bytes;
    // shiori: plot height, no token covers a chart area
    final height = tokens.scaled(96);
    Widget swatch(Color color, String label) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: ShioriSpace.s8, height: ShioriSpace.s8, color: color),
        const SizedBox(width: ShioriSpace.s4),
        Text(label, style: tokens.caption),
        const SizedBox(width: ShioriSpace.s12),
      ],
    );
    return Padding(
      padding: const EdgeInsets.all(ShioriSpace.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            label: ko ? '최근 30일 일별 사용량 막대 그래프' : 'Daily usage, last 30 days',
            child: SizedBox(
              key: const ValueKey('live-sync-traffic-chart'),
              height: height,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final day in days)
                    Expanded(
                      child: Padding(
                        // shiori: hairline gap between adjacent bars
                        padding: const EdgeInsets.symmetric(horizontal: 1),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Container(
                              height: peak == 0 ? 0 : height * day.sent / peak,
                              color: tokens.color.accent,
                            ),
                            Container(
                              height: peak == 0
                                  ? 0
                                  : height * day.received / peak,
                              color: tokens.color.fgMuted,
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: ShioriSpace.s8),
          Row(
            children: [
              swatch(tokens.color.accent, ko ? '보냄' : 'Sent'),
              swatch(tokens.color.fgMuted, ko ? '받음' : 'Received'),
            ],
          ),
        ],
      ),
    );
  }
}
