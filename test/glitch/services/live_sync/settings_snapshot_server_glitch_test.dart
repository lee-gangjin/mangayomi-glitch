import 'package:flutter/foundation.dart';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mangayomi/services/live_sync/account_glitch.dart';
import 'package:mangayomi/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/services/live_sync/setting_start_glitch.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const server = String.fromEnvironment('LIVE_SYNC_TEST_URL');
  const old = String.fromEnvironment('LIVE_SYNC_ROLLBACK_URL');
  test(
    'actual partial settings page rollback renegotiates and restarts legacy snapshot',
    () async {
      expect(server, startsWith('http://127.0.0.1:'));
      expect(old, startsWith('http://127.0.0.1:'));
      final overrides = HttpOverrides.current;
      HttpOverrides.global = null;
      final client = http.Client();
      final api = LiveSyncApiGlitch(client);
      addTearDown(() {
        client.close();
        HttpOverrides.global = overrides;
      });
      for (var attempt = 0; attempt < 16; attempt++) {
        final login = {
          'email': 'pages-${DateTime.now().microsecondsSinceEpoch}@example.com',
          'password': 'synthetic-pages-only-password',
        };
        await api.request(server, 'register', body: login);
        final session = LiveSyncSessionGlitch(
          server,
          await api.request(
            server,
            'login',
            body: {...login, 'device_name': 'pages'},
          ),
        );
        try {
          final initial = await api.request(
            server,
            'snapshot',
            token: session.accessToken,
          );
          var sequence = 0;
          var cursor = initial['cursor'];
          Future<void> push(String entity, Map<String, dynamic> fields) async {
            final response = await api.request(
              server,
              'push',
              token: session.accessToken,
              body: {
                'id': liveSyncIDGlitch(),
                'sequence': '${++sequence}',
                'cursor': cursor,
                'library_epoch': initial['library_epoch'],
                'groups': [
                  {
                    'entity': {'kind': 'settings', 'url': entity},
                    'generation': '1',
                    'work_generation': '1',
                    'changes': [
                      for (final entry in fields.entries)
                        {
                          'id': liveSyncIDGlitch(),
                          'field': 'preference.${entry.key}',
                          'operation': 'set',
                          'base_revision': '0',
                          'value': {'value': entry.value},
                        },
                    ],
                  },
                ],
              },
            );
            expect(
              (response['acks'] as List).every(
                (ack) => ack['status'] == 'accepted',
              ),
              true,
            );
            cursor = response['next_cursor'] ?? cursor;
          }

          await push('reader', {'reader_mode': 0});
          await push('glitch', {'general.userAgent': 'server-before-rollback'});
          final peek = await api.request(
            server,
            'snapshot',
            token: session.accessToken,
            body: {
              'kinds': ['settings'],
            },
          );
          if ((peek['items'] as List).first['entity']['url'] != 'reader') {
            continue;
          }
          for (var first = 0; first < 200; first += 50) {
            await push('glitch', {
              for (var i = first; i < first + 50; i++)
                'client.synthetic_$i': List.filled(12000, 'x').join(),
            });
          }
          var rolledBack = false, refreshes = 0;
          final calls = <Map<String, dynamic>>[];
          final result = await fetchLiveSyncSettingsGlitch(
            (body) async {
              final request = {
                for (final e in body.entries)
                  if (e.key != 'id') e.key: e.value,
              };
              calls.add({'old': rolledBack, 'keys': request.keys.toList()});
              final response = await api.request(
                rolledBack ? old : server,
                'snapshot',
                token: session.accessToken,
                body: request,
              );
              if (!rolledBack) {
                expect(response['cursor'], '');
                expect(response['next_page'], isNotEmpty);
                expect(
                  (response['items'] as List).single['entity']['url'],
                  'reader',
                );
                rolledBack = true;
                await push('glitch', {
                  'general.userAgent': 'server-after-rollback',
                });
              }
              return response;
            },
            settingsOnly: true,
            refreshSettingsOnly: () async {
              refreshes++;
              return ((await api.handshake(old))['capabilities'] as List)
                  .contains('snapshot_kinds_v1');
            },
          );
          expect(refreshes, 1);
          expect(
            result['fields']['preference.general.userAgent']['value']['value'],
            'server-after-rollback',
          );
          expect(calls[0], {
            'old': false,
            'keys': ['kinds'],
          });
          expect(calls[1], {
            'old': true,
            'keys': ['page'],
          });
          expect(calls[2], {'old': true, 'keys': <String>[]});
          expect(jsonEncode(result['fields']).length, greaterThan(2000000));
          debugPrintSynchronously(
            'SETTINGS_ROLLBACK_METRIC ${jsonEncode({'requests': calls, 'renegotiations': refreshes, 'fields': (result['fields'] as Map).length})}',
          );
          return;
        } finally {
          await api.request(
            server,
            'account',
            method: 'DELETE',
            token: session.accessToken,
            body: {'password': login['password']},
          );
        }
      }
      fail('No reader-first fixture after 16 synthetic accounts');
    },
    skip: server.isEmpty || old.isEmpty,
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
