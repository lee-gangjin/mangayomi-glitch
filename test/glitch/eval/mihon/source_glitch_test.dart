import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:http_interceptor/http_interceptor.dart';
import 'package:mangayomi/glitch/eval/mihon/source_glitch.dart';
import 'package:mangayomi/glitch/eval/mihon/page_glitch.dart';
import 'package:mangayomi/glitch/services/extension_catalog_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/extension_preferences_glitch.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/services/extension_store_service.dart';

void main() {
  test('indirect pages resolve lazily with a source-specific cache key', () {
    final source = Source(id: 1);
    final direct = mihonPageGlitch(source, {
      'imageUrl': 'https://example.org/p',
      'index': 0,
    }, []);
    expect(direct.url, 'https://example.org/p');
    expect(pageResolverGlitch(direct), isNull);
    final page = {'url': '/p?test=private', 'index': 1};
    final a = mihonPageGlitch(source, page, []);
    expect(pageResolverGlitch(a), isNotNull);
    expect(a.url, isNot(contains('private')));
    expect(mihonPageGlitch(Source(id: 2), page, []).url, isNot(a.url));
    expect(mihonPageGlitch(source, page, []).url, a.url);
    expect(
      () => mihonPageGlitch(source, {'url': ''}, []),
      throwsFormatException,
    );
  });
  test('identical manga and anime source IDs coexist in either order', () {
    const id = '8341594492961776810';
    final key = 'mihon-$id'.hashCode;
    final keys = <ItemType, String>{};
    for (final first in [ItemType.manga, ItemType.anime]) {
      final db = <int, Source>{};
      Source resolve(ItemType type) {
        final source = Source(id: key, lang: 'ko', itemType: type)
          ..sourceCodeLanguage = SourceCodeLanguage.mihon;
        preserveMihonIdGlitch(source, id);
        return localMihonListingGlitch(source, (key) => db[key]);
      }

      final a = resolve(first);
      db[a.id!] = a;
      final b = resolve(
        first == ItemType.manga ? ItemType.anime : ItemType.manga,
      );
      expect(a.id, key);
      expect(b.id, isNot(key));
      db[b.id!] = Source.fromJson(b.toJson());
      expect(resolve(first).id, key);
      expect(catalogIdGlitch(b), key);
      for (final entry in [a, b]) {
        final identity = extensionPreferenceSourceGlitch(entry);
        expect(keys.putIfAbsent(entry.itemType, () => identity), identity);
      }
      expect(keys.values.toSet(), hasLength(2));
      db.remove(key);
      expect(resolve(b.itemType).id, b.id);
      expect(mihonIdGlitch(db[b.id!]!), id);
    }
  });

  test(
    'same-key installs serialize media types and coalesce duplicates',
    () async {
      final a = Source(id: 1, itemType: ItemType.manga);
      final b = Source(id: 1, itemType: ItemType.anime);
      final order = <String>[];
      await Future.wait([
        installOnceGlitch(a, () async {
          order.add('start');
          await Future<void>.delayed(Duration.zero);
          order.add('done');
        }),
        installOnceGlitch(a, () async {
          order.add('duplicate');
        }),
        installOnceGlitch(b, () async {
          order.add('second');
        }),
      ]);
      expect(order, ['start', 'done', 'second']);
    },
  );

  test(
    'catalogue IDs retain signed 64-bit precision across source serialization',
    () async {
      final data = [
        {
          'name': 'Test',
          'version': '1',
          'code': 1,
          'lang': 'ko',
          'nsfw': 0,
          'pkg': 'eu.kanade.tachiyomi.extension.ko.test',
          'apk': 'test.apk',
          'sources': [
            for (final id in [-9223372036854775808, '9223372036854775807'])
              {
                'name': 'same',
                'lang': 'ko',
                'baseUrl': 'https://same.test',
                'id': id,
              },
          ],
        },
      ];
      final client = InterceptedClient.build(
        interceptors: [],
        client: MockClient(
          (req) async => http.Response(
            req.url.path.endsWith('repo.json') ? '{}' : jsonEncode(data),
            200,
          ),
        ),
      );
      final result = await ExtensionStoreService.fetchStore(
        'https://test.test/index.min.json',
        client,
      );
      expect(result!.sources, hasLength(2));
      for (final id in ['-9223372036854775808', '9223372036854775807']) {
        final listing = result.sources.singleWhere(
          (s) => s.id == 'mihon-$id'.hashCode,
        );
        final stored = Source.fromJson(listing.toJson());
        expect(mihonIdGlitch(stored), id);
        expect(mihonProtoIdGlitch(id).toString(), id);
        stored.additionalParams = '';
        stored.lang = 'en';
        expect(recoverMihonIdGlitch(stored, listing), isFalse);
        stored.lang = 'ko';
        expect(recoverMihonIdGlitch(stored, listing), isTrue);
        expect(mihonIdGlitch(stored), id);
      }
      expect(mihonProtoIdGlitch('9223372036854775808'), isNull);
      expect(mihonProtoIdGlitch(1.234e18), isNull);
    },
  );
}
