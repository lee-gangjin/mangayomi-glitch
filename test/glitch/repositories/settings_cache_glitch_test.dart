import 'dart:io';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/repositories/settings_repository.dart';

void main() {
  late Directory dir;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await Isar.initializeIsarCore(download: true);
  });

  Future<Isar> open(String name) async {
    final db = await Isar.open(
      [SettingsSchema, SourceSchema],
      directory: dir.path,
      name: name,
      inspector: false,
    );
    db.writeTxnSync(() => db.settings.putSync(Settings()..mangaGridSize = 1));
    return db;
  }

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('settings_cache');
    isar = await open('a');
  });

  tearDown(() async {
    settingsRepository.forget();
    await isar.close();
    dir.deleteSync(recursive: true);
  });

  test('the row is read once until it is written', () async {
    final first = settingsRepository.current;
    expect(identical(settingsRepository.current, first), isTrue);
    expect(identical(settingsRepository.currentOrNull, first), isTrue);

    await settingsRepository.update((s) => s.mangaGridSize = 2);
    expect(identical(settingsRepository.current, first), isFalse);
    expect(settingsRepository.current.mangaGridSize, 2);

    final held = settingsRepository.current..mangaGridSize = 3;
    await settingsRepository.save(held);
    expect(isar.settings.getSync(227)!.mangaGridSize, 3);
    expect(identical(settingsRepository.current, held), isFalse);

    await settingsRepository.updateLocalState((s) => s.mangaGridSize = 4);
    expect(settingsRepository.current.mangaGridSize, 4);
  });

  test('a write is visible to a read in the same transaction', () async {
    final before = settingsRepository.current;
    await settingsRepository.writeTransaction(() {
      settingsRepository.putSync(Settings()..mangaGridSize = 5);
      expect(settingsRepository.current.mangaGridSize, 5);
      settingsRepository.clearSync();
      expect(settingsRepository.currentOrNull, isNull);
      settingsRepository.putAllSync([Settings()..mangaGridSize = 6]);
      expect(settingsRepository.current.mangaGridSize, 6);
      settingsRepository.putSyncIn(isar, Settings()..mangaGridSize = 7);
      expect(settingsRepository.current.mangaGridSize, 7);
    });
    expect(identical(settingsRepository.current, before), isFalse);
    expect(settingsRepository.current.mangaGridSize, 7);
  });

  test('a rolled back write does not stay in the cache', () async {
    await expectLater(
      settingsRepository.writeTransaction(() {
        settingsRepository.putSync(Settings()..mangaGridSize = 9);
        expect(settingsRepository.current.mangaGridSize, 9);
        throw StateError('abort');
      }),
      throwsStateError,
    );
    expect(settingsRepository.current.mangaGridSize, 1);
  });

  test('a write from another isolate drops the cached row', () async {
    expect(settingsRepository.current.mangaGridSize, 1);
    final path = dir.path;
    await Isolate.run(() async {
      final db = await Isar.open(
        [SettingsSchema, SourceSchema],
        directory: path,
        name: 'a',
        inspector: false,
      );
      db.writeTxnSync(() => db.settings.putSync(Settings()..mangaGridSize = 8));
      await db.close();
    });
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(settingsRepository.current.mangaGridSize, 8);
  });

  test('settings watchers see the written row', () async {
    expect(settingsRepository.current.mangaGridSize, 1);
    final seen = <int?>[];
    final lazy = <int?>[];
    final a = settingsRepository.watch().listen(
      (_) => seen.add(settingsRepository.current.mangaGridSize),
    );
    final b = settingsRepository.watchLazy().listen(
      (_) => lazy.add(settingsRepository.current.mangaGridSize),
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));
    isar.writeTxnSync(
      () => isar.settings.putSync(Settings()..mangaGridSize = 2),
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await a.cancel();
    await b.cancel();
    expect(seen.last, 2);
    expect(lazy, [2]);
  });

  test('another database is not answered from the old one', () async {
    expect(settingsRepository.current.mangaGridSize, 1);
    final old = isar;
    isar = await open('b');
    await settingsRepository.update((s) => s.mangaGridSize = 2);
    await old.close();
    expect(settingsRepository.current.mangaGridSize, 2);
  });

  test('settings rows are written through the repository', () {
    final write = RegExp(
      r'\.settings\s*\.(liveGlitch\s*\.)?(put|delete|clear|importJson)\w*\(',
    );
    final cascade = RegExp(
      r'settingsRepository\s*\.current(OrNull)?\s*(\.\.|\.\w+\s*=[^=])',
    );
    final kept = RegExp(
      r'settingsRepository\s*\.(save|putSync)\(\s*settingsRepository\s*\.current\s*\.\.',
    );
    final found = <String>[];
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File ||
          !file.path.endsWith('.dart') ||
          file.path.endsWith('settings_repository.dart')) {
        continue;
      }
      final text = file.readAsStringSync();
      if (write.hasMatch(text)) found.add('${file.path}: raw write');
      if (cascade.allMatches(text).length != kept.allMatches(text).length) {
        found.add('${file.path}: unsaved change');
      }
    }
    expect(found, isEmpty);
  });
}
