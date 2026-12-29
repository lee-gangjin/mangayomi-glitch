// ignore_for_file: no_adjacent_strings_in_list
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/providers/video_enhance_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/upscale_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/upscale_metalfx_glitch.dart';

void main() {
  test('manga upscale choices keep their stored names and native ids', () {
    expect(
      [
        for (final m in MangaUpscaleModeGlitch.values)
          '${m.name}|${m.nativeMode}|${m.title(true)}|${m.title(false)}|'
              '${m.remoteOnly}|${m.localOnly}|${neuralModelGlitch(m.nativeMode)}',
      ],
      [
        'off|0|끄기|Off|false|false|null',
        'anime4k|2|Anime4K|Anime4K|false|false|null',
        'waifu2x|1|waifu2x|waifu2x|false|false|waifu2x',
        'realcugan|3|Real-CUGAN|Real-CUGAN|false|false|realcugan',
        'realesrgan|4|Real-ESRGAN|Real-ESRGAN|false|false|realesrgan',
        'mangajanai|5|JaNai|JaNai|true|false|null',
        'metalfx|7|MetalFX|MetalFX|false|true|null',
        'remote|-1|글리치 어시스턴트|Glitch Assistant|true|false|null',
        'janaiSpan|8|JaNai (SPAN)|JaNai (SPAN)|false|true|janai-span',
      ],
    );
    for (final m in MangaUpscaleModeGlitch.values) {
      expect(MangaUpscaleModeGlitch.parse(m.name), m);
      expect(MangaUpscaleModeGlitch.fromNative(m.nativeMode), m);
    }
    expect(
      MangaUpscaleModeGlitch.parse('janai'),
      MangaUpscaleModeGlitch.mangajanai,
    );
    expect(
      MangaUpscaleModeGlitch.parse('illustrationjanai'),
      MangaUpscaleModeGlitch.mangajanai,
    );
    expect(MangaUpscaleModeGlitch.parse('unknown'), MangaUpscaleModeGlitch.off);
    expect(
      MangaUpscaleModeGlitch.fromNative(6),
      MangaUpscaleModeGlitch.mangajanai,
    );
    expect(MangaUpscaleModeGlitch.fromNative(99), MangaUpscaleModeGlitch.off);
  });

  test('video upscale choices keep their stored names and platforms', () {
    expect(
      [
        for (final m in VideoUpscaleModeGlitch.values)
          '${m.name}|${m.title(true)}|${m.title(false)}|${m.native}|'
              '${m.shaders(mobile: true).join(',')}|'
              '${m.shaders(mobile: false).join(',')}',
      ],
      [
        'off|끄기|Off|||',
        'videoToolbox|VTSuperResolution|VTSuperResolution|vt||',
        'metalFx|MTLFXSpatialScaler|MTLFXSpatialScaler|metalfx||',
        'anime4k|Anime4K|Anime4K||'
            'Anime4K_Clamp_Highlights.glsl,Anime4K_Upscale_CNN_x2_M.glsl,'
            'Anime4K_AutoDownscalePre_x2.glsl,Anime4K_AutoDownscalePre_x4.glsl,'
            'Anime4K_Upscale_CNN_x2_S.glsl|'
            'Anime4K_Clamp_Highlights.glsl,Anime4K_Upscale_CNN_x2_VL.glsl,'
            'Anime4K_AutoDownscalePre_x2.glsl,Anime4K_AutoDownscalePre_x4.glsl,'
            'Anime4K_Upscale_CNN_x2_M.glsl',
        'fsr|FSR 1|FSR 1||FSR.glsl|FSR.glsl',
        'artcnn|ArtCNN|ArtCNN||ArtCNN_C4F16_v1.1.0.glsl|'
            'ArtCNN_C4F16_v1.1.0.glsl',
        'anime4kRestore|Anime4K 복원|Anime4K Restore||'
            '${VideoUpscaleModeGlitch.anime4kRestore.shaders(mobile: true).join(",")}|'
            '${VideoUpscaleModeGlitch.anime4kRestore.shaders(mobile: false).join(",")}',
      ],
    );
    expect(
      [
        for (final m in VideoUpscaleModeGlitch.values)
          if (m.planar) m,
      ],
      [VideoUpscaleModeGlitch.fsr, VideoUpscaleModeGlitch.artcnn],
    );
    String names(VideoPlatformGlitch p) =>
        VideoUpscaleModeGlitch.choices(p).map((m) => m.name).join(',');
    expect(
      names(.apple),
      'off,videoToolbox,metalFx,anime4k,fsr,artcnn,anime4kRestore',
    );
    expect(names(.windows), 'off,anime4k,fsr,artcnn,anime4kRestore');
    expect(names(.linux), 'off,anime4k,fsr,artcnn,anime4kRestore');
    expect(names(.android), 'off,anime4k,fsr,artcnn,anime4kRestore');
    expect(
      [
        for (final m in MangaUpscaleModeGlitch.values)
          if (m.hasModel) m.nativeMode,
      ],
      [2, 1, 3, 4, 8],
    );
    String frames(VideoPlatformGlitch p) =>
        VideoInterpolationModeGlitch.choices(p).map((m) => m.name).join(',');
    expect(frames(.apple), 'off,vtFrameInterpolation');
    expect(frames(.windows), 'off,framerate');
    expect(frames(.linux), 'off,framerate');
    expect(frames(.android), 'off');
  });
}
