import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/services/file_setting_glitch.dart';
import 'package:mangayomi/services/live_sync/account_glitch.dart';

const liveSyncTrafficRetentionDaysGlitch = 90;
const liveSyncTrafficWindowDaysGlitch = 30;

class LiveSyncTrafficCountGlitch {
  const LiveSyncTrafficCountGlitch([
    this.sent = 0,
    this.received = 0,
    this.requests = 0,
  ]);
  final int sent, received, requests;
  int get bytes => sent + received;
  LiveSyncTrafficCountGlitch operator +(LiveSyncTrafficCountGlitch other) =>
      LiveSyncTrafficCountGlitch(
        sent + other.sent,
        received + other.received,
        requests + other.requests,
      );
}

class LiveSyncTrafficDayGlitch {
  const LiveSyncTrafficDayGlitch(
    this.day,
    this.count, {
    this.devices = const {},
    this.kinds = const {},
  });
  final String day;
  final LiveSyncTrafficCountGlitch count;
  final Map<String, LiveSyncTrafficCountGlitch> devices, kinds;
}

class LiveSyncTrafficReportGlitch {
  const LiveSyncTrafficReportGlitch(
    this.days, {
    required this.allDevices,
    this.utc = false,
  });
  final List<LiveSyncTrafficDayGlitch> days;
  final bool allDevices;
  final bool utc;

  LiveSyncTrafficReportGlitch recent(String today, int count) {
    final from = liveSyncTrafficDayGlitch(
      DateTime.parse('${today}T00:00:00Z').subtract(Duration(days: count - 1)),
    );
    return LiveSyncTrafficReportGlitch(
      days
          .where(
            (d) => d.day.compareTo(from) >= 0 && d.day.compareTo(today) <= 0,
          )
          .toList(),
      allDevices: allDevices,
      utc: utc,
    );
  }

  LiveSyncTrafficCountGlitch get total =>
      days.fold(const LiveSyncTrafficCountGlitch(), (sum, d) => sum + d.count);

  LiveSyncTrafficDayGlitch? get busiest => days.isEmpty
      ? null
      : days.reduce((a, b) => b.count.bytes > a.count.bytes ? b : a);

  Map<String, LiveSyncTrafficCountGlitch> breakdown(
    Map<String, LiveSyncTrafficCountGlitch> Function(LiveSyncTrafficDayGlitch)
    part,
  ) {
    final result = <String, LiveSyncTrafficCountGlitch>{};
    for (final day in days) {
      for (final entry in part(day).entries) {
        result[entry.key] =
            (result[entry.key] ?? const LiveSyncTrafficCountGlitch()) +
            entry.value;
      }
    }
    return Map.fromEntries(
      result.entries.toList()
        ..sort((a, b) => b.value.bytes.compareTo(a.value.bytes)),
    );
  }
}

String liveSyncTrafficDayGlitch(
  DateTime time, [
  Duration offset = Duration.zero,
]) => time.toUtc().add(offset).toIso8601String().substring(0, 10);

String formatBytesGlitch(int bytes) {
  const units = ['B', 'KB', 'MB', 'GB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  return '${unit == 0 ? bytes : value.toStringAsFixed(1)} ${units[unit]}';
}

Map<String, List<int>> _decodeGlitch(String text) {
  final raw = jsonDecode(text);
  if (raw is! Map) throw const FormatException('Invalid traffic file');
  return {
    for (final entry in raw.entries)
      if (entry.value
          case [final int sent, final int received, final int requests]
          when RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(entry.key as String))
        entry.key as String: [sent, received, requests],
  };
}

class LiveSyncTrafficStoreGlitch {
  static final file = FileSettingGlitch<Map<String, List<int>>>(
    'glitch_live_sync_traffic.json',
    const {},
    _decodeGlitch,
  );
  static DateTime Function() now = DateTime.now;
  static Duration Function() offset = localOffset;
  static Duration localOffset() => DateTime.now().timeZoneOffset;
  static Future<void> _writes = Future.value();

  static Future<void> add(int sent, int received) =>
      _writes = _writes.then((_) async {
        try {
          final days = await file.read();
          final today = now();
          final zone = offset();
          final cutoff = liveSyncTrafficDayGlitch(
            today.toUtc().subtract(
              const Duration(days: liveSyncTrafficRetentionDaysGlitch - 1),
            ),
            zone,
          );
          final key = liveSyncTrafficDayGlitch(today, zone);
          final before = days[key] ?? const [0, 0, 0];
          await file.save({
            for (final entry in days.entries)
              if (entry.key.compareTo(cutoff) >= 0) entry.key: entry.value,
            key: [before[0] + sent, before[1] + received, before[2] + 1],
          });
        } on Exception catch (_) {}
      });

  static Future<LiveSyncTrafficReportGlitch> report() async {
    await _writes;
    final saved = await file.read();
    final days = saved.keys.toList()..sort();
    return LiveSyncTrafficReportGlitch([
      for (final day in days)
        LiveSyncTrafficDayGlitch(
          day,
          LiveSyncTrafficCountGlitch(
            saved[day]![0],
            saved[day]![1],
            saved[day]![2],
          ),
        ),
    ], allDevices: false);
  }
}

LiveSyncTrafficReportGlitch parseLiveSyncTrafficGlitch(
  Map<String, dynamic> response,
) {
  LiveSyncTrafficCountGlitch count(dynamic raw) {
    if (raw
        case {
          'received': final int received,
          'sent': final int sent,
          'requests': final int requests,
        }
        when received >= 0 && sent >= 0 && requests >= 0) {
      return LiveSyncTrafficCountGlitch(received, sent, requests);
    }
    throw const LiveSyncErrorGlitch('invalid_response');
  }

  Map<String, LiveSyncTrafficCountGlitch> counts(dynamic raw) {
    if (raw is! Map) throw const LiveSyncErrorGlitch('invalid_response');
    return {for (final e in raw.entries) '${e.key}': count(e.value)};
  }

  final days = response['days'];
  if (days is! List || days.length > liveSyncTrafficRetentionDaysGlitch) {
    throw const LiveSyncErrorGlitch('invalid_response');
  }
  return LiveSyncTrafficReportGlitch(
    [
      for (final day in days)
        if (day case {'day': final String name})
          LiveSyncTrafficDayGlitch(
            name,
            count(day),
            devices: counts(day['devices']),
            kinds: counts(day['kinds']),
          )
        else
          throw const LiveSyncErrorGlitch('invalid_response'),
    ],
    allDevices: true,
    utc: response['timezone'] == 'UTC',
  );
}

final liveSyncTrafficDeviceNamesProviderGlitch = Provider.autoDispose(
  (ref) => {
    for (final device in ref.watch(liveSyncAccountProviderGlitch).devices)
      if (device case {'id': final String id, 'name': final String name})
        id: name,
  },
);

final liveSyncTrafficProviderGlitch =
    FutureProvider.autoDispose<LiveSyncTrafficReportGlitch>((ref) async {
      final scope = ref.watch(
        liveSyncAccountProviderGlitch.select((state) => state.session?.scope),
      );
      if (scope != null) {
        final account = ref.read(liveSyncAccountProviderGlitch.notifier);
        final info = await account.request(scope, 'info');
        if (info['capabilities'] case final List capabilities
            when capabilities.contains('traffic_stats')) {
          final report = parseLiveSyncTrafficGlitch(
            await account.request(
              scope,
              'traffic?days=$liveSyncTrafficWindowDaysGlitch'
              '&offset=${LiveSyncTrafficStoreGlitch.offset().inMinutes}',
            ),
          );
          unawaited(account.refreshDevices());
          return report;
        }
      }
      return LiveSyncTrafficStoreGlitch.report();
    }, retry: (_, _) => null);
