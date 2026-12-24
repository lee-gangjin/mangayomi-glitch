import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fixnum/fixnum.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:http_interceptor/http_interceptor.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/glitch/services/extension_catalog_glitch.dart';
import 'package:mangayomi/glitch/services/extension_repositories_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/app_settings_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/repositories_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/local_settings_glitch.dart';
import 'package:mangayomi/glitch/utils/repository_labels_glitch.dart';
import 'package:mangayomi/l10n/generated/app_localizations_ko.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/proto/mihon_extension_store.pb.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/browse/extension/providers/extensions_provider.dart';
import 'package:mangayomi/modules/more/settings/settings_index.dart';
import 'package:mangayomi/providers/browse_state_provider.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/services/extension_store_service.dart';
import 'package:mangayomi/services/fetch_item_sources.dart';
import 'package:mangayomi/services/fetch_sources_list.dart';
import 'package:mangayomi/services/http/m_client.dart';

Repo repo(String path, {bool hidden = false}) =>
    Repo(jsonUrl: 'https://repo.invalid/$path', hidden: hidden);
List<String> urls(Settings settings) =>
    repositoriesGlitch(settings).map((r) => r.jsonUrl!).toList();

Future<List<Source>> parse(Object body) async {
  final client = InterceptedClient.build(
    client: MockClient((request) async {
      if (request.url.path.endsWith('repo.json')) {
        return http.Response('{}', 200);
      }
      return http.Response.bytes(
        body is List<int> ? body : utf8.encode(jsonEncode(body)),
        200,
      );
    }),
    interceptors: [],
  );
  final result = await ExtensionStoreService.fetchStore(
    'https://repo.invalid/Case/index.min.json?token=Secret',
    client,
  );
  client.close();
  return result!.sources;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('repository request and response logs omit credentials', () async {
    final messages = <String>[];
    final logger = LoggerInterceptor(true, quietGlitch: true);
    final request = http.Request(
      'GET',
      Uri.parse('https://user:Secret@repo.invalid/Case?token=Secret'),
    );
    await runZoned(
      () async {
        await logger.interceptRequest(request: request);
        await logger.interceptResponse(
          response: http.Response('[]', 200, request: request),
        );
      },
      zoneSpecification: ZoneSpecification(
        print: (_, _, _, message) => messages.add(message),
      ),
    );
    expect(messages.join(), isNot(contains('Secret')));
  });
  test('concurrent installs share a job and failure permits a retry', () async {
    final source = Source()..id = 321;
    var attempts = 0;
    Future<void> install() async {
      if (++attempts == 1) throw StateError('test');
    }

    final job = installOnceGlitch(source, install);
    expect(installOnceGlitch(source, install), same(job));
    await expectLater(job, throwsStateError);
    await installOnceGlitch(source, install);
    expect(attempts, 2);
  });
  test('Korean search has a single direct destination without subtitle', () {
    final l = AppLocalizationsKo();
    final entry = settingsIndex.singleWhere(
      (e) => e.route == '/SourceRepositories',
    );
    expect(entry.title(l), '확장 프로그램 저장소');
    expect(entry.subtitle, isNull);
    expect(l.repositoryIntroGlitch, contains('한 번만'));
    expect(l.repositoryIntroGlitch, contains('설치'));
  });

  test('legacy lists keep priority, visibility, URL spelling and deletion on restart', () {
    const private = 'https://user:Secret@repo.invalid/A?key=Value&key=Other';
    final a = repo('A', hidden: true);
    final b = repo('a');
    final s = Settings(
      mangaExtensionsRepo: [a, a, b],
      animeExtensionsRepo: [b, repo('A')],
      novelExtensionsRepo: [
        Repo(jsonUrl: private),
        repo('A?key=X'),
        repo('A?key=x'),
      ],
    );
    final before = repositoriesGlitch(s);
    expect(before.length, 5);
    expect(before.first.hidden, isTrue);
    expect(repositoriesGlitch(s, ItemType.anime)[1].hidden, isFalse);
    expect(
      repoKeyGlitch('https://REPO.invalid/A%2Fb'),
      isNot(repoKeyGlitch('https://repo.invalid/A/b')),
    );
    expect(
      repoKeyGlitch('https://repo.invalid/A?q=X/'),
      isNot(repoKeyGlitch('https://repo.invalid/A?q=X')),
    );
    expect(repoDisplayGlitch(private), isNot(contains('Secret')));
    expect(jsonEncode(sharedReposGlitch(s)), isNot(contains('Secret')));
    editRepositoriesGlitch(s, before, before.skip(1).toList());
    final restored = Settings.fromJson(s.toJson());
    expect(urls(restored), [
      b.jsonUrl,
      private,
      'https://repo.invalid/A?key=X',
      'https://repo.invalid/A?key=x',
    ]);
    expect(urls(Settings.fromJson(restored.toJson())), urls(restored));
    applySharedReposGlitch(restored, sharedReposGlitch(Settings()));
    expect(urls(restored), [
      private,
      'https://repo.invalid/A?key=X',
      'https://repo.invalid/A?key=x',
    ]);
  });

  test(
    'mixed legacy store, missing and nonstandard package, native and LNReader',
    () async {
      Map<String, dynamic> apk(String name, String? pkg) => {
        'name': name,
        'pkg': ?pkg,
        'version': '1.0',
        'code': 1,
        'lang': 'all',
        'nsfw': 0,
        'apk': '$name.apk',
        'sources': [],
      };
      final rows = await parse([
        apk('M', 'eu.kanade.tachiyomi.extension.en.m'),
        apk('A', 'eu.kanade.tachiyomi.animeextension.en.a'),
        apk('Other', 'custom.anime'),
        apk('None', null),
        {'name': 'Native', 'id': 7, 'itemType': 2},
        {'name': 'Unknown', 'id': 8},
        {'name': 'Invalid', 'id': 9, 'itemType': 99},
        {
          'name': 'LN',
          'id': 'ln',
          'site': 'https://site.invalid',
          'version': '1',
          'lang': 'en',
          'url': 'ln.js',
          'iconUrl': 'icon',
        },
      ]);
      expect(rows.length, 8);
      expect(rows[1].sourceCodeUrl, 'https://repo.invalid/Case/apk/A.apk');
      expect(rows.where((s) => s.unclassifiedGlitch).map((s) => s.name), [
        'Other',
        'None',
        'Unknown',
        'Invalid',
      ]);
      expect(rows[7].itemType, ItemType.novel);
      expect(runnableGlitch(rows[2], ItemType.novel), isFalse);
      final dir = await Directory.systemTemp.createTemp('repo-types');
      await Isar.initializeIsarCore(download: false);
      isar = await Isar.open(
        [SourceSchema],
        directory: dir.path,
        name: 'repo_types',
      );
      addTearDown(() async {
        await isar.close(deleteFromDisk: true);
        await dir.delete(recursive: true);
      });
      final origin = repo('mixed');
      for (final type in ItemType.values) {
        final list = rows.where((s) => offeredForGlitch(s, type)).toList();
        await recordRepoSources(list, origin, type);
        await recordRepoSources(list, origin, type);
        final visible = await sourceRepository
            .watchActiveVisibleByItemType(type)
            .first;
        expect(
          visible.map((s) => s.id),
          unorderedEquals(list.map((s) => s.id)),
        );
      }
      expect(isar.sources.countSync(), 8);
      final existing = rows[2]
        ..itemType = ItemType.anime
        ..isAdded = true;
      await sourceRepository.save(existing);
      await recordRepoSources(rows, origin, ItemType.manga);
      expect(sourceRepository.getById(existing.id!)!.itemType, ItemType.anime);
    },
  );

  test(
    'anime protobuf keeps field 9 source ids and ignores the field 8 flag',
    () async {
      final item = ExtensionStoreItem(
        name: 'Test',
        packageName: 'eu.kanade.tachiyomi.animeextension.all.demo',
      );
      item.unknownFields.mergeVarintField(8, Int64.ONE);
      for (final id in ['8925551562887732093', '7946973714091475038']) {
        item.unknownFields.mergeLengthDelimitedField(
          9,
          ExtensionStoreSource(
            id: Int64.parseInt(id),
            name: 'Test $id',
            language: 'all',
          ).writeToBuffer(),
        );
      }
      final proto = NetworkExtensionStore(
        name: 'Repo',
        extensionList: ExtensionStoreExtensionList(extensions: [item]),
      );
      final rows = await parse(gzip.encode(proto.writeToBuffer()));
      expect(rows.map((row) => row.additionalParams), [
        'mihon-id:8925551562887732093',
        'mihon-id:7946973714091475038',
      ]);
      expect(rows.map((row) => row.itemType), everyElement(ItemType.anime));
    },
  );

  test(
    'V2 JSON, protobuf and Aidoku classify without an APK request',
    () async {
      const pkg = 'eu.kanade.tachiyomi.animeextension.all.demo';
      final json = await parse({
        'extensionList': {
          'extensions': [
            {'name': 'A', 'packageName': pkg, 'apk': 'a.apk'},
            {'name': 'B', 'apk': 'b.apk'},
          ],
        },
      });
      expect(json.first.itemType, ItemType.anime);
      expect(json.last.unclassifiedGlitch, isTrue);
      final proto = NetworkExtensionStore(
        name: 'Repo',
        extensionList: ExtensionStoreExtensionList(
          extensions: [
            ExtensionStoreItem(name: 'A', packageName: pkg),
            ExtensionStoreItem(name: 'B', packageName: 'unknown'),
          ],
        ),
      );
      final binary = await parse(gzip.encode(proto.writeToBuffer()));
      expect(binary.first.itemType, ItemType.anime);
      expect(binary.last.unclassifiedGlitch, isTrue);
      final aidoku = await parse({
        'sources': [
          {'id': 'aid', 'name': 'Aid', 'file': 'a.aix'},
        ],
      });
      expect(aidoku.single.itemType, ItemType.manga);
      expect(aidoku.single.unclassifiedGlitch, isFalse);
    },
  );

  test(
    'concurrent unclassified additions and the next edit reach all open lists',
    () async {
      final previous = HttpOverrides.current;
      HttpOverrides.global = null;
      addTearDown(() => HttpOverrides.global = previous);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        final path = request.uri.path;
        if (path == '/repo.json') {
          request.response.write('{}');
        } else {
          final name = path.substring(1, path.length - 5);
          final type = name == 'next'
              ? ItemType.manga
              : ItemType.values.byName(name);
          request.response.write(
            jsonEncode([
              {
                'id': name == 'next' ? 400 : 100 + type.index,
                'name': name,
                'itemType': type.index,
              },
            ]),
          );
        }
        await request.response.close();
      });
      final dir = await Directory.systemTemp.createTemp('repo-unclassified');
      await Isar.initializeIsarCore(download: false);
      isar = await Isar.open(
        [SettingsSchema, SourceSchema],
        directory: dir.path,
        name: 'repo_unclassified',
      );
      addTearDown(() async {
        await isar.close(deleteFromDisk: true);
        await dir.delete(recursive: true);
      });
      isar.writeTxnSync(() {
        isar.settings.putSync(Settings()..checkForExtensionUpdates = false);
      });
      final container = ProviderContainer();
      addTearDown(container.dispose);
      Repo local(String name) =>
          Repo(jsonUrl: 'http://127.0.0.1:${server.port}/$name.json');
      final rows = [for (final type in ItemType.values) local(type.name)];
      final visible = <ItemType, List<String?>>{};
      final listings = <ItemType, List<String?>>{};
      var ready = Completer<void>();
      for (final type in ItemType.values) {
        container.listen(extensionsRepoStateProvider(type), (_, value) {
          visible[type] = value.map((r) => r.jsonUrl).toList();
        }, fireImmediately: true);
        container.listen(getExtensionsStreamProvider(type), (_, value) {
          if (!value.hasValue) return;
          listings[type] = value.requireValue.map((s) => s.name).toList();
          if (!ready.isCompleted &&
              listings.values.expand((names) => names).length == rows.length) {
            ready.complete();
          }
        }, fireImmediately: true);
      }
      Future<void> verify() async {
        await ready.future.timeout(const Duration(seconds: 10));
        final settings = isar.settings.getSync(227)!;
        final expected = rows.map((r) => r.jsonUrl);
        expect(urls(settings), unorderedEquals(expected));
        for (final type in ItemType.values) {
          final stored = repoListGlitch(settings, type);
          expect(stored.map((r) => r.jsonUrl), unorderedEquals(expected));
          expect(visible[type], unorderedEquals(expected));
          expect(
            listings[type],
            unorderedEquals([
              type.name,
              if (type == ItemType.manga && rows.length == 4) 'next',
            ]),
          );
          final refresh = fetchItemSourcesListProvider(
            itemType: type,
            reFresh: true,
          );
          expect(container.exists(refresh), isTrue);
          await container.read(refresh.future);
        }
      }

      await Future.wait([
        for (final type in ItemType.values)
          container.read(extensionsRepoStateProvider(type).notifier).set([
            rows[type.index],
          ]),
      ]);
      await verify();
      rows.add(local('next'));
      ready = Completer<void>();
      await container
          .read(extensionsRepoStateProvider(ItemType.manga).notifier)
          .set(rows);
      await verify();
    },
  );

  for (final count in [100, 101, 300]) {
    test(
      'two-device legacy migration, overflow, old echo, delete and repeat at $count',
      () {
        final rows = List.generate(count, (i) => repo('entry-$i'));
        final a = Settings(
          mangaExtensionsRepo: [...rows, rows.last],
          animeExtensionsRepo: [rows.first],
        );
        final b = Settings(
          mangaExtensionsRepo: [repo('local')],
          novelExtensionsRepo: [repo('other')],
        );
        var wire = sharedReposGlitch(a);
        expect(
          wire.values.whereType<List>().every((list) => list.length <= 100),
          isTrue,
        );
        expect(
          wire.entries.every((e) => validLiveSyncSettingGlitch(e.key, e.value)),
          isTrue,
        );
        expect(
          wire.entries.every(
            (e) => liveSyncSettingGroupGlitch(e.key) == 'browse_settings',
          ),
          isTrue,
        );
        applyLiveSyncAppSettingsGlitch(b, wire, migrateRepositories: true);
        expect(urls(b).length, count + 2);
        wire = sharedReposGlitch(b, before: wire);
        applyLiveSyncAppSettingsGlitch(a, wire);
        expect(urls(a), urls(b));
        final legacy = wire['browse.mangaExtensionsRepo'];
        editRepositoriesGlitch(
          a,
          repositoriesGlitch(a),
          repositoriesGlitch(a).skip(1).toList(),
        );
        wire = sharedReposGlitch(a, before: wire);
        applyLiveSyncAppSettingsGlitch(b, wire);
        expect(urls(b).length, count + 1);
        expect(urls(b), urls(a));
        final stale = {...wire, 'browse.mangaExtensionsRepo': legacy};
        final c = Settings(mangaExtensionsRepo: [rows.first]);
        applyLiveSyncAppSettingsGlitch(c, stale, migrateRepositories: true);
        expect(urls(c), isNot(contains(rows.first.jsonUrl)));
        expect(sharedReposGlitch(b, before: wire), wire);
        expect(applyLiveSyncAppSettingsGlitch(b, wire), isEmpty);
        editRepositoriesGlitch(b, repositoriesGlitch(b), []);
        final cleared = sharedReposGlitch(b, before: wire);
        applyLiveSyncAppSettingsGlitch(a, cleared);
        expect(urls(a), isEmpty);
        expect(sharedReposGlitch(a, before: cleared), cleared);
      },
    );
  }

  test('100 per original field never spills or reassigns and server precedence replaces', () {
    final s = Settings();
    for (final type in ItemType.values) {
      setRepoListGlitch(
        s,
        type,
        List.generate(100, (i) => repo('${type.name}-$i')),
      );
    }
    final wire = sharedReposGlitch(s);
    expect(wire.length, 3);
    final target = Settings(novelExtensionsRepo: [repo('local')]);
    applyLiveSyncAppSettingsGlitch(target, wire);
    expect(urls(target), urls(s));
    expect(urls(target).length, 300);
    expect(sharedReposGlitch(target), wire);
  });

  test('legacy link aliases keep path, user info and query distinctions', () {
    const a = 'https://user:Pass@repo.invalid/Case?key=a&x=2';
    const b = 'https://user:Pass@repo.invalid/case?key=A&x=2';
    final uri = Uri(
      scheme: 'mangayomi',
      host: 'add-repo',
      queryParameters: {
        'manga_url': [a, b],
        'anime_url': a,
        'novel_url': a,
        'url': b,
      },
    );
    expect(repoLinksGlitch(uri), [a, b]);
    expect(
      repoChildGlitch(a, 'index.json'),
      'https://user:Pass@repo.invalid/Case/index.json?key=a&x=2',
    );
    final s = Settings(
      mangaExtensionsRepo: [
        Repo(jsonUrl: a),
        repo('public'),
      ],
    );
    final json = s.toJson();
    publicRepositoriesGlitch(s, json);
    expect(jsonEncode(json), isNot(contains('Pass')));
    final wire = sharedReposGlitch(s);
    applySharedReposGlitch(s, wire);
    expect(urls(s), [a, repo('public').jsonUrl]);
    bool local(List<dynamic> value) => liveSyncLocalMutationGlitch(
      {
        'operation': 'set',
        'field': 'preference.browse.mangaExtensionsRepo',
        'value': {'value': value},
      },
      {'kind': 'settings', 'url': 'glitch'},
    );
    final public = wire['browse.mangaExtensionsRepo'] as List;
    expect(local(public), isFalse);
    expect(
      local([
        {...public.single as Map, 'jsonUrl': a},
      ]),
      isTrue,
    );
    final incoming = Settings.fromJson(json);
    keepPrivateRepositoriesGlitch(incoming, s);
    expect(urls(incoming), urls(s));
  });

  test('old first-page edit keeps tail, 101 to 100 sends empty page, repeated sync stays empty', () {
    const main = 'browse.animeExtensionsRepo';
    const tail = 'client.repositories.anime.1';
    final a = Settings(
      animeExtensionsRepo: List.generate(101, (i) => repo('a$i')),
    );
    final b = Settings();
    var wire = sharedReposGlitch(a);
    final old = (wire[main] as List).toList()..removeAt(1);
    wire = {...wire, main: old};
    applyLiveSyncAppSettingsGlitch(b, wire);
    expect(urls(b).length, 100);
    expect(urls(b).last, repo('a100').jsonUrl);
    expect(urls(b), isNot(contains(repo('a1').jsonUrl)));
    wire = sharedReposGlitch(b, before: wire);
    expect(wire[tail], isEmpty);
    applyLiveSyncAppSettingsGlitch(a, wire);
    expect(urls(a), urls(b));
    expect(sharedReposGlitch(a, before: wire), wire);
    final previous = wire;
    editRepositoriesGlitch(a, repositoriesGlitch(a), [
      ...repositoriesGlitch(a),
      classifyRepoGlitch(repo('new'), [Source(itemType: ItemType.anime)]),
    ]);
    wire = sharedReposGlitch(a, before: previous);
    expect((wire[tail] as List).single['jsonUrl'], repo('new').jsonUrl);
    applyLiveSyncAppSettingsGlitch(b, wire);
    expect(urls(a), urls(b));
  });

  test(
    'unsupported overflow blocks only repositories on capture and apply',
    () {
      final s = Settings(
        novelExtensionsRepo: List.generate(101, (i) => repo('n$i')),
      );
      final values = liveSyncAppSettingsGlitch(s)..['browse.showNSFW'] = true;
      expect(
        filterRepositorySettingsGlitch(values, supportsPages: false),
        isFalse,
      );
      expect(values.keys.any(repoSettingGlitch), isFalse);
      expect(values['browse.showNSFW'], isTrue);
      applyLiveSyncAppSettingsGlitch(s, values);
      expect(s.showNSFW, isTrue);
      expect(urls(s).length, 101);
      expect(
        filterRepositorySettingsGlitch(
          sharedReposGlitch(s),
          supportsPages: true,
        ),
        isTrue,
      );
    },
  );
}
