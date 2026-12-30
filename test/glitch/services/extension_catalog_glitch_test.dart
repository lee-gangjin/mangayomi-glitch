import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/services/fetch_sources_list.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  final repo = Repo(jsonUrl: 'https://repo.invalid/index.json');

  Source listing(String version, {String? url}) => Source()
    ..id = 123
    ..name = 'Example'
    ..lang = 'ja'
    ..itemType = ItemType.anime
    ..sourceCodeLanguage = SourceCodeLanguage.mihon
    ..version = version
    ..sourceCodeUrl = url ?? 'https://repo.invalid/apk/example-$version.apk'
    ..isAdded = false
    ..isActive = true;

  setUp(() async {
    await Isar.initializeIsarCore(download: false);
    directory = await Directory.systemTemp.createTemp('catalog-glitch');
    isar = await Isar.open([SourceSchema], directory: directory.path);
  });
  tearDown(() async {
    await isar.close(deleteFromDisk: true);
    await directory.delete(recursive: true);
  });

  test(
    'refresh replaces the retired download of an uninstalled listing',
    () async {
      await recordRepoSources([listing('16.34')], repo, ItemType.anime);
      await recordRepoSources([listing('16.36')], repo, ItemType.anime);
      final refreshed = sourceRepository.getById(123)!;
      expect(refreshed.version, '16.36');
      expect(refreshed.sourceCodeUrl, endsWith('example-16.36.apk'));
      expect(refreshed.isAdded, isNot(true));

      await recordRepoSources(
        [listing('16.36', url: 'https://repo.invalid/apk/rebuilt.apk')],
        repo,
        ItemType.anime,
      );
      expect(
        sourceRepository.getById(123)!.sourceCodeUrl,
        endsWith('rebuilt.apk'),
      );
    },
  );

  test(
    'refresh preserves installed code and foreign or local listings',
    () async {
      for (final kind in ['installed', 'foreign', 'local', 'language']) {
        final original = listing('16.34')
          ..repo = kind == 'foreign'
              ? Repo(jsonUrl: 'https://other.invalid/index.json')
              : repo
          ..isAdded = kind == 'installed'
          ..isLocal = kind == 'local'
          ..sourceCode = 'original';
        if (kind == 'language') {
          original.sourceCodeLanguage = SourceCodeLanguage.javascript;
        }
        await sourceRepository.save(original);
        await recordRepoSources([listing('16.36')], repo, ItemType.anime);
        final preserved = sourceRepository.getById(123)!;
        expect(preserved.version, '16.34', reason: kind);
        expect(preserved.sourceCode, 'original', reason: kind);
        expect(preserved.repo?.jsonUrl, original.repo?.jsonUrl, reason: kind);
      }
    },
  );
}
