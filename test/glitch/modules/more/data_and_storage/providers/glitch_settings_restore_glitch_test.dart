import 'package:mangayomi/glitch/providers/cast_assistant_glitch.dart';
import 'package:mangayomi/glitch/providers/download_assistant_glitch.dart';
import 'package:mangayomi/glitch/services/cast/assistant_relay_glitch.dart';
import 'package:mangayomi/glitch/services/download_engine/assistant_transport_glitch.dart';
import 'package:mangayomi/glitch/services/translate/ai_api_glitch.dart';

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/main.dart' as app;
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/glitch/modules/more/data_and_storage/providers/glitch_settings_backup_glitch.dart';
import 'package:mangayomi/glitch/modules/more/data_and_storage/providers/glitch_settings_restore_glitch.dart';
import 'package:mangayomi/glitch/providers/always_show_bars_glitch.dart';
import 'package:mangayomi/glitch/providers/download_translate_setting_glitch.dart';
import 'package:mangayomi/glitch/providers/ocr_preload_setting_glitch.dart';
import 'package:mangayomi/glitch/providers/neural_engine_glitch.dart';
import 'package:mangayomi/glitch/providers/player_input_glitch.dart';
import 'package:mangayomi/glitch/providers/seek_hide_glitch.dart';
import 'package:mangayomi/glitch/services/novel_defaults_glitch.dart';
import 'package:mangayomi/glitch/services/page_turn_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/upscale_limit_glitch.dart';
import 'package:mangayomi/glitch/services/wireguard/exit_store_glitch.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import '../../../../services/upscale/fake_assistant_token_glitch.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

final _ref = Provider((ref) => ref);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  fakeAssistantTokenGlitch();

  test('restore reloads the cached value of every restored setting', () async {
    final source = await Directory.systemTemp.createTemp('glitch-restore-src');
    final target = await Directory.systemTemp.createTemp('glitch-restore-dst');
    await Isar.initializeIsarCore(download: true);
    app.isar = await StorageProvider().initDB(target.path);
    await settingsRepository.update(
      (s) => s.novelRemoveExtraParagraphSpacing = true,
    );
    final previous = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Paths(target.path);
    final container = ProviderContainer();
    addTearDown(() async {
      container.dispose();
      await app.isar.close(deleteFromDisk: true);
      PathProviderPlatform.instance = previous;
      await source.delete(recursive: true);
      await target.delete(recursive: true);
      for (final store in [
        aiApiSettingGlitch,
        CastAssistantGlitch.store,
        DownloadAssistantGlitch.store,
        OcrPreloadSettingGlitch.store,
        SeekHideGlitch.store,
        NeuralEngineGlitch.store,
        DownloadTranslateSettingGlitch.store,
        AlwaysShowBarsGlitch.store,
        PlayerInputGlitch.store,
      ]) {
        store.current = store.fallback;
      }
      exitNodesFileGlitch.current = const [];
      sourceExitFileGlitch.current = const {};
      PageTurnGlitch.skipLtr = false;
      UpscaleLimitGlitch.current = upscaleMaxPixelsDefaultGlitch;
      NovelDefaultsGlitch.current = NovelDefaultsConfigGlitch.defaults;
    });

    await Future.wait([
      SeekHideGlitch.load(),
      NeuralEngineGlitch.store.load(),
      DownloadTranslateSettingGlitch.load(),
      OcrPreloadSettingGlitch.load(),
      AlwaysShowBarsGlitch.load(),
      PlayerInputGlitch.load(),
    ]);
    expect(await container.read(seekHideProviderGlitch.future), isFalse);
    expect(container.read(pageTurnGlitchProvider), isFalse);
    expect(await container.read(castAssistantProviderGlitch.future), isFalse);
    expect(
      await container.read(downloadAssistantProviderGlitch.future),
      isFalse,
    );
    expect(
      await container.read(ocrPreloadSettingProviderGlitch.future),
      isFalse,
    );
    expect(
      (await container.read(aiApiProviderGlitch.future)).mangaInstructions,
      aiApiDefaultMangaInstructionsGlitch,
    );
    await aiApiSettingGlitch.load();

    for (final name in [
      'glitch_cast_assistant',
      'glitch_download_assistant',
      'glitch_fit_resize',
      'glitch_seek_hide',
      'glitch_neural_engine',
      'glitch_download_translate',
      'glitch_ocr_preload',
    ]) {
      File('${source.path}/$name').writeAsStringSync('true');
    }
    File('${source.path}/glitch_system_bars.json')
        .writeAsStringSync('{"manga":true,"player":false,"novel":true}');
    File('${source.path}/glitch_player_input.json')
        .writeAsStringSync('{"clickControls":true,"seekSeconds":30}');
    File('${source.path}/glitch_page_turn.json')
        .writeAsStringSync('{"skip_ltr":true}');
    File('${source.path}/glitch_upscale_limit.json')
        .writeAsStringSync('{"max_pixels":4000000}');
    File('${source.path}/glitch_novel_defaults.json')
        .writeAsStringSync('{"ltr_by_default":true}');
    File('${source.path}/glitch_exit_nodes.json')
        .writeAsStringSync('[{"id":"a1","name":"home"}]');
    File('${source.path}/glitch_source_exit.json')
        .writeAsStringSync('{"42":"node:home"}');
    File('${source.path}/glitch_ai_api.json').writeAsStringSync(
      '{"manga_instructions":"restored","anime_instructions":"restored anime"}',
    );
    final section = await backupGlitchSettingsGlitch(() async => source);
    expect(section, hasLength(14));
    expect(section, isNot(contains('glitch_fit_resize')));

    await restoreGlitchSettingsGlitch(container.read(_ref), {
      'glitch': {...section, 'glitch_fit_resize': 'true'},
    });

    expect(File('${target.path}/glitch_fit_resize').existsSync(), isFalse);
    expect(exitNodesFileGlitch.current.single.name, 'home');
    expect(SourceExitGlitch.current, {42: 'node:home'});
    expect(await container.read(sourceExitGlitchProvider.future), {
      42: 'node:home',
    });
    expect(
      (await container.read(exitNodesGlitchProvider.future)).single.id,
      'a1',
    );
    expect(await container.read(castAssistantProviderGlitch.future), isTrue);
    expect(
      await container.read(downloadAssistantProviderGlitch.future),
      isTrue,
    );
    expect(
      await container.read(ocrPreloadSettingProviderGlitch.future),
      isTrue,
    );
    expect(
      (await container.read(aiApiProviderGlitch.future)).mangaInstructions,
      'restored',
    );
    expect(aiApiSettingGlitch.current.mangaInstructions, 'restored');
    expect(aiApiSettingGlitch.current.animeInstructions, 'restored anime');
    expect(CastAssistantGlitch.current, isTrue);
    expect(DownloadAssistantGlitch.current, isTrue);
    expect(SeekHideGlitch.current, isTrue);
    expect(NeuralEngineGlitch.current, isTrue);
    expect(DownloadTranslateSettingGlitch.current, isTrue);
    expect(OcrPreloadSettingGlitch.current, isTrue);
    expect(AlwaysShowBarsGlitch.current, {
      SystemBarsSurfaceGlitch.manga: true,
      SystemBarsSurfaceGlitch.player: false,
      SystemBarsSurfaceGlitch.novel: true,
    });
    expect(PlayerInputGlitch.current.clickControls, isTrue);
    expect(PlayerInputGlitch.current.seekSeconds, 30);
    expect(await container.read(seekHideProviderGlitch.future), isTrue);
    await container.read(pageTurnGlitchProvider.notifier).ready;
    await container.read(upscaleLimitGlitchProvider.notifier).ready;
    await container.read(novelDefaultsGlitchProvider.notifier).ready;
    expect(PageTurnGlitch.skipLtr, isTrue);
    expect(UpscaleLimitGlitch.current, 4000000);
    expect(NovelDefaultsGlitch.current.ltrByDefault, isTrue);
    expect(NovelDefaultsGlitch.current.paragraphSpacing, 4);
    await restoreGlitchSettingsGlitch(container.read(_ref), {
      'glitch': {
        'glitch_ai_api.json': '[]',
        'glitch_cast_assistant': 'false',
        'glitch_novel_defaults.json': '{"paragraph_spacing":20}',
      },
    });
    await container.read(novelDefaultsGlitchProvider.notifier).ready;
    expect(NovelDefaultsGlitch.current.paragraphSpacing, 20);
    expect((await NovelDefaultsStoreGlitch.app().load()).paragraphSpacing, 20);
    expect(settingsRepository.current.novelRemoveExtraParagraphSpacing, isTrue);
    expect(
      aiApiSettingGlitch.current.mangaInstructions,
      aiApiDefaultMangaInstructionsGlitch,
    );
    expect(
      (await container.read(aiApiProviderGlitch.future)).mangaInstructions,
      aiApiDefaultMangaInstructionsGlitch,
    );
    expect(CastAssistantGlitch.current, isFalse);
    expect(aiApiSettingGlitch.current.animeInstructions, isNull);
    expect(await container.read(castAssistantProviderGlitch.future), isFalse);
  });
}
