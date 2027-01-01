import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/live_sync_record_glitch.dart';
import 'package:mangayomi/providers/browse_layout_glitch.dart';
import 'package:mangayomi/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/services/live_sync/account_glitch.dart';
import 'package:mangayomi/services/live_sync/app_settings_glitch.dart';
import 'package:mangayomi/services/live_sync/codec_glitch.dart';
import 'package:mangayomi/services/live_sync/setting_entries_glitch.dart';
import 'package:mangayomi/services/live_sync/share_groups_glitch.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';

Map<String, dynamic> _fieldsGlitch(Map<String, dynamic> server) => {
  for (final entry in server.entries)
    'preference.${entry.key}': {
      'revision': '1',
      'value': {'value': entry.value},
    },
};

class _DeviceGlitch {
  _DeviceGlitch(this.local);
  Map<String, dynamic> local;
  Map<String, dynamic> before = {};

  Map<String, dynamic> capture() {
    final value = splitSettingEntriesGlitch({'extension_exit': local}, before);
    final changed = {
      for (final entry in value.entries)
        if (!before.containsKey(entry.key) || before[entry.key] != entry.value)
          entry.key: entry.value,
    };
    before = value;
    return changed;
  }

  void receive(Map<String, dynamic> server) {
    local = Map<String, dynamic>.from(
      mergedSettingEntriesGlitch(
        'extension_exit',
        local,
        _fieldsGlitch(server),
        before,
      ) as Map,
    );
    before = rememberedSettingEntriesGlitch(
      splitSettingEntriesGlitch({'extension_exit': local}, before),
      _fieldsGlitch(server),
      before,
    );
  }
}

void main() {
  test('entry keys keep the whole-map shapes, groups and limits', () {
    final pin = '$browsePinPrefixGlitch${'a' * 64}';
    for (final entry in <String, dynamic>{
      'extension_exit.42': 'assistant',
      'extension_exit.-9': 'node:home',
      'extension_reading.42': 'webtoon',
      'extension_upscale.manga.42': 'remote',
      'extension_upscale.video.42': 'metalFx',
      pin: true,
    }.entries) {
      expect(validLiveSyncSettingGlitch(entry.key, entry.value), isTrue);
      expect(validLiveSyncSettingGlitch(entry.key, null), isTrue);
    }
    for (final entry in <String, dynamic>{
      'extension_exit.42': 'direct',
      'extension_exit.042': 'assistant',
      'extension_exit.x': null,
      'extension_exit.': 'assistant',
      'extension_reading.42': 'sideways',
      'extension_upscale.42': 'remote',
      'extension_upscale.manga.42': 'metalFx',
      'extension_upscale.video.42': 'remote',
      pin: false,
      '$browsePinPrefixGlitch${'a' * 63}': true,
      '$browsePinPrefixGlitch${'A' * 64}': true,
      '${browsePinPrefixGlitch}42': true,
    }.entries) {
      expect(
        validLiveSyncSettingGlitch(entry.key, entry.value),
        isFalse,
        reason: entry.key,
      );
    }
    expect(liveSyncSettingGroupGlitch('extension_exit.42'), 'extension_exit');
    expect(
      liveSyncSettingGroupGlitch('extension_upscale.video.42'),
      'extension_upscale',
    );
    expect(liveSyncSettingGroupGlitch(pin), 'browse_settings');
    expect(
      liveSyncShareGroupsGlitch.expand((group) => group.keys),
      isNot(contains(startsWith('browse_pin'))),
    );
    expect(LiveSyncAccountGlitch().supportsSettingEntries, isFalse);
    expect(LiveSyncAccountGlitch().supportsBrowsePins, isFalse);
  });

  test('whole maps split into entries and removed ones become null', () {
    final values = <String, dynamic>{
      'extension_exit': {'1': 'assistant'},
      'extension_upscale': {
        'manga': {'2': 'remote'},
        'video': {'3': 'anime4k'},
      },
      'sni_fragmentation': true,
    };
    final before = <String, dynamic>{
      'extension_exit.1': 'node:old',
      'extension_exit.5': 'assistant',
      'extension_reading.6': 'ltr',
      'extension_upscale.video.7': 'off',
    };
    expect(splitSettingEntriesGlitch(values, before), {
      'extension_exit.1': 'assistant',
      'extension_exit.5': null,
      'extension_upscale.manga.2': 'remote',
      'extension_upscale.video.3': 'anime4k',
      'extension_upscale.video.7': null,
      'sni_fragmentation': true,
    });
  });

  test('edits to different sources on two devices both survive', () {
    final server = <String, dynamic>{};
    final a = _DeviceGlitch({'1': 'assistant'});
    final b = _DeviceGlitch({'2': 'node:home'});
    server.addAll(a.capture());
    server.addAll(b.capture());
    a.receive(server);
    b.receive(server);
    expect(a.local, {'1': 'assistant', '2': 'node:home'});
    expect(b.local, a.local);
    expect(a.capture(), isEmpty);
    expect(b.capture(), isEmpty);
  });

  test('the same source edited twice ends on the later upload', () {
    final server = <String, dynamic>{};
    final a = _DeviceGlitch({'1': 'assistant'});
    final b = _DeviceGlitch({'1': 'node:home'});
    server.addAll(a.capture());
    server.addAll(b.capture());
    a.receive(server);
    b.receive(server);
    expect(a.local, {'1': 'node:home'});
    expect(b.local, a.local);
  });

  test('a removal reaches the other device and is not sent back', () {
    final server = <String, dynamic>{};
    final a = _DeviceGlitch({'1': 'assistant', '2': 'node:home'});
    final b = _DeviceGlitch({});
    server.addAll(a.capture());
    b.receive(server);
    expect(b.local, a.local);
    a.local.remove('1');
    expect(a.capture(), {'extension_exit.1': null});
    server['extension_exit.1'] = null;
    b.receive(server);
    expect(b.local, {'2': 'node:home'});
    expect(b.capture(), isEmpty);
    a.receive(server);
    expect(a.local, {'2': 'node:home'});
  });

  test('an edit not captured yet outlives an update for other sources', () {
    final server = <String, dynamic>{'extension_exit.1': 'assistant'};
    final b = _DeviceGlitch({})..receive(server);
    b.local['1'] = 'node:mine';
    b.local['9'] = 'assistant';
    server['extension_exit.2'] = 'node:theirs';
    b.receive(server);
    expect(b.local, {'1': 'node:mine', '9': 'assistant', '2': 'node:theirs'});
    expect(b.capture(), {
      'extension_exit.1': 'node:mine',
      'extension_exit.9': 'assistant',
    });
  });

  test('entries the server holds but this device never applied stay', () {
    final b = _DeviceGlitch({'1': 'assistant'});
    b.capture();
    expect(b.capture(), isEmpty);
    b.local.remove('1');
    expect(b.capture(), {'extension_exit.1': null});
    expect(splitSettingEntriesGlitch({'sni_fragmentation': true}, b.before), {
      'sni_fragmentation': true,
    });
  });

  test('an old whole map on either side seeds entries without loss', () {
    final before = expandSettingEntriesGlitch({
      'extension_exit': {'1': 'assistant', '2': 'node:home', '3': 'node:c'},
    });
    final b = _DeviceGlitch({'1': 'assistant', '2': 'node:mine', '4': 'node:d'})
      ..before = before;
    final fields = _fieldsGlitch({
      'extension_exit': {'1': 'node:theirs', '2': 'node:home', '5': 'node:e'},
    });
    final merged = mergedSettingEntriesGlitch(
      'extension_exit',
      b.local,
      fields,
      b.before,
    );
    expect(merged, {
      '1': 'node:theirs',
      '2': 'node:mine',
      '4': 'node:d',
      '5': 'node:e',
    });
    expect(b.capture(), {
      'extension_exit.2': 'node:mine',
      'extension_exit.3': null,
      'extension_exit.4': 'node:d',
    });
    expect(
      mergedSettingEntriesGlitch(
        'extension_exit',
        {'1': 'assistant'},
        {
          ...fields,
          ..._fieldsGlitch({'extension_exit.5': null, 'extension_exit.x': 'a'}),
        },
        const {},
      ),
      {'1': 'node:theirs', '2': 'node:home'},
    );
    expect(
      mergedSettingEntriesGlitch(
        'extension_upscale',
        {
          'manga': {'1': 'remote'},
          'video': <String, dynamic>{},
        },
        _fieldsGlitch({
          'extension_upscale.video.2': 'anime4k',
          'extension_upscale.manga.3': 'metalFx',
        }),
        const {},
      ),
      {
        'manga': {'1': 'remote'},
        'video': {'2': 'anime4k'},
      },
    );
  });

  test('a server removal applies on a device that lost its journal', () {
    final b = _DeviceGlitch({
      '1': 'assistant',
      '2': 'node:home',
      '3': 'node:c',
    });
    b.receive({'extension_exit.1': null, 'extension_exit.2': 'node:theirs'});
    expect(b.local, {'2': 'node:theirs', '3': 'node:c'});
    expect(b.capture(), {'extension_exit.3': 'node:c'});
  });

  test('journal migration and pins against a database', () async {
    final http = HttpOverrides.current;
    HttpOverrides.global = null;
    try {
      await Isar.initializeIsarCore(download: true);
    } finally {
      HttpOverrides.global = http;
    }
    final dir = Directory.systemTemp.createTempSync('setting-entries');
    final db = await Isar.open(
      [SourceSchema, LiveSyncRecordGlitchSchema],
      directory: dir.path,
      name: 'entries',
    );
    addTearDown(() async {
      await db.close();
      dir.deleteSync(recursive: true);
    });
    final journal = LiveSyncJournalGlitch(db, 'test');
    Source source(int id, {bool added = true, bool pinned = false}) => Source(
      id: id,
      name: 'source $id',
      lang: 'ko',
      itemType: ItemType.manga,
      isAdded: added,
      isPinned: pinned,
      repo: Repo(jsonUrl: 'https://example.com/repo'),
    );
    String key(int id) =>
        '$browsePinPrefixGlitch${browseSourceKeyGlitch(source(id))}';

    db.writeTxnSync(() {
      journal.captureSync(
        const LiveSyncSettingsGlitch({
          'extension_exit': {'1': 'assistant'},
        }),
      );
      journal.captureSync(
        const LiveSyncSettingsGlitch({
          'extension_exit': {'1': 'assistant', '2': 'node:home'},
          'sni_fragmentation': true,
        }),
      );
      migrateSettingEntriesGlitch(journal);
      migrateSettingEntriesGlitch(journal);
    });
    final local = jsonDecode(journal.getSync('local', 'settings/glitch')!.data);
    const expanded = {
      'extension_exit.1': 'assistant',
      'extension_exit.2': 'node:home',
      'sni_fragmentation': true,
    };
    expect(local['value'], expanded);
    expect(settingEntriesBeforeGlitch(journal), expanded);
    final pending = jsonDecode(
      journal.getSync('outbox', local['tail'] as String)!.data,
    );
    expect(pending['after'], expanded);
    expect(pending['before'], isNull);

    db.writeTxnSync(() {
      db.sources.putAllSync([
        source(1, pinned: true),
        source(2),
        source(3, added: false, pinned: true),
        source(4),
      ]);
    });
    final captured = liveSyncBrowsePinsGlitch(db, {key(2): true});
    expect(captured, {key(1): true, key(2): null});
    expect(
      captured.entries.every(
        (entry) => validLiveSyncSettingGlitch(entry.key, entry.value),
      ),
      isTrue,
    );

    final fields = _fieldsGlitch({
      key(1): null,
      key(2): true,
      key(3): null,
      key(4): true,
      key(99): true,
    });
    db.writeTxnSync(
      () => applyLiveSyncBrowsePinsGlitch(db, fields, {
        key(1): true,
        key(4): true,
      }),
    );
    expect(db.sources.getSync(1)!.isPinned, isFalse);
    expect(db.sources.getSync(2)!.isPinned, isTrue);
    expect(db.sources.getSync(3)!.isPinned, isTrue);
    expect(db.sources.getSync(4)!.isPinned, isFalse);
    expect(liveSyncBrowsePinsGlitch(db, {key(1): true, key(99): true}), {
      key(1): null,
      key(2): true,
    });

    db.writeTxnSync(
      () => applyLiveSyncBrowsePinsGlitch(
        db,
        _fieldsGlitch({key(2): null}),
        const {},
      ),
    );
    expect(db.sources.getSync(2)!.isPinned, isFalse);
    expect(liveSyncBrowsePinsGlitch(db, const {}), isEmpty);

    final upgraded = LiveSyncJournalGlitch(db, 'upgraded');
    db.writeTxnSync(() {
      upgraded.captureSync(
        const LiveSyncSettingsGlitch({
          'extension_reading': {'1': 'rtl', '3': 'rtl'},
        }),
      );
      db.liveSyncRecordGlitchs
          .filter()
          .scopeEqualTo('upgraded')
          .kindEqualTo('outbox')
          .deleteAllSync();
      upgraded.captureSync(
        const LiveSyncSettingsGlitch({
          'extension_reading': {'1': 'rtl', '777': 'ltr'},
        }),
      );
      migrateSettingEntriesGlitch(upgraded);
    });
    const removed = {
      'extension_reading.1': 'rtl',
      'extension_reading.777': 'ltr',
      'extension_reading.3': null,
    };
    expect(settingEntriesBeforeGlitch(upgraded), removed);
    final unsent = db.liveSyncRecordGlitchs
        .filter()
        .scopeEqualTo('upgraded')
        .kindEqualTo('outbox')
        .findAllSync()
        .single;
    expect(jsonDecode(unsent.data)['after'], removed);
    final sent = db.writeTxnSync(
      () => LiveSyncCodecGlitch(upgraded).prepare(unsent),
    );
    expect(
      {
        for (final mutation in sent['mutations'] as List)
          mutation['field']: mutation['value'],
      },
      {
        'preference.extension_reading.777': {'value': 'ltr'},
        'preference.extension_reading.3': {'value': null},
      },
    );

    db.writeTxnSync(() {
      db.sources.putAllSync([
        for (var id = 100; id <= 100 + settingEntryLimitGlitch; id++)
          source(id, pinned: true),
      ]);
    });
    expect(liveSyncBrowsePinsGlitch(db, const {}), isEmpty);
  });
}
