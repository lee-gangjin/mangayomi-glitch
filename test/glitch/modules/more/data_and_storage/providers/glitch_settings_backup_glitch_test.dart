import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/modules/more/data_and_storage/providers/glitch_settings_backup_glitch.dart';

void main() {
  test('glitch settings round-trip through the backup section', () async {
    final source = Directory.systemTemp.createTempSync('glitch_backup_src');
    final target = Directory.systemTemp.createTempSync('glitch_backup_dst');
    addTearDown(() => source.deleteSync(recursive: true));
    addTearDown(() => target.deleteSync(recursive: true));
    File('${source.path}/glitch_chapter_number_notice.json')
        .writeAsStringSync('true');
    File('${source.path}/glitch_manga_upscale').writeAsStringSync('anime4k');
    File('${source.path}/glitch_novel_defaults.json').writeAsStringSync(
      '{"ltr_by_default":true,"navigation_layout":6,"tapping_inversion":3,"show_navigation_overlay_on_start":true}',
    );
    File('${source.path}/glitch_translate_prefetch').writeAsStringSync('5');
    File('${source.path}/glitch_extension_reading.json')
        .writeAsStringSync('{"42":"rtl"}');
    File('${source.path}/glitch_extension_manga_upscale.json')
        .writeAsStringSync('{"42":"anime4k"}');
    File('${source.path}/glitch_extension_video_upscale.json')
        .writeAsStringSync('{"42":"off"}');
    File('${source.path}/glitch_remote_upscale.json')
        .writeAsStringSync('{"enabled":true,"token":"tk"}');
    Directory('${source.path}/glitch_manga_upscale_overrides').createSync();
    File('${source.path}/glitch_manga_upscale_overrides/42')
        .writeAsStringSync('waifu2x');
    File('${source.path}/glitch_manga_upscale_overrides/notes.txt')
        .writeAsStringSync('x');
    Directory('${source.path}/glitch_page_translate_overrides').createSync();
    File('${source.path}/glitch_page_translate_overrides/42')
        .writeAsStringSync('null');
    File('${source.path}/glitch_live_sync_mode.json').writeAsStringSync('{}');
    File('${source.path}/glitch_shaders').createSync();
    Directory('${source.path}/glitch_seek_hide').createSync();
    File('${source.path}/glitch_grid_extent').writeAsStringSync('a' * 65537);

    final section = await backupGlitchSettingsGlitch(() async => source);
    expect(section.keys.toSet(), {
      'glitch_manga_upscale',
      'glitch_novel_defaults.json',
      'glitch_chapter_number_notice.json',
      'glitch_translate_prefetch',
      'glitch_extension_reading.json',
      'glitch_extension_manga_upscale.json',
      'glitch_extension_video_upscale.json',
      'glitch_remote_upscale.json',
      'glitch_manga_upscale_overrides/42',
      'glitch_page_translate_overrides/42',
    });

    final written = await writeGlitchSettingsBackupGlitch({
      'version': '2',
      'glitch': {
        ...section,
        'glitch_live_sync_mode.json': '{}',
        '../escape': 'no',
        'glitch_page_translate_overrides/../x': 'no',
        'glitch_manga_upscale_overrides/../x': 'no',
        'glitch_seek_hide': 7,
      },
    }, () async => target);
    expect(written.toSet(), section.keys.toSet());
    for (final name in [
      'glitch_novel_defaults.json',
      'glitch_extension_manga_upscale.json',
      'glitch_extension_video_upscale.json',
    ]) {
      expect(File('${target.path}/$name').readAsStringSync(), section[name]);
    }
    expect(
      File('${target.path}/glitch_manga_upscale').readAsStringSync(),
      'anime4k',
    );
    expect(
      File('${target.path}/glitch_manga_upscale_overrides/42')
          .readAsStringSync(),
      'waifu2x',
    );
    expect(
      File('${target.path}/glitch_live_sync_mode.json').existsSync(),
      false,
    );
    expect(File('${target.path}/glitch_seek_hide').existsSync(), false);
    expect(
      File('${target.path}/glitch_translate_prefetch').readAsStringSync(),
      '5',
    );
    expect(File('${target.parent.path}/escape').existsSync(), false);

    expect(
      await writeGlitchSettingsBackupGlitch({
        'version': '2',
      }, () async => target),
      isEmpty,
    );
  });
}
