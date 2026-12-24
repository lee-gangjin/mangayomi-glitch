import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/utils/headers.dart';
import 'package:mangayomi/utils/utils.dart';

void main() {
  late Directory dir;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await Isar.initializeIsarCore(download: true);
  });

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('source_lookup');
    isar = await Isar.open(
      [SourceSchema, SourcePreferenceSchema, SourcePreferenceStringValueSchema],
      directory: dir.path,
      name: 'lookup',
      inspector: false,
    );
  });

  tearDown(() async {
    await isar.close();
    dir.deleteSync(recursive: true);
  });

  void put(
    int id,
    String name, {
    String lang = 'en',
    String? code = 'code',
    bool installed = true,
  }) => isar.writeTxnSync(
    () => isar.sources.putSync(
      Source()
        ..id = id
        ..name = name
        ..lang = lang
        ..sourceCode = code
        ..isActive = installed
        ..isAdded = installed,
    ),
  );

  test('an extension is found by its id', () {
    put(1, 'Other');
    put(2, 'Wanted');
    expect(getSource('en', 'Renamed', 2)?.id, 2);
    expect(getSource('en', 'Renamed', 2, installedOnly: true)?.id, 2);
  });

  test('a missing id falls back to the same name and language', () {
    put(1, 'Wanted', lang: 'ko');
    put(2, 'Wanted', code: null);
    put(3, 'wanted', installed: false);
    put(4, 'WANTED');
    expect(getSource('en', 'Wanted', 99)?.id, 3);
    expect(getSource('en', 'Wanted', 99, installedOnly: true)?.id, 4);
    expect(getSource('en', 'Wanted', null)?.id, 3);
    expect(getSource('en', 'Wanted', 2)?.id, 3);
    expect(getSource('en', 'Wanted', 3, installedOnly: true)?.id, 4);
    expect(getSource('ja', 'Wanted', 99), isNull);
    expect(getSource('en', 'Absent', null), isNull);
  });

  test('the header key follows the code without holding it', () {
    put(1, 'Wanted', code: 'A' * 4096);
    final first = headersKeyGlitch(isar.sources.getSync(1)!);
    expect(headersKeyGlitch(isar.sources.getSync(1)!), first);
    expect(first.toString().contains('AAAA'), isFalse);
    put(1, 'Wanted', code: 'B' * 4096);
    expect(headersKeyGlitch(isar.sources.getSync(1)!), isNot(first));
  });
}
