import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/providers/browse_layout_glitch.dart';
import 'package:mangayomi/services/live_sync/app_settings_glitch.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/glitch_settings_backup_glitch.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';

void main() {
  test('source identities separate repositories and custom order survives missing sources', () {
    final a = Source(
      id: 1,
      name: 'Alpha',
      lang: 'en',
      repo: Repo(jsonUrl: 'https://a'),
    );
    final b = Source(
      id: 2,
      name: 'Beta',
      lang: 'en',
      repo: Repo(jsonUrl: 'https://a'),
    );
    final other = Source(
      id: 1,
      name: 'Alpha',
      lang: 'en',
      repo: Repo(jsonUrl: 'https://b'),
    );
    expect(browseSourceKeyGlitch(a), isNot(browseSourceKeyGlitch(other)));
    final keys = [browseSourceKeyGlitch(b), browseSourceKeyGlitch(a)];
    expect(orderedBrowseSourcesGlitch([a, b], keys), [b, a]);
    expect(orderedBrowseSourcesGlitch([a, other], keys), [a, other]);
    expect(orderedBrowseSourcesGlitch([b, a], []), [a, b]);
  });

  test(
    'browse wire validates bounds and belongs to the browse sharing group',
    () {
      expect(liveSyncSettingGroupGlitch('browse.layout'), 'browse_settings');
      expect(
        validLiveSyncSettingGlitch('browse.layout', defaultBrowseLayoutGlitch),
        true,
      );
      for (final invalid in [
        {...defaultBrowseLayoutGlitch, 'hideRecent': 'true'},
        {
          ...defaultBrowseLayoutGlitch,
          'novel': ['bad'],
        },
        {...defaultBrowseLayoutGlitch, 'extra': true},
        {...defaultBrowseLayoutGlitch, 'swapPopularLatest': 'true'},
        {...defaultBrowseLayoutGlitch, 'swapPopularLatest': null},
        {...defaultBrowseLayoutGlitch, 'manga': List.filled(2, 'a' * 64)},
        {
          ...defaultBrowseLayoutGlitch,
          'manga': List.generate(
            1001,
            (i) => i.toRadixString(16).padLeft(64, '0'),
          ),
        },
      ]) {
        expect(validLiveSyncSettingGlitch('browse.layout', invalid), false);
      }
    },
  );

  test('swap key is optional locally and stripped for live sync', () {
    final legacy = {...defaultBrowseLayoutGlitch}..remove('swapPopularLatest');
    expect(validBrowseLayoutGlitch(legacy), true);
    expect(liveSyncBrowseLayoutGlitch(defaultBrowseLayoutGlitch), legacy);
    expect(liveSyncBrowseLayoutGlitch(null), isNull);
    expect(
      validLiveSyncSettingGlitch('client.browse_swap_popular_latest', true),
      true,
    );
    expect(
      validLiveSyncSettingGlitch('client.browse_swap_popular_latest', 'x'),
      false,
    );
    expect(
      liveSyncSettingGroupGlitch('client.browse_swap_popular_latest'),
      'browse_settings',
    );
  });

  test('swap popular latest persists without resetting other layout', () async {
    final directory = Directory.systemTemp.createTempSync('browse-swap-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final container = ProviderContainer(
      overrides: [
        browseLayoutProviderGlitch.overrideWith(
          () => BrowseLayoutGlitch(directory: () async => directory),
        ),
      ],
    );
    addTearDown(container.dispose);
    final notifier = container.read(browseLayoutProviderGlitch.notifier);
    await notifier.setHidden(true);
    await notifier.setSwapPopularLatest(true);
    final value = await container.read(browseLayoutProviderGlitch.future);
    expect(value['hideRecent'], true);
    expect(value['swapPopularLatest'], true);
  });

  test(
    'queued browse edits retain caller values and reject duplicates',
    () async {
      final directory = Directory.systemTemp.createTempSync('browse-snapshot-');
      addTearDown(() => directory.deleteSync(recursive: true));
      final container = ProviderContainer(
        overrides: [
          browseLayoutProviderGlitch.overrideWith(
            () => BrowseLayoutGlitch(directory: () async => directory),
          ),
        ],
      );
      addTearDown(container.dispose);
      final notifier = container.read(browseLayoutProviderGlitch.notifier);
      final keys = ['a' * 64, 'b' * 64];
      final order = notifier.setOrder(ItemType.manga, keys);
      keys.clear();
      await order;
      expect(
        (await container.read(browseLayoutProviderGlitch.future))['manga'],
        ['a' * 64, 'b' * 64],
      );
      final value = {
        ...defaultBrowseLayoutGlitch,
        'manga': ['c' * 64],
      };
      final apply = notifier.apply(value);
      (value['manga'] as List).clear();
      value['hideRecent'] = true;
      await apply;
      final saved = await container.read(browseLayoutProviderGlitch.future);
      expect(saved['manga'], ['c' * 64]);
      expect(saved['hideRecent'], false);
      await expectLater(
        notifier.setOrder(ItemType.manga, ['a' * 64, 'a' * 64]),
        throwsFormatException,
      );
      expect(await container.read(browseLayoutProviderGlitch.future), saved);
    },
  );

  test(
    'serialized edits, media isolation, restart, reset and backup round trip',
    () async {
      final directory = Directory.systemTemp.createTempSync('browse-layout-');
      addTearDown(() => directory.deleteSync(recursive: true));
      ProviderContainer create() => ProviderContainer(
        overrides: [
          browseLayoutProviderGlitch.overrideWith(
            () => BrowseLayoutGlitch(directory: () async => directory),
          ),
        ],
      );
      final container = create();
      final config = container.read(browseLayoutProviderGlitch.notifier);
      await container.read(browseLayoutProviderGlitch.future);
      await Future.wait([
        config.setHidden(true),
        config.setOrder(ItemType.novel, ['b' * 64, 'a' * 64]),
        config.setOrder(ItemType.manga, ['c' * 64]),
      ]);
      await config.setOrder(ItemType.novel, ['a' * 64]);
      final value = await container.read(browseLayoutProviderGlitch.future);
      expect(value['hideRecent'], true);
      expect(value['novel'], ['a' * 64, 'b' * 64]);
      expect(value['manga'], ['c' * 64]);
      final backup = await backupGlitchSettingsGlitch(() async => directory);
      expect(jsonDecode(backup['glitch_browse_layout.json']!), value);
      container.dispose();
      final reopened = create();
      addTearDown(reopened.dispose);
      expect(await reopened.read(browseLayoutProviderGlitch.future), value);
      await reopened
          .read(browseLayoutProviderGlitch.notifier)
          .setOrder(ItemType.novel, []);
      expect(
        (await reopened.read(browseLayoutProviderGlitch.future))['novel'],
        isEmpty,
      );
      await expectLater(
        reopened.read(browseLayoutProviderGlitch.notifier).apply({}),
        throwsFormatException,
      );
      expect(
        (await reopened.read(browseLayoutProviderGlitch.future))['hideRecent'],
        true,
      );
    },
  );
}
