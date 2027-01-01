import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/repositories/source_size_glitch.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';

void main() {
  late Directory dir;
  late Isar db;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await Isar.initializeIsarCore(download: true);
  });

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('source_size');
    db = await Isar.open(
      [SourceSchema, SourcePreferenceSchema],
      directory: dir.path,
      name: 'test',
    );
  });

  tearDown(() async {
    await db.close();
    dir.deleteSync(recursive: true);
  });

  Source source(int id, String name, int codeLength) => Source()
    ..id = id
    ..name = name
    ..itemType = ItemType.anime
    ..isActive = true
    ..isAdded = true
    ..sourceCode = 'B' * codeLength
    ..sourceCodeUrl = 'https://example.com/$name.apk'
    ..typeSource = 'mihon'
    ..version = '1.4.2'
    ..versionLast = '1.4.2'
    ..updateRepo = (Repo()
      ..name = 'r'
      ..jsonUrl = 'https://example.com/index.min.json');

  test('code size guard', () {
    expect(sourceCodeFitsGlitch('A' * 1000), isTrue);
    expect(sourceCodeFitsGlitch('A' * sourceCodeLimitGlitch), isTrue);
    expect(sourceCodeFitsGlitch('A' * (sourceCodeLimitGlitch + 1)), isFalse);
    expect(
      sourceCodeFitsGlitch('가' * (sourceCodeLimitGlitch ~/ 3 + 1)),
      isFalse,
    );
  });

  test('an object over 16 MiB is unreadable and gets repaired', () {
    db.writeTxnSync(() {
      db.sources.putAllSync([
        source(1, 'small', 1000),
        source(2, 'big', sourceCodeLimitGlitch + (2 << 20)),
      ]);
      db.sourcePreferences.putAllSync([
        SourcePreference()
          ..sourceId = 1
          ..key = 'a',
        SourcePreference()
          ..sourceId = 2
          ..key = 'b',
      ]);
    });
    expect(() => db.sources.where().findAllSync(), throwsRangeError);
    expect(repairBrokenSourcesGlitch(db), ['big']);
    expect(db.sources.where().findAllSync().map((s) => s.name), ['small']);
    expect(db.sourcePreferences.where().findAllSync().map((p) => p.key), ['a']);
    expect(repairBrokenSourcesGlitch(db), isEmpty);
  });

  test('stream repairs and resubscribes on RangeError', () async {
    db.writeTxnSync(() {
      db.sources.putAllSync([
        source(1, 'small', 1000),
        source(2, 'big', sourceCodeLimitGlitch + (2 << 20)),
      ]);
    });
    final removed = <String>[];
    final first = await repairSourcesGlitch(
      () =>
          db.sources.where().isAddedEqualTo(true).watch(fireImmediately: true),
      isar: db,
      notify: removed.addAll,
    ).first;
    expect(removed, ['big']);
    expect(first.map((s) => s.name), ['small']);
  });

  test('stream without broken rows rethrows other errors', () {
    expect(
      repairSourcesGlitch(
        () => Stream<int>.error(RangeError('x')),
        isar: db,
      ).first,
      throwsRangeError,
    );
  });
}
