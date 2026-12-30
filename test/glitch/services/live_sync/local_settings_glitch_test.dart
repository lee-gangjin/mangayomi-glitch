import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:http/io_client.dart';
import 'package:mangayomi/glitch/models/live_sync_record_glitch.dart';
import 'package:mangayomi/glitch/modules/more/data_and_storage/providers/glitch_settings_backup_glitch.dart';
import 'package:mangayomi/glitch/providers/video_enhance_glitch.dart';
import 'package:mangayomi/glitch/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/account_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/app_settings_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/codec_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/glitch_options_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/local_settings_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/outbox_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/protocol_v3_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/settings_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/share_groups_glitch.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

class _Account extends LiveSyncAccountGlitch {
  _Account(this.clientSettings);
  final bool clientSettings;
  @override
  bool get supportsClientSettings => clientSettings;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late Isar db;
  late LiveSyncJournalGlitch journal;
  late PathProviderPlatform paths;
  setUpAll(() async {
    final overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    try {
      await Isar.initializeIsarCore(download: true);
    } finally {
      HttpOverrides.global = overrides;
    }
  });
  setUp(() async {
    root = await Directory.systemTemp.createTemp('local-upscale-sync-');
    paths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Paths(root.path);
    db = await Isar.open([LiveSyncRecordGlitchSchema], directory: root.path);
    journal = LiveSyncJournalGlitch(db, 'test');
  });
  tearDown(() async {
    await db.close();
    PathProviderPlatform.instance = paths;
    await root.delete(recursive: true);
  });

  const retired = {
    'enableDiscordRpc': true,
    'hideDiscordRpcInIncognito': false,
    'rpcShowReadingWatchingProgress': true,
    'rpcShowTitle': true,
    'rpcShowCoverImage': true,
  };
  final retiredSync = {
    for (final entry in retired.entries) 'general.${entry.key}': entry.value,
  };
  final legacy = {
    ...retiredSync,
    'manga_upscale': 'off',
    'download_upscale': 'off',
    'remote_upscale': {'enabled': false},
    'extension_upscale': {'manga': {}, 'video': {}},
    'extension_upscale.manga.42': null,
    'extension_upscale.video.43': 'off',
    'upscale_options': {'neural_engine': false},
    'video_enhance': {
      'interpolation': 'off',
      'upscale': 'off',
      'overlay': true,
    },
    'sni_fragmentation': true,
    'player.speed': 1.5,
  };

  test(
    'the newest overlay wins even when an old app writes after a new app',
    () {
      Map<String, dynamic> field(String revision, bool overlay) => {
        'revision': revision,
        'value': {
          'value': {
            'overlay': overlay,
            'interpolation': 'retired',
            'upscale': 'off',
          },
        },
      };
      final fields = {
        'preference.client.video_enhance': field('9007199254740993', false),
        'preference.video_enhance': field('9007199254740994', true),
      };
      expect(liveSyncVideoEnhanceGlitch(fields), {'overlay': true});
      fields['preference.client.video_enhance'] = field(
        '9007199254740995',
        false,
      );
      expect(liveSyncVideoEnhanceGlitch(fields), {'overlay': false});
    },
  );

  const server = String.fromEnvironment('LIVE_SYNC_TEST_URL');
  test(
    'an applied legacy batch with a lost response gets new overlay identity and sequence',
    () async {
      final overrides = HttpOverrides.current;
      HttpOverrides.global = null;
      addTearDown(() => HttpOverrides.global = overrides);
      final client = IOClient(HttpClient());
      final api = LiveSyncApiGlitch(client);
      final email =
          'local-settings-${DateTime.now().microsecondsSinceEpoch}@example.com';
      const password = 'isolated integration password';
      await api.request(
        server,
        'register',
        body: {'email': email, 'password': password},
      );
      final session = LiveSyncSessionGlitch(
        server,
        await api.request(
          server,
          'login',
          body: {
            'email': email,
            'password': password,
            'device_name': 'local-settings',
          },
        ),
      );
      addTearDown(() async {
        await api.request(
          server,
          'account',
          method: 'DELETE',
          token: session.accessToken,
          body: {'password': password},
        );
        client.close();
      });
      Future<Map<String, dynamic>> send(
        String endpoint, [
        Map<String, dynamic>? body,
      ]) => api.request(
        server,
        endpoint,
        protocol: 3,
        token: session.accessToken,
        body: body ?? const {},
      );
      final snapshot = await send('snapshot');
      final mutations = [
        for (final key in [
          'manga_upscale',
          'video_enhance',
          'sni_fragmentation',
        ])
          {
            'id': liveSyncIDGlitch(),
            'entity': {'kind': 'settings', 'url': 'glitch'},
            'generation': '1',
            'field': 'preference.$key',
            'base_revision': '0',
            'operation': 'set',
            'value': {'value': legacy[key]},
          },
      ];
      late Map<String, dynamic> batch;
      db.writeTxnSync(() {
        journal.records.putAllSync([
          journal.row('control', 'cursor', snapshot['cursor']),
          journal.row('control', 'library_epoch', snapshot['library_epoch']),
          journal.row('control', 'client_settings', true),
        ]);
        batch = liveSyncBatchV3Glitch(journal, mutations);
        final row =
            journal.row('outbox', 'lost', {
                'id': 'lost',
                'before': {},
                'after': legacy,
                'basis': {},
                'mutations': mutations,
              })
              ..entity = 'settings/glitch'
              ..sealed = true;
        journal.records.putSync(row);
        journal.records.putSync(
          journal.row('control', 'batch_v3', {
            'request': batch,
            'rows': [row.id],
          }),
        );
      });
      final applied = await send('push', batch);
      expect(
        (applied['acks'] as List).every((a) => a['status'] == 'accepted'),
        true,
      );
      final outbox = LiveSyncOutboxGlitch(journal, (request) async {
        expect(request['sequence'], '2');
        expect(request['id'], isNot(batch['id']));
        final changes = [
          for (final g in request['groups'] as List) ...g['changes'] as List,
        ];
        expect(changes.map((m) => m['field']), [
          'preference.client.video_enhance',
          'preference.sni_fragmentation',
        ]);
        final overlay = changes.first;
        expect(overlay['id'], isNot(mutations[1]['id']));
        expect(overlay['base_revision'], '0');
        return send('push', request);
      });
      await outbox.push();
      expect(outbox.pending(), isEmpty);
      final result = await send('snapshot');
      final state = (result['items'] as List).single;
      final fields = state['fields'] as Map;
      expect(
        fields['preference.video_enhance']['value']['value'],
        legacy['video_enhance'],
      );
      expect(fields['preference.client.video_enhance']['value']['value'], {
        'overlay': true,
      });
      expect(fields['preference.sni_fragmentation']['value']['value'], true);
    },
    skip: server.isEmpty
        ? 'Set LIVE_SYNC_TEST_URL to an isolated server'
        : false,
  );

  test(
    'retired selections load without changing local files or backups',
    () async {
      final selection = File('${root.path}/glitch_live_sync_settings.json');
      for (final saved in [
        ['manga_upscale', 'title_upscale', 'video_enhance'],
        {
          'disabled': [
            'upscale_options',
            'remote_upscale',
            'extension_upscale',
          ],
        },
      ]) {
        await selection.writeAsString(jsonEncode(saved));
        final container = ProviderContainer();
        final selected = await container.read(
          liveSyncSettingsProviderGlitch.future,
        );
        expect(
          selected.intersection(liveSyncLocalSettingGroupsGlitch),
          isEmpty,
        );
        expect(selected, contains('video_enhance'));
        expect(jsonDecode(await selection.readAsString()), saved);
        container.dispose();
      }
      for (final group in liveSyncShareGroupsGlitch) {
        expect(group.keys.where(liveSyncLocalSettingGlitch), isEmpty);
      }
      final files = {
        for (final file in glitchBackupFilesGlitch)
          if (file.contains('upscale') ||
              file.contains('interpolation') ||
              file.contains('neural_engine'))
            file: 'local non-default value',
        '$glitchBackupOverridesDirGlitch/42': 'realcugan',
      };
      for (final entry in files.entries) {
        final file = File('${root.path}/${entry.key}');
        await file.parent.create(recursive: true);
        await file.writeAsString(entry.value);
      }
      final backup = await backupGlitchSettingsGlitch(() async => root);
      for (final entry in files.entries) {
        expect(backup[entry.key], entry.value);
      }
    },
  );

  test(
    'overlay round-trips alone with capability and accepts legacy input',
    () async {
      for (final supported in [true, false]) {
        final container = ProviderContainer(
          overrides: [
            liveSyncAccountProviderGlitch.overrideWith(
              () => _Account(supported),
            ),
          ],
        );
        await container.read(
          Provider(
            (ref) =>
                applyLiveSyncGlitchOptionsGlitch(ref, (key) => legacy[key]),
          ),
        );
        final wire = container.read(
          Provider((ref) => liveSyncGlitchOptionsGlitch(ref)),
        );
        expect(wire.keys.where(liveSyncLocalSettingGlitch), isEmpty);
        expect(wire.containsKey('video_enhance'), false);
        expect(wire.containsKey('client.video_enhance'), supported);
        if (supported) {
          expect(wire['client.video_enhance'], {'overlay': true});
          await container
              .read(
                videoEnhanceProviderGlitch(VideoEnhanceGlitch.overlay).notifier,
              )
              .set(false);
          await container.read(
            Provider(
              (ref) =>
                  applyLiveSyncGlitchOptionsGlitch(ref, (key) => wire[key]),
            ),
          );
          expect(
            await container.read(
              videoEnhanceProviderGlitch(VideoEnhanceGlitch.overlay).future,
            ),
            true,
          );
        }
        container.dispose();
      }
    },
  );

  test('legacy backups and sync ignore retired presence settings', () {
    final settings = Settings.fromJson({
      ...Settings(incognitoMode: true, userAgent: 'before').toJson(),
      ...retired,
    });
    expect(settings.incognitoMode, isTrue);
    expect(settings.toJson().keys.where(retired.containsKey), isEmpty);
    final values = {...retiredSync, 'general.userAgent': 'after'};
    expect(applyLiveSyncAppSettingsGlitch(settings, values), {
      'general.userAgent',
    });
    expect(settings.userAgent, 'after');
    expect(
      liveSyncAppSettingsGlitch(settings).keys.where(retiredSync.containsKey),
      isEmpty,
    );
  });

  test('codec never sends retired settings or deletion replacements', () {
    final fields = LiveSyncCodecGlitch(journal)
        .fields('settings/glitch', legacy, {});
    expect(fields.keys, contains('preference.sni_fragmentation'));
    expect(
      fields.keys.where(
        (key) => key.contains('upscale') || key.contains('video_enhance'),
      ),
      isEmpty,
    );
  });

  test(
    'unsealed outbox and local-only sealed rows drain without a request',
    () async {
      db.writeTxnSync(() {
        journal.captureSync(
          LiveSyncSettingsGlitch({
            for (final entry in legacy.entries)
              if (liveSyncLocalSettingGlitch(entry.key)) entry.key: entry.value,
          }),
        );
      });
      final outbox = LiveSyncOutboxGlitch(journal, (_) async {
        fail('local settings must never send a request');
      });
      await outbox.push();
      expect(outbox.pending(), isEmpty);
      db.writeTxnSync(() {
        journal.records.putSync(
          journal.row('outbox', 'sealed', {
              'id': 'sealed',
              'before': {},
              'after': {},
              'basis': {},
              'mutations': [
                {
                  'id': 'retired',
                  'entity': {'kind': 'settings', 'url': 'glitch'},
                  'field': 'preference.manga_upscale',
                  'operation': 'set',
                  'value': {'value': 'off'},
                },
              ],
            })
            ..entity = 'settings/glitch'
            ..sealed = true,
        );
      });
      await outbox.push();
      expect(outbox.pending(), isEmpty);
    },
  );

  for (final savedBatch in [false, true]) {
    test('sealed legacy outbox is filtered, saved batch=$savedBatch', () async {
      const entity = {'kind': 'settings', 'url': 'glitch'};
      final mutations = [
        for (final entry in legacy.entries)
          {
            'id': 'old-${entry.key}',
            'entity': entity,
            'generation': '1',
            'field': 'preference.${entry.key}',
            'operation': 'set',
            'base_revision': '0',
            'value': {'value': entry.value},
          },
      ];
      db.writeTxnSync(() {
        journal.records.putSync(
          journal.row('control', 'client_settings', true),
        );
        final row =
            journal.row('outbox', 'old', {
                'id': 'old',
                'before': {},
                'after': legacy,
                'basis': {},
                'mutations': mutations,
              })
              ..entity = 'settings/glitch'
              ..sealed = true;
        journal.records.putSync(row);
        if (savedBatch) {
          journal.records.putSync(
            journal.row('control', 'batch_v3', {
              'request': liveSyncBatchV3Glitch(journal, mutations),
              'rows': [row.id],
            }),
          );
        }
      });
      var requests = 0;
      final outbox = LiveSyncOutboxGlitch(journal, (body) async {
        requests++;
        if (savedBatch) expect(body['sequence'], '2');
        final changes = [
          for (final group in body['groups'] as List)
            ...group['changes'] as List,
        ];
        expect(changes, hasLength(3));
        expect(
          changes.singleWhere(
            (m) => m['field'] == 'preference.client.video_enhance',
          )['value'],
          {
            'value': {'overlay': true},
          },
        );
        expect(
          changes.map((m) => m['field']),
          contains('preference.sni_fragmentation'),
        );
        expect(
          changes.any((m) => liveSyncLocalMutationGlitch(m, entity)),
          false,
        );
        return {
          'id': body['id'],
          'sequence': body['sequence'],
          'states': [],
          'acks': [
            for (final m in changes)
              {'id': m['id'], 'status': 'accepted', 'revision': '1'},
          ],
        };
      });
      await outbox.push();
      expect(requests, 1);
      expect(outbox.pending(), isEmpty);
      expect(journal.getSync('control', 'batch_v3'), isNull);
    });
  }

  test(
    'filtering the last pending field keeps earlier acknowledgments',
    () async {
      const entity = {'kind': 'settings', 'url': 'glitch'};
      const field = {
        'revision': '1',
        'value': {'value': true},
      };
      db.writeTxnSync(() {
        journal.records.putSync(
          journal.row('outbox', 'partial', {
              'id': 'partial',
              'before': {},
              'after': {},
              'basis': {},
              'mutations': [
                {
                  'id': 'done',
                  'entity': entity,
                  'field': 'preference.sni_fragmentation',
                },
                {
                  'id': 'local',
                  'entity': entity,
                  'field': 'preference.manga_upscale',
                },
              ],
              'acks': [
                {'id': 'done', 'status': 'accepted', 'revision': '1'},
              ],
              'acked_state': {
                'id': 'settings',
                'entity': entity,
                'revision': '1',
                'generation': '1',
                'fields': {'preference.sni_fragmentation': field},
              },
            })
            ..entity = 'settings/glitch'
            ..sealed = true,
        );
      });
      final outbox = LiveSyncOutboxGlitch(
        journal,
        (_) async => fail('already acknowledged'),
      );
      await outbox.push();
      expect(outbox.pending(), isEmpty);
      final remote = jsonDecode(
        journal.getSync('remote', 'settings/glitch')!.data,
      );
      expect(remote['fields']['preference.sni_fragmentation'], field);
    },
  );
}
