import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/live_sync/account_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/traffic_glitch.dart';

class _AccountGlitch extends LiveSyncAccountGlitch {
  _AccountGlitch(this.responses);
  final Map<String, Object> responses;
  final asked = <String>[];
  var refreshed = 0;

  @override
  LiveSyncStateGlitch build() {
    ready = Future.value();
    return LiveSyncStateGlitch(
      loaded: true,
      session: LiveSyncSessionGlitch('https://sync.example', {
        'account_id': 'a',
        'device_id': 'd1',
        'email': 'user',
        'access_token': 't',
        'refresh_token': 'r',
        'access_expires': '2030-01-01T00:00:00Z',
        'refresh_expires': '2030-01-01T00:00:00Z',
      }),
    );
  }

  @override
  Future<Map<String, dynamic>> request(
    String scope,
    String path, {
    String method = 'GET',
    Map<String, dynamic> body = const {},
    int protocol = 3,
    Set<String> features = const {},
  }) async {
    asked.add(path);
    final response = responses[path];
    if (response is Map<String, dynamic>) return response;
    throw const LiveSyncErrorGlitch('network_error');
  }

  @override
  Future<void> refreshDevices() async => refreshed++;
}

void main() {
  late Directory directory;
  late File file;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('glitch-traffic-');
    file = File('${directory.path}/traffic.json');
    LiveSyncTrafficStoreGlitch.file.file = () async => file;
    LiveSyncTrafficStoreGlitch.now = () => DateTime.utc(2026, 11, 25, 23, 30);
    LiveSyncTrafficStoreGlitch.offset = () => Duration.zero;
  });

  tearDown(() async {
    LiveSyncTrafficStoreGlitch.now = DateTime.now;
    LiveSyncTrafficStoreGlitch.offset = LiveSyncTrafficStoreGlitch.localOffset;
    await directory.delete(recursive: true);
  });

  Future<Map<String, dynamic>> saved() async =>
      jsonDecode(await file.readAsString()) as Map<String, dynamic>;

  test('sizes are shown in B, KB, MB and GB', () {
    expect(formatBytesGlitch(0), '0 B');
    expect(formatBytesGlitch(1023), '1023 B');
    expect(formatBytesGlitch(1024), '1.0 KB');
    expect(formatBytesGlitch(1536), '1.5 KB');
    expect(formatBytesGlitch(5 * 1024 * 1024), '5.0 MB');
    expect(formatBytesGlitch(3 * 1024 * 1024 * 1024), '3.0 GB');
    expect(formatBytesGlitch(2048 * 1024 * 1024 * 1024), '2048.0 GB');
  });

  test('the local counter follows the device day, not the UTC day', () async {
    LiveSyncTrafficStoreGlitch.offset = () => const Duration(hours: 9);
    await LiveSyncTrafficStoreGlitch.add(1, 2);
    LiveSyncTrafficStoreGlitch.now = () => DateTime.utc(2026, 11, 26, 14, 59);
    await LiveSyncTrafficStoreGlitch.add(3, 4);
    LiveSyncTrafficStoreGlitch.now = () => DateTime.utc(2026, 11, 26, 15);
    await LiveSyncTrafficStoreGlitch.add(5, 6);
    LiveSyncTrafficStoreGlitch.offset = () => const Duration(hours: -10);
    await LiveSyncTrafficStoreGlitch.add(7, 8);
    expect(await saved(), {
      '2026-11-26': [11, 14, 3],
      '2026-11-27': [5, 6, 1],
    });
    expect(
      liveSyncTrafficDayGlitch(
        DateTime.utc(2026, 11, 25, 18, 30),
        const Duration(hours: 5, minutes: 30),
      ),
      '2026-11-26',
    );
  });

  test('the local counter adds per day and rolls over', () async {
    await LiveSyncTrafficStoreGlitch.add(10, 20);
    await LiveSyncTrafficStoreGlitch.add(1, 2);
    LiveSyncTrafficStoreGlitch.now = () => DateTime.utc(2026, 11, 26, 0, 1);
    await LiveSyncTrafficStoreGlitch.add(5, 6);
    expect(await saved(), {
      '2026-11-25': [11, 22, 2],
      '2026-11-26': [5, 6, 1],
    });
    final report = await LiveSyncTrafficStoreGlitch.report();
    expect(report.allDevices, isFalse);
    expect(report.days.map((d) => d.day), ['2026-11-25', '2026-11-26']);
    expect(report.total.sent, 16);
    expect(report.total.received, 28);
    expect(report.total.requests, 3);
  });

  test('the local counter keeps 90 days', () async {
    await LiveSyncTrafficStoreGlitch.add(1, 1);
    LiveSyncTrafficStoreGlitch.now = () => DateTime.utc(2027, 2, 22, 12);
    await LiveSyncTrafficStoreGlitch.add(2, 2);
    expect((await saved()).keys, ['2026-11-25', '2027-02-22']);
    LiveSyncTrafficStoreGlitch.now = () => DateTime.utc(2027, 2, 23, 12);
    await LiveSyncTrafficStoreGlitch.add(3, 3);
    expect((await saved()).keys, ['2027-02-22', '2027-02-23']);
  });

  test('concurrent adds are all counted', () async {
    await Future.wait([
      for (var i = 0; i < 50; i++) LiveSyncTrafficStoreGlitch.add(3, 5),
    ]);
    expect(await saved(), {
      '2026-11-25': [150, 250, 50],
    });
  });

  test(
    'an unreadable file starts empty and a failed write is ignored',
    () async {
      await file.writeAsString('{"2026-11-25":"x","bad":[1,2,3]}');
      await LiveSyncTrafficStoreGlitch.add(1, 2);
      expect(await saved(), {
        '2026-11-25': [1, 2, 1],
      });
      LiveSyncTrafficStoreGlitch.file.file = () async =>
          throw const FileSystemException('unavailable');
      await LiveSyncTrafficStoreGlitch.add(1, 2);
    },
  );

  final server = {
    'timezone': 'UTC',
    'days': [
      {
        'day': '2026-11-24',
        'received': 100,
        'sent': 900,
        'requests': 4,
        'devices': {
          'd1': {'received': 100, 'sent': 900, 'requests': 4},
        },
        'kinds': {
          'push': {'received': 100, 'sent': 50, 'requests': 1},
          'pull': {'received': 0, 'sent': 850, 'requests': 3},
        },
      },
      {
        'day': '2026-11-25',
        'received': 2000,
        'sent': 3000,
        'requests': 6,
        'devices': {
          'd1': {'received': 500, 'sent': 500, 'requests': 2},
          'd2': {'received': 1500, 'sent': 2500, 'requests': 4},
        },
        'kinds': {
          'pull': {'received': 2000, 'sent': 3000, 'requests': 6},
        },
      },
    ],
  };

  test('a server report is read from the device side and summarised', () {
    final report = parseLiveSyncTrafficGlitch(server);
    expect(report.allDevices, isTrue);
    expect(report.days.first.count.sent, 100);
    expect(report.days.first.count.received, 900);
    expect(report.total.bytes, 6000);
    expect(report.total.requests, 10);
    expect(report.busiest!.day, '2026-11-25');
    final devices = report.breakdown((day) => day.devices);
    expect(devices.keys, ['d2', 'd1']);
    expect(devices['d2']!.bytes, 4000);
    expect(devices['d1']!.bytes, 2000);
    final kinds = report.breakdown((day) => day.kinds);
    expect(kinds.keys.first, 'pull');
    expect(kinds['pull']!.bytes, 5850);
    expect(report.recent('2026-11-25', 1).days.single.day, '2026-11-25');
    expect(report.recent('2026-11-24', 30).total.bytes, 1000);
    expect(report.recent('2026-12-25', 30).days, isEmpty);
    for (final bad in [
      <String, dynamic>{},
      {'days': 'x'},
      {
        'days': [
          {'day': '2026-11-25', 'received': -1, 'sent': 0, 'requests': 0},
        ],
      },
      {
        'days': [
          {'day': 1, 'received': 1, 'sent': 0, 'requests': 0},
        ],
      },
    ]) {
      expect(
        () => parseLiveSyncTrafficGlitch(bad),
        throwsA(isA<LiveSyncErrorGlitch>()),
      );
    }
  });

  ProviderContainer container(_AccountGlitch account) {
    final result = ProviderContainer(
      overrides: [liveSyncAccountProviderGlitch.overrideWith(() => account)],
    );
    addTearDown(result.dispose);
    result.listen(liveSyncTrafficProviderGlitch, (_, _) {});
    return result;
  }

  test('the server report is used when the capability is advertised', () async {
    final account = _AccountGlitch({
      'info': {
        'capabilities': ['traffic_stats'],
      },
      'traffic?days=30&offset=0': server,
    });
    final report = await container(account)
        .read(liveSyncTrafficProviderGlitch.future);
    expect(report.allDevices, isTrue);
    expect(report.days.length, 2);
    expect(account.asked, ['info', 'traffic?days=30&offset=0']);
    expect(report.utc, isTrue);
    expect(account.refreshed, 1);
  });

  test('this device is shown when the capability is absent', () async {
    await LiveSyncTrafficStoreGlitch.add(7, 9);
    final account = _AccountGlitch({
      'info': {
        'capabilities': ['sync_v3'],
      },
    });
    final report = await container(account)
        .read(liveSyncTrafficProviderGlitch.future);
    expect(report.allDevices, isFalse);
    expect(report.days.single.count.sent, 7);
    expect(report.days.single.count.received, 9);
    expect(account.asked, ['info']);
  });

  test('a failed request is an error', () async {
    await expectLater(
      container(_AccountGlitch({})).read(liveSyncTrafficProviderGlitch.future),
      throwsA(isA<LiveSyncErrorGlitch>()),
    );
  });
}
