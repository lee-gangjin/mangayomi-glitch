import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/main.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/source_repository.dart';

void main() {
  late Directory directory;

  setUp(() async {
    await Isar.initializeIsarCore(download: false);
    directory = Directory.systemTemp.createTempSync('source_last_used');
    isar = await Isar.open(
      [SourceSchema],
      directory: directory.path,
      name: 'source_last_used_${directory.path.hashCode}',
    );
  });

  tearDown(() async {
    await isar.close(deleteFromDisk: true);
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  });

  test('opening a source rewrites only the rows whose mark changes', () async {
    isar.writeTxnSync(
      () => isar.sources.putAllSync([
        for (var id = 1; id <= 300; id++)
          Source(id: id, name: 's$id', lastUsed: id == 1),
        Source(id: 900, itemType: ItemType.anime, lastUsed: true),
      ]),
    );
    var writes = 0;
    final watch = isar.sources.watchLazy().listen((_) => writes++);

    await sourceRepository.markLastUsed(ItemType.manga, 2);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    final rows = isar.sources.where().findAllSync();
    expect(rows.where((s) => s.lastUsed!).map((s) => s.id), [2, 900]);
    expect(rows.where((s) => s.updatedAt != 0).map((s) => s.id), [1, 2]);
    expect(writes, 1);

    await sourceRepository.markLastUsed(ItemType.manga, 2);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(writes, 1);
    await watch.cancel();
  });
}
