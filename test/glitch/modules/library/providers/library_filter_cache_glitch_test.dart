import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/glitch/modules/library/providers/library_filter_cache_glitch.dart';

void main() {
  Manga manga(String name) => Manga(
    source: 's',
    author: '',
    artist: '',
    genre: const [],
    imageUrl: null,
    lang: 'en',
    link: '/$name',
    name: name,
    status: Status.ongoing,
    description: '',
    sourceId: 1,
    favorite: true,
  );

  late List<Manga> emission;
  late Settings settings;
  late Set<int> downloaded;
  late Set<int> tracked;

  LibraryFilterCacheKey key({
    List<Manga>? data,
    List<Object?>? options,
    List<String>? sourceIds,
    Settings? settingsOverride,
    Set<int>? downloadedOverride,
    Set<int>? trackedOverride,
  }) => LibraryFilterCacheGlitch.key(
    data: data ?? emission,
    options: options ?? const [0, 0, 0, 0, 0, 0, 0, false, '', false],
    sourceIds: sourceIds ?? const [],
    settings: settingsOverride ?? settings,
    downloadedIds: downloadedOverride ?? downloaded,
    trackedIds: trackedOverride ?? tracked,
  );

  setUp(() {
    LibraryFilterCacheGlitch.clear();
    emission = [manga('a'), manga('b'), manga('c')];
    settings = Settings();
    downloaded = <int>{};
    tracked = <int>{};
  });

  test('hits for a freshly built list of the same instances', () {
    final result = <Manga>[];
    LibraryFilterCacheGlitch.store(key(), result);

    final rebuilt = emission.where((m) => true).toList();
    expect(identical(rebuilt, emission), isFalse);
    expect(LibraryFilterCacheGlitch.lookup(key(data: rebuilt)), same(result));
  });

  test('misses for a new stream emission (new instances, same rows)', () {
    LibraryFilterCacheGlitch.store(key(), <Manga>[]);
    final next = [manga('a'), manga('b'), manga('c')];
    expect(LibraryFilterCacheGlitch.lookup(key(data: next)), isNull);
  });

  test('misses when any option, settings or id-set changes', () {
    LibraryFilterCacheGlitch.store(key(), <Manga>[]);
    expect(
      LibraryFilterCacheGlitch.lookup(
        key(options: const [1, 0, 0, 0, 0, 0, 0, false, '', false]),
      ),
      isNull,
      reason: 'filter option',
    );
    expect(
      LibraryFilterCacheGlitch.lookup(
        key(options: const [0, 0, 0, 0, 0, 0, 0, false, 'q', false]),
      ),
      isNull,
      reason: 'search query',
    );
    expect(
      LibraryFilterCacheGlitch.lookup(key(sourceIds: ['x'])),
      isNull,
      reason: 'source ids',
    );
    expect(
      LibraryFilterCacheGlitch.lookup(key(settingsOverride: Settings())),
      isNull,
      reason: 'settings instance',
    );
    expect(
      LibraryFilterCacheGlitch.lookup(key(downloadedOverride: <int>{})),
      isNull,
      reason: 'downloaded ids instance',
    );
    expect(
      LibraryFilterCacheGlitch.lookup(key(trackedOverride: <int>{})),
      isNull,
      reason: 'tracked ids instance',
    );
  });

  test('evicts the least recently used entry beyond maxEntries', () {
    final keys = <LibraryFilterCacheKey>[];
    for (var i = 0; i <= LibraryFilterCacheGlitch.maxEntries; i++) {
      final k = key(data: [manga('m$i')]);
      keys.add(k);
      LibraryFilterCacheGlitch.store(k, <Manga>[]);
    }
    expect(
      LibraryFilterCacheGlitch.length,
      LibraryFilterCacheGlitch.maxEntries,
    );
    expect(LibraryFilterCacheGlitch.lookup(keys.first), isNull);
    expect(LibraryFilterCacheGlitch.lookup(keys.last), isNotNull);
  });
}
