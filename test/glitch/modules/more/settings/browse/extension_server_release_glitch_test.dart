import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mangayomi/glitch/modules/more/settings/browse/extension_server_release_glitch.dart';
import 'package:mangayomi/modules/more/settings/browse/extension_server/extension_server_release.dart';
import 'package:mangayomi/modules/more/settings/browse/extension_server/extension_server_release_service.dart';
import 'package:mangayomi/modules/more/settings/browse/extension_server/extension_server_utils.dart';

void main() {
  late Directory temp;

  setUp(() => temp = Directory.systemTemp.createTempSync('ext-server-'));
  tearDown(() => temp.deleteSync(recursive: true));

  test('every desktop bundle has a pinned sha256', () {
    expect(extensionServerBundleSha256Glitch.keys, {
      'linux-x64-bundle.zip',
      'windows-x64-bundle.zip',
      'macOS-arm64-bundle.zip',
      'macOS-x64-bundle.zip',
    });
    for (final hash in extensionServerBundleSha256Glitch.values) {
      expect(hash, matches(RegExp(r'^[0-9a-f]{64}$')));
    }
    expect(
      extensionServerBundleBaseGlitch,
      contains('/$extensionServerVersionGlitch-glitch.'),
    );
  });

  test('the release for this platform is the pinned bundle', () async {
    final release = await ExtensionServerReleaseService.fetchLatestRelease();
    final assetName = extensionServerAssetNameForCurrentPlatform();
    if (assetName == null) {
      expect(release, isNull);
      return;
    }
    expect(release!.version, extensionServerVersionGlitch);
    expect(release.assetName, assetName);
    expect(release.downloadUrl, '$extensionServerBundleBaseGlitch$assetName');
  });

  test('a bundle is accepted only with the expected sha256', () async {
    final file = File('${temp.path}/bundle.zip')..writeAsStringSync('abc');
    const abc =
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad';
    await verifyExtensionServerBundleGlitch(file, abc);
    for (final expected in [abc.replaceFirst('b', 'c'), null]) {
      await expectLater(
        verifyExtensionServerBundleGlitch(file, expected),
        throwsA(isA<ExtensionServerChecksumErrorGlitch>()),
      );
    }
  });

  test('downloadBundle rejects a body that is not the pinned bundle', () async {
    final name = extensionServerBundleSha256Glitch.keys.first;
    await expectLater(
      ExtensionServerReleaseService.downloadBundle(
        release: ExtensionServerRelease(
          version: extensionServerVersionGlitch,
          assetName: name,
          downloadUrl: '$extensionServerBundleBaseGlitch$name',
        ),
        destinationZip: File('${temp.path}/$name'),
        onProgress: (_, _) {},
        client: MockClient((_) async => http.Response('tampered', 200)),
      ),
      throwsA(isA<ExtensionServerChecksumErrorGlitch>()),
    );
  });
}
