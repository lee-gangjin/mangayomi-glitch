import 'dart:io';

const janaiRevisionGlitch = 'janai-auto-v1';
const janaiModelsGlitch = [
  'illustrationjanai',
  'mangajanai-1200p',
  'mangajanai-1300p',
  'mangajanai-1400p',
  'mangajanai-1500p',
  'mangajanai-1600p',
  'mangajanai-1920p',
  'mangajanai-2048p',
];

bool isJaNaiModeGlitch(int mode) => mode == 5 || mode == 6;
int normalizeJaNaiModeGlitch(int mode) => mode == 6 ? 5 : mode;

String janaiOutputPathGlitch(String target, String model) =>
    '$target-$model.png';

Future<File?> cachedJaNaiOutputGlitch(String target) async {
  final candidates = await Future.wait([
    for (final model in janaiModelsGlitch)
      () async {
        final file = File(janaiOutputPathGlitch(target, model));
        return await file.exists() ? file : null;
      }(),
  ]);
  return candidates.whereType<File>().firstOrNull;
}
