import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mangayomi/services/live_sync/account_glitch.dart';
import 'package:mangayomi/repositories/live_sync_journal_glitch.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const server = String.fromEnvironment('LIVE_SYNC_TEST_URL');
  test(
    'field delta websocket carries changed fields and reconnects at the saved cursor',
    () async {
      expect(server, startsWith('http://127.0.0.1:'));
      final overrides = HttpOverrides.current;
      HttpOverrides.global = null;
      final client = http.Client();
      final api = LiveSyncApiGlitch(client);
      final identity = {
        'email': 'socket-${DateTime.now().microsecondsSinceEpoch}@example.com',
        'password': 'synthetic-socket-only-password',
      };
      await api.request(server, 'register', body: identity);
      final sessions = <LiveSyncSessionGlitch>[];
      for (final name in ['a', 'b']) {
        sessions.add(
          LiveSyncSessionGlitch(
            server,
            await api.request(
              server,
              'login',
              body: {...identity, 'device_name': name},
            ),
          ),
        );
      }
      addTearDown(() async {
        await api.request(
          server,
          'account',
          method: 'DELETE',
          token: sessions[0].accessToken,
          body: {'password': identity['password']},
        );
        client.close();
        HttpOverrides.global = overrides;
      });
      final start = await api.request(
        server,
        'snapshot',
        token: sessions[0].accessToken,
      );
      var cursor = start['cursor'];
      var sequence = 0;
      var revision = '0';
      Future<void> push(bool value) async {
        final result = await api.request(
          server,
          'push',
          token: sessions[0].accessToken,
          body: {
            'id': liveSyncIDGlitch(),
            'sequence': '${++sequence}',
            'cursor': cursor,
            'library_epoch': start['library_epoch'],
            'groups': [
              {
                'entity': {
                  'kind': 'work',
                  'source_key': 'synthetic',
                  'url': '/work/1',
                },
                'generation': '1',
                'work_generation': '1',
                'changes': [
                  {
                    'id': liveSyncIDGlitch(),
                    'field': 'favorite',
                    'base_revision': revision,
                    'operation': 'set',
                    'value': value,
                  },
                  if (sequence == 1)
                    {
                      'id': liveSyncIDGlitch(),
                      'field': 'metadata',
                      'base_revision': '0',
                      'operation': 'set',
                      'value': {'name': 'Synthetic', 'item_type': 'manga'},
                    },
                ],
              },
            ],
          },
        );
        expect(
          (result['acks'] as List).every((ack) => ack['status'] == 'accepted'),
          true,
        );
        revision = result['states'][0]['fields']['favorite']['revision'];
        cursor = result['next_cursor'];
      }

      await push(true);
      for (final value in [false, true]) {
        final socket = await WebSocket.connect(
          '${server.replaceFirst('http:', 'ws:')}/api/live/v3/events',
          headers: {
            'Authorization': 'Bearer ${sessions[1].accessToken}',
            'X-Live-Sync-Features':
                'lenient_identity,ws_changes_v1,field_delta_v1',
          },
        );
        final messages = StreamIterator(socket);
        try {
          expect(
            await messages.moveNext().timeout(const Duration(seconds: 10)),
            true,
          );
          expect(jsonDecode(messages.current)['cursor'], cursor);
          final before = cursor;
          await push(value);
          expect(
            await messages.moveNext().timeout(const Duration(seconds: 10)),
            true,
          );
          final frame = jsonDecode(messages.current);
          expect(frame['type'], 'changed');
          expect(frame['from_cursor'], before);
          expect(frame['cursor'], cursor);
          final state = (frame['changes'] as List).single;
          expect(state['delta'], true);
          expect((state['fields'] as Map).keys, ['favorite']);
          expect(state['fields']['favorite']['value'], value);
          debugPrintSynchronously(
            'SOCKET_FIELD_METRIC ${jsonEncode({'bytes': utf8.encode(messages.current as String).length, 'reconnect': value, 'delta': true, 'fields': (state['fields'] as Map).length})}',
          );
        } finally {
          await socket.close();
          await messages.cancel();
        }
      }
    },
    skip: server.isEmpty,
    timeout: const Timeout(Duration(minutes: 1)),
  );
}
