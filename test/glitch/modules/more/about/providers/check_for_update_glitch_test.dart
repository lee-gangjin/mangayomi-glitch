import 'package:mangayomi/modules/more/about/providers/check_for_update.dart';

import 'dart:convert';
import 'dart:io';

import 'package:mangayomi/glitch/utils/version_glitch.dart';
import 'package:mangayomi/services/fetch_sources_list.dart'
    show compareVersions;

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mangayomi/glitch/modules/more/about/providers/check_for_update_glitch.dart';
import 'package:mangayomi/utils/platform_utils.dart';

void main() {
  test('the shipped Apple build displays the full declared release', () {
    final manifest = File('pubspec.yaml').readAsStringSync();
    final version = RegExp(
      r'^version:\s*([^ #]+)',
      multiLine: true,
    ).firstMatch(manifest)![1]!;
    final parts = version.split('+');
    expect(
      glitchNormalizeVersion(parts.first.split('-').first, parts.last),
      parts.first,
    );
  });

  test(
    'new release scheme upgrades legacy installations and stays numeric',
    () {
      for (final previous in ['0.9.9-glitch.129', '0.9.9.129', '0.9.9']) {
        expect(glitchCompareVersions(previous, '0.9.129'), lessThan(0));
      }
      for (final version in ['0.9.129', '0.9.130', '0.10.9', '0.9.9']) {
        expect(glitchNormalizeVersion(version, '12830'), version);
      }
      expect(glitchCompareVersions('0.9.129', '0.9.130'), lessThan(0));
      expect(glitchCompareVersions('0.9.999', '0.10.130'), lessThan(0));
      expect(glitchCompareVersions('v0.9.129+12830', '0.9.129'), 0);
      expect(compareVersions(glitchUpstreamVersion, '0.9.97'), 0);
      expect(compareVersions(glitchUpstreamVersion, '0.9.98'), lessThan(0));
    },
  );

  group('version comparison', () {
    test('parses upstream part and glitch revision', () {
      final a = glitchParseVersion('0.9.9-glitch.3+12703');
      expect(a.$1, [0, 9, 9]);
      expect(a.$2, 3);
      final b = glitchParseVersion('v0.9.10');
      expect(b.$1, [0, 9, 10]);
      expect(b.$2, 0);
    });

    test('orders by upstream version first, then glitch revision', () {
      expect(
        glitchCompareVersions('0.9.9-glitch.1', '0.9.9-glitch.2'),
        lessThan(0),
      );
      expect(
        glitchCompareVersions('0.9.9-glitch.2', '0.9.9-glitch.1'),
        greaterThan(0),
      );
      expect(
        glitchCompareVersions('0.9.9-glitch.5', '0.9.10-glitch.1'),
        lessThan(0),
      );
      expect(glitchCompareVersions('0.9.9-glitch.1', '0.9.9-glitch.1'), 0);
      expect(glitchCompareVersions('0.9.9', '0.9.9-glitch.1'), lessThan(0));
    });
  });

  group('version normalisation (iOS/macOS strip -glitch.N, #15)', () {
    test('restores the revision from the build number', () {
      expect(glitchNormalizeVersion('0.9.9.2', '12702'), '0.9.9-glitch.2');
      expect(glitchNormalizeVersion('0.9.9', '12702'), '0.9.9-glitch.2');
      expect(glitchNormalizeVersion('0.9.10', '12811'), '0.9.10-glitch.11');
    });
    test('three-digit revisions never wrap at 100', () {
      for (final revision in [99, 100, 101, 102, 128, 129]) {
        expect(
          glitchNormalizeVersion('0.9.9', '${12700 + revision}'),
          '0.9.9-glitch.$revision',
        );
        expect(
          glitchNormalizeVersion('0.9.9.$revision', '${12700 + revision}'),
          '0.9.9-glitch.$revision',
        );
      }
      expect(
        glitchCompareVersions(
          glitchNormalizeVersion('0.9.9', '12801'),
          '0.9.9-glitch.101',
        ),
        0,
      );
      expect(glitchNormalizeVersion('0.9.10', '12801'), '0.9.10-glitch.1');
      expect(glitchNormalizeVersion('0.9.11', '12901'), '0.9.11');
    });
    test('leaves a complete or plain upstream version alone', () {
      expect(
        glitchNormalizeVersion('0.9.9-glitch.2', '12702'),
        '0.9.9-glitch.2',
      );
      expect(glitchNormalizeVersion('0.9.9', '127'), '0.9.9');
      expect(glitchNormalizeVersion('0.9.9', '12700'), '0.9.9');
      expect(glitchNormalizeVersion('0.9.9', ''), '0.9.9');
      expect(glitchNormalizeVersion('0.9.9', 'abc'), '0.9.9');
    });
    test('normalised macOS version compares correctly with the feed', () {
      final current = glitchNormalizeVersion('0.9.9.1', '12701');
      expect(glitchCompareVersions(current, '0.9.9-glitch.2'), lessThan(0));
      expect(glitchCompareVersions(current, '0.9.9-glitch.1'), 0);
    });
  });

  group('asset selection', () {
    test('android wants a non-TV apk for its own ABI', () {
      bool fits(String url, String abi) => glitchAssetFitsPlatform(
        url,
        android: true,
        ios: false,
        macos: false,
        windows: false,
        linux: false,
        abi: abi,
      );
      expect(fits('https://x/a-android-arm64-v8a.apk', 'arm64-v8a'), isTrue);
      expect(fits('https://x/a-android-arm64-v8a.apk', 'armeabi-v7a'), isFalse);
      expect(
        fits('https://x/a-android-armeabi-v7a.apk', 'armeabi-v7a'),
        isTrue,
      );
      expect(fits('https://x/a-android-armeabi-v7a.apk', 'arm64-v8a'), isFalse);
      expect(fits('https://x/a-android.apk', 'arm64-v8a'), isTrue);
      expect(fits('https://x/a-android-universal.apk', 'arm64-v8a'), isTrue);
      expect(fits('https://x/a-android-universal.apk', 'armeabi-v7a'), isTrue);
      expect(fits('https://x/a-android-arm64-v8a.apk', ''), isFalse);
      expect(
        fits('https://x/a-android-tv-arm64-v8a.apk', 'arm64-v8a'),
        isFalse,
      );
      debugIsTvOverride = true;
      addTearDown(() => debugIsTvOverride = null);
      expect(fits('https://x/a-android-universal.apk', 'arm64-v8a'), isTrue);
      expect(fits('https://x/a-android-tv-arm64-v8a.apk', 'arm64-v8a'), isTrue);
      debugIsTvOverride = null;
      expect(
        glitchAssetFitsPlatform(
          'https://x/a-android-arm64-v8a.apk',
          android: true,
          ios: false,
          macos: false,
          windows: false,
          linux: false,
          abi: 'arm64-v8a',
        ),
        isTrue,
      );
      expect(
        glitchAssetFitsPlatform(
          'https://x/a-macos.zip',
          android: true,
          ios: false,
          macos: false,
          windows: false,
          linux: false,
        ),
        isFalse,
      );
    });
    test('macOS and Windows accept the zipped bundles', () {
      expect(
        glitchAssetFitsPlatform(
          'https://x/a-macos.zip',
          android: false,
          ios: false,
          macos: true,
          windows: false,
          linux: false,
        ),
        isTrue,
      );
      expect(
        glitchAssetFitsPlatform(
          'https://x/a-windows-x64.zip',
          android: false,
          ios: false,
          macos: false,
          windows: true,
          linux: false,
        ),
        isTrue,
      );
    });
  });

  group('feed', () {
    http.Client feed(Map<String, dynamic> json, {int status = 200}) =>
        MockClient((_) async => http.Response(jsonEncode(json), status));

    test('Linux selects the AppImage and its size from a newer release', () async {
      const url =
          'https://mangayomi-99c143.espr.page/mangayomi-glitch-v0.9.674-linux-x86_64.AppImage';
      final info = await glitchUpdateFromFeed(
        feed({
          'version': '0.9.674',
          'assets': [url, 'https://example.com/app-macos.zip'],
          'packages': {
            'linux': {'url': url, 'size': 200000000},
          },
        }),
        '0.9.673',
        assetFits: (url) => glitchAssetFitsPlatform(
          url,
          linux: true,
          android: false,
          ios: false,
          macos: false,
          windows: false,
        ),
      );
      expect(info!.assets.single.url, url);
      expect(info.assets.single.size, 200000000);
    });

    final latest = {
      'version': '0.9.9-glitch.2',
      'buildNumber': 12702,
      'tag': 'v0.9.9-glitch.2',
      'htmlUrl': 'https://mangayomi-99c143.espr.page/',
      'notes': 'smooth page turns',
      'assets': [
        'https://mangayomi-99c143.espr.page/mangayomi-glitch-v0.9.9-glitch.2-android-arm64-v8a.apk',
        'https://mangayomi-99c143.espr.page/mangayomi-glitch-v0.9.9-glitch.2-macos.zip',
      ],
      'packages': {
        'android': {
          'url': 'https://mangayomi-99c143.espr.page/mangayomi-glitch-v0.9.9-glitch.2-android-arm64-v8a.apk',
          'size': 1234,
        },
      },
      'publishedAt': '2026-11-24T01:02:03Z',
    };

    test('newer version with a platform asset -> UpdateInfo', () async {
      final info = await glitchUpdateFromFeed(
        feed(latest),
        '0.9.9-glitch.1',
        assetFits: (u) => u.endsWith('.apk'),
      );
      expect(info, isNotNull);
      final UpdateInfo(:version, :notes, pageUrl: html, :assets) = info!;
      expect(version, '0.9.9-glitch.2');
      expect(notes, 'smooth page turns');
      expect(html, 'https://mangayomi-99c143.espr.page/');
      expect(assets.single.url, endsWith('.apk'));
      expect(assets.single.size, 1234);
      expect(info.publishedAt, DateTime.utc(2026, 11, 24, 1, 2, 3).toLocal());
    });

    test('same or older version -> null', () async {
      expect(
        await glitchUpdateFromFeed(
          feed(latest),
          '0.9.9-glitch.2',
          assetFits: (_) => true,
        ),
        isNull,
      );
      expect(
        await glitchUpdateFromFeed(
          feed(latest),
          '0.9.9-glitch.3',
          assetFits: (_) => true,
        ),
        isNull,
      );
    });

    test('no asset for this platform -> null', () async {
      expect(
        await glitchUpdateFromFeed(
          feed(latest),
          '0.9.9-glitch.1',
          assetFits: (u) => u.endsWith('.ipa'),
        ),
        isNull,
      );
    });

    test('feed errors -> null, never throws', () async {
      expect(
        await glitchUpdateFromFeed(feed({}, status: 404), '0.9.9-glitch.1'),
        isNull,
      );
      final broken = MockClient((_) async => http.Response('not json', 200));
      expect(await glitchUpdateFromFeed(broken, '0.9.9-glitch.1'), isNull);
    });
  });
}
