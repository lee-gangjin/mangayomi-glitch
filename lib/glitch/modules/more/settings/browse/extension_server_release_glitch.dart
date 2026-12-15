import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:mangayomi/modules/more/settings/browse/extension_server/extension_server_release.dart';
import 'package:mangayomi/modules/more/settings/browse/extension_server/extension_server_utils.dart';

const extensionServerReleasesPageGlitch =
    'https://codeflation.com/april/M-Extension-Server/-/releases';
const extensionServerVersionGlitch = '1.1.1';
const extensionServerBundleBaseGlitch =
    'https://codeflation.com/api/v4/projects/358/packages/generic/m-extension-server/1.1.1-glitch.1/';
const extensionServerBundleSha256Glitch = {
  'linux-x64-bundle.zip':
      'c565d8ce6ca0018a6968c1d5eead66212c2ee01eed8a3611298b4753bdf1ad54',
  'windows-x64-bundle.zip':
      '0e77089d375c050df54bb745a94569252923a2c62ea802912cab220af3a98e6c',
  'macOS-arm64-bundle.zip':
      '9d2d4edadf438cfc80c4dc0faa4493d8a49eccf82802c4988334cbb7ace51e19',
  'macOS-x64-bundle.zip':
      '579e940f69808214326bc7800a92f7d1bac2e6ae33086ff8c2c7340de24234e9',
};

ExtensionServerRelease? extensionServerReleaseGlitch() {
  final assetName = extensionServerAssetNameForCurrentPlatform();
  if (!extensionServerBundleSha256Glitch.containsKey(assetName)) return null;
  return ExtensionServerRelease(
    version: extensionServerVersionGlitch,
    assetName: assetName!,
    downloadUrl: '$extensionServerBundleBaseGlitch$assetName',
  );
}

Future<void> verifyExtensionServerBundleGlitch(
  File bundle,
  String? expected,
) async {
  final actual = (await sha256.bind(bundle.openRead()).first).toString();
  if (actual != expected) throw const ExtensionServerChecksumErrorGlitch();
}

class ExtensionServerChecksumErrorGlitch implements Exception {
  const ExtensionServerChecksumErrorGlitch();

  @override
  String toString() => appKoGlitch
      ? '받은 확장 서버 파일의 체크섬이 맞지 않습니다.'
      : 'The downloaded extension server file failed its checksum.';
}
