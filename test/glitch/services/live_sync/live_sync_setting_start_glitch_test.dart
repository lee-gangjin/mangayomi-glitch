import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/live_sync/setting_start_glitch.dart';
import 'package:mangayomi/services/live_sync/account_glitch.dart';

void main() {
  test(
    'filtered snapshots send kinds once and never return a global cursor',
    () async {
      final requests = <Map<String, dynamic>>[];
      final setting = {
        'entity': {'kind': 'settings', 'url': 'glitch'},
        'fields': <String, dynamic>{},
      };
      final result = await fetchLiveSyncSettingsGlitch((body) async {
        requests.add(body);
        return {
          'items': requests.length == 1 ? [] : [setting],
          'cursor': '',
          'next_page': requests.length == 1 ? 'page-2' : '',
        };
      }, settingsOnly: true);
      expect(requests, [
        {
          'kinds': ['settings'],
        },
        {'page': 'page-2'},
      ]);
      expect(result, setting);
      expect(result.containsKey('cursor'), false);
    },
  );

  for (final normalResponse in [false, true]) {
    test(
      'partial filtered rollback restarts without mixing pages: $normalResponse',
      () async {
        final requests = <Map<String, dynamic>>[];
        var negotiated = 0;
        final setting = {
          'entity': {'kind': 'settings', 'url': 'glitch'},
          'fields': {'fresh': true},
        };
        final result = await fetchLiveSyncSettingsGlitch(
          (body) async {
            requests.add(body);
            if (requests.length == 1) {
              return {'items': [], 'cursor': '', 'next_page': 'partial'};
            }
            if (requests.length == 2) {
              if (!normalResponse) {
                throw const LiveSyncErrorGlitch(
                  'invalid_page',
                  httpStatus: 400,
                );
              }
              return {
                'items': [
                  {
                    ...setting,
                    'fields': {'mixed': true},
                  },
                ],
                'cursor': 'global-do-not-save',
                'next_page': '',
              };
            }
            expect(body.keys, ['id']);
            return {
              'items': [setting],
              'cursor': 'global-do-not-save',
              'next_page': '',
            };
          },
          settingsOnly: true,
          refreshSettingsOnly: () async {
            negotiated++;
            return false;
          },
        );
        expect(negotiated, 1);
        expect(requests.length, 3);
        expect(result, setting);
      },
    );
  }

  test(
    'snapshot expiry and rejection with capability retained do not downgrade',
    () async {
      for (final code in ['snapshot_expired', 'invalid_request']) {
        var requests = 0, negotiated = 0;
        await expectLater(
          fetchLiveSyncSettingsGlitch(
            (_) async {
              requests++;
              throw LiveSyncErrorGlitch(code);
            },
            settingsOnly: true,
            refreshSettingsOnly: () async {
              negotiated++;
              return true;
            },
          ),
          throwsA(isA<LiveSyncErrorGlitch>()),
        );
        expect(requests, 1);
        expect(negotiated, code == 'snapshot_expired' ? 0 : 1);
      }
    },
  );
  test(
    'reads fresh server settings across snapshot pages without uploading',
    () async {
      final requests = <Map<String, dynamic>>[];
      final server = {
        'entity': {'kind': 'settings', 'url': 'glitch'},
        'fields': {
          'preference.sni_fragmentation': {
            'value': {'value': true},
          },
        },
      };
      final result = await fetchLiveSyncSettingsGlitch((body) async {
        requests.add(body);
        return requests.length == 1
            ? {'items': [], 'next_page': 'next'}
            : {
                'items': [server],
                'next_page': '',
              };
      });
      expect(result, server);
      expect(requests[1]['id'], requests[0]['id']);
      expect(requests[1]['page'], 'next');
      expect(
        requests.every((r) => r.keys.every((k) => ['id', 'page'].contains(k))),
        isTrue,
      );
    },
  );
  test(
    'missing settings preserve local defaults, errors do not become defaults',
    () async {
      expect(
        await fetchLiveSyncSettingsGlitch(
          (_) async => {'items': [], 'next_page': ''},
        ),
        isEmpty,
      );
      await expectLater(
        fetchLiveSyncSettingsGlitch((_) async => throw StateError('offline')),
        throwsStateError,
      );
      await expectLater(
        fetchLiveSyncSettingsGlitch(
          (_) async => {'items': [], 'next_page': 'loop'},
        ),
        throwsException,
      );
    },
  );
}
