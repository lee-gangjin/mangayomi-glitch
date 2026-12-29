import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:mangayomi/glitch/providers/download_translate_setting_glitch.dart';
import 'package:mangayomi/glitch/providers/neural_engine_glitch.dart';
import 'package:mangayomi/glitch/providers/seek_hide_glitch.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final setting in [
    (
      'glitch_download_translate',
      DownloadTranslateSettingGlitch.save,
      DownloadTranslateSettingGlitch.read,
      () => DownloadTranslateSettingGlitch.current,
    ),
    (
      'glitch_seek_hide',
      SeekHideGlitch.save,
      SeekHideGlitch.read,
      () => SeekHideGlitch.current,
    ),
    (
      'glitch_neural_engine',
      NeuralEngineGlitch.save,
      NeuralEngineGlitch.read,
      () => NeuralEngineGlitch.current,
    ),
  ]) {
    test(
      '${setting.$1} preserves legacy bytes and committed state on failure',
      () async {
        final root = await Directory.systemTemp.createTemp('scalar-settings');
        final previous = PathProviderPlatform.instance;
        PathProviderPlatform.instance = _Paths(root.path);
        addTearDown(() async {
          PathProviderPlatform.instance = previous;
          await root.delete(recursive: true);
        });
        final file = File('${root.path}/${setting.$1}');
        expect(await setting.$3(), false);
        await setting.$2(true);
        expect(await file.readAsString(), 'true');
        expect(await setting.$3(), true);
        expect(setting.$4(), true);
        final blocked = await Directory('${file.path}.tmp').create();
        await expectLater(
          setting.$2(false),
          throwsA(isA<FileSystemException>()),
        );
        expect(await file.readAsString(), 'true');
        expect(setting.$4(), true);
        await blocked.delete();
        await setting.$2(false);
        expect(await file.readAsString(), 'false');
        expect(await setting.$3(), false);
        expect(setting.$4(), false);
      },
    );
  }
}
