import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/glitch/services/live_sync/app_settings_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/glitch_options_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/installed_extensions_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/more_app_settings_glitch.dart';

void main() {
  test('every new Mangayomi key captures a value its own rule accepts', () {
    final captured = liveSyncAppSettingsGlitch(Settings());
    for (final key in liveSyncMoreSettingKeysGlitch) {
      expect(captured.containsKey(key), true, reason: key);
      expect(validLiveSyncSettingGlitch(key, captured[key]), true, reason: key);
      expect(liveSyncSettings2KeyGlitch(key), true, reason: key);
      expect(
        liveSyncSettingGroupsGlitch.contains(liveSyncSettingGroupGlitch(key)),
        true,
        reason: key,
      );
    }
    expect(
      liveSyncSettingGroupGlitch('library.displayType'),
      'library_settings',
    );
    expect(
      liveSyncSettingGroupGlitch('download.concurrentDownloads'),
      'download_settings',
    );
    expect(liveSyncSettingGroupGlitch('download_upscale'), 'upscale_options');
    expect(liveSyncSettings2KeyGlitch('reader.cropBorders'), false);
    expect(liveSyncSettings2KeyGlitch('reader.skipReadChapters'), true);
    for (final key in [
      'library.mangaGridSize',
      'library.animeGridSize',
      'library.novelGridSize',
    ]) {
      expect(liveSyncSettings2KeyGlitch(key), false, reason: key);
    }
  });

  test('new Mangayomi keys apply, reject bad values and round-trip', () {
    final s = Settings();
    final changed = applyLiveSyncAppSettingsGlitch(s, {
      'library.displayType': 3,
      'library.mangaGridSize': -1,
      'library.sortLibraryManga': {'index': 2, 'reverse': true},
      'library.libraryFilterNovelTrackingType': 2,
      'download.concurrentDownloads': 4,
      'reader.customColorFilter': {'a': 128, 'r': 1, 'g': 2, 'b': 3},
      'reader.colorFilterBlendMode': 12,
      'player.audioDelayMs': -250,
      'library.animeDisplayType': 4,
      'library.sortLibraryAnime': {'index': 7, 'reverse': false},
      'player.playerVideoFit': 'zoom',
      'player.playerVideoFilters': [0, 10],
      'player.useMpvConfig': true,
    });
    expect(changed, {
      'library.displayType',
      'library.sortLibraryManga',
      'library.libraryFilterNovelTrackingType',
      'download.concurrentDownloads',
      'reader.customColorFilter',
      'reader.colorFilterBlendMode',
      'player.audioDelayMs',
    });
    expect(s.displayType, DisplayType.list);
    expect(s.mangaGridSize, isNull);
    expect(s.sortLibraryManga!.index, 2);
    expect(s.sortLibraryManga!.reverse, true);
    expect(s.concurrentDownloads, 4);
    expect(s.customColorFilter!.a, 128);
    expect(s.colorFilterBlendMode, ColorFilterBlendMode.values.last);
    expect(s.audioDelayMs, -250);
    expect(s.playerVideoFit, isNot('zoom'));
    expect(
      applyLiveSyncAppSettingsGlitch(s, {
        'player.playerVideoFit': 'cover',
        'player.playerVideoFilters': [0, 10, -10, 0, 0],
      }),
      {'player.playerVideoFit', 'player.playerVideoFilters'},
    );
    expect(s.playerVideoFit, 'cover');
    expect(s.playerVideoFilters, [0, 10, -10, 0, 0]);
    expect(
      applyLiveSyncAppSettingsGlitch(s, liveSyncAppSettingsGlitch(s)),
      isEmpty,
    );
  });

  test('glitch option bundles validate their wire shape', () {
    const upscale = {
      'prefetch': 3,
      'max_pixels': 2000000,
      'label': true,
      'downloadLabel': false,
      'queue': false,
    };
    expect(validLiveSyncSettingGlitch('upscale_options', upscale), true);
    expect(
      validLiveSyncSettingGlitch('upscale_options', {
        ...upscale,
        'fit_resize': true,
      }),
      true,
    );
    expect(
      validLiveSyncSettingGlitch('upscale_options', {
        ...upscale,
        'prefetch': 11,
      }),
      false,
    );
    expect(
      validLiveSyncSettingGlitch(
        'upscale_options',
        {...upscale}..remove('queue'),
      ),
      false,
    );
    expect(validLiveSyncSettingGlitch('download_upscale', 'remote'), true);
    expect(validLiveSyncSettingGlitch('download_upscale', 'janai'), false);
    expect(
      validLiveSyncSettingGlitch('video_enhance', {
        'interpolation': 'framerate',
        'upscale': 'artcnn',
        'overlay': true,
      }),
      true,
    );
    expect(
      validLiveSyncSettingGlitch('video_enhance', {
        'interpolation': 'dlss',
        'upscale': 'artcnn',
        'overlay': true,
      }),
      false,
    );
    expect(
      validLiveSyncSettingGlitch('novel_defaults', {'ltr_by_default': true}),
      true,
    );
    expect(validLiveSyncSettingGlitch('background_download', 'true'), false);
    for (final key in liveSyncGlitchOptionKeysGlitch) {
      expect(
        liveSyncSettingGroupsGlitch.contains(liveSyncSettingGroupGlitch(key)),
        true,
        reason: key,
      );
    }
  });

  test('installed extension identities are the preference source format', () {
    const identity =
        '["javascript","https://repo.example/index.json","7809","ko","manga"]';
    expect(validLiveSyncInstalledExtensionsGlitch([identity]), true);
    expect(validLiveSyncInstalledExtensionsGlitch([]), true);
    expect(
      validLiveSyncInstalledExtensionsGlitch([
        '["javascript","repo","x","ko","manga"]',
      ]),
      false,
    );
    expect(
      validLiveSyncInstalledExtensionsGlitch([
        '["javascript","repo","1","ko","comic"]',
      ]),
      false,
    );
    expect(validLiveSyncInstalledExtensionsGlitch(['not json']), false);
    expect(validLiveSyncInstalledExtensionsGlitch([1]), false);
    expect(
      validLiveSyncSettingGlitch('installed_extensions', [identity]),
      true,
    );
    expect(validLiveSyncExtensionVersionsGlitch({identity: '1.0.3'}), true);
    expect(validLiveSyncExtensionVersionsGlitch({identity: '1.0.3-b'}), false);
    expect(validLiveSyncExtensionVersionsGlitch({identity: 103}), false);
    expect(validLiveSyncExtensionVersionsGlitch({'not json': '1.0'}), false);
    expect(validLiveSyncExtensionVersionsGlitch([identity]), false);
    expect(
      validLiveSyncSettingGlitch('installed_extension_versions', {
        identity: '1.0.3',
      }),
      true,
    );
    expect(
      liveSyncSettingGroupGlitch('installed_extension_versions'),
      'installed_extensions',
    );
  });
}
