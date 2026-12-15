import 'model_store_glitch.dart';
import 'upscale_choice_glitch.dart';
export 'upscale_choice_glitch.dart';

import 'package:mangayomi/glitch/providers/neural_engine_glitch.dart';

import 'package:mangayomi/glitch/services/file_setting_glitch.dart';
import 'package:mangayomi/glitch/services/atomic_json_glitch.dart';
import 'package:mangayomi/glitch/repositories/title_settings_files_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/upscale_metalfx_glitch.dart';
import 'package:mangayomi/glitch/services/extension_upscale_glitch.dart';
import 'package:mangayomi/repositories/manga_repository.dart';

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/upscale_engine_glitch.dart';
import 'package:path_provider/path_provider.dart';

final upscaleRunnerProviderGlitch =
    Provider<Future<String?> Function(UpscaleJobGlitch, String, int)>(
      (ref) => UpscaleEngineGlitch.instance.run,
    );

enum MangaUpscaleModeGlitch implements UpscaleChoiceGlitch {
  off(0, ''),
  anime4k(2, 'Anime4K', hasModel: true, license: true),
  waifu2x(1, 'waifu2x', hasModel: true, license: true, neural: 'waifu2x'),
  realcugan(
    3,
    'Real-CUGAN',
    hasModel: true,
    license: true,
    neural: 'realcugan',
    revision: '3-se5',
  ),
  realesrgan(
    4,
    'Real-ESRGAN',
    hasModel: true,
    license: true,
    neural: 'realesrgan',
  ),
  mangajanai(5, 'JaNai', remoteOnly: true, license: true),
  metalfx(7, 'MetalFX', localOnly: true),

  remote(-1, '', remoteOnly: true),
  janaiSpan(
    8,
    'JaNai (SPAN)',
    localOnly: true,
    hasModel: true,
    neural: 'janai-span',
    nonCommercial: true,
  );

  const MangaUpscaleModeGlitch(
    this.nativeMode,
    this._title, {
    this.remoteOnly = false,
    this.localOnly = false,
    this.hasModel = false,
    this.license = false,
    this.nonCommercial = false,
    this.neural,
    this.revision,
  });
  final int nativeMode;
  final String _title;
  final bool remoteOnly;
  final bool localOnly;
  final bool hasModel;
  final bool license;
  final bool nonCommercial;
  final String? neural;
  final String? revision;

  @override
  String title(bool ko) => switch (this) {
    off => upscaleOffTitleGlitch(ko),
    remote => ko ? '글리치 어시스턴트' : 'Glitch Assistant',
    _ => _title,
  };
  static MangaUpscaleModeGlitch parse(String value) => switch (value) {
    'janai' || 'illustrationjanai' => mangajanai,
    _ => values.asNameMap()[value] ?? off,
  };

  static List<MangaUpscaleModeGlitch> get local => values
      .where(
        (mode) =>
            !mode.remoteOnly && (mode != metalfx || metalFXPlatformGlitch),
      )
      .toList();
  static MangaUpscaleModeGlitch fromNative(int mode) => values.firstWhere(
    (m) => m.nativeMode == (mode == 6 ? 5 : mode),
    orElse: () => off,
  );
}

MangaUpscaleModeGlitch resolveRemoteDownloadModeGlitch(
  RemoteUpscaleConfigGlitch remote,
  MangaUpscaleModeGlitch reader,
) =>
    !remote.activeFor(reader.localOnly ? 0 : reader.nativeMode) ||
        (remote.mode == 0 && reader.localOnly)
    ? MangaUpscaleModeGlitch.off
    : MangaUpscaleModeGlitch.fromNative(remote.modelFor(reader.nativeMode));

bool _licenseRegistered = false;
final mangaUpscaleProviderGlitch =
    AsyncNotifierProvider<MangaUpscaleSettingGlitch, MangaUpscaleModeGlitch>(
      MangaUpscaleSettingGlitch.new,
    );

class MangaUpscaleSettingGlitch extends AsyncNotifier<MangaUpscaleModeGlitch>
    with SerialWritesGlitch<MangaUpscaleModeGlitch> {
  MangaUpscaleSettingGlitch({this.fileName = 'glitch_manga_upscale'});
  final String fileName;
  Future<File> _file() async =>
      File('${(await getApplicationSupportDirectory()).path}/$fileName');
  @override
  Future<MangaUpscaleModeGlitch> build() async {
    if (!_licenseRegistered) {
      _licenseRegistered = true;
      LicenseRegistry.addLicense(() async* {
        for (final name in [
          for (final mode in MangaUpscaleModeGlitch.values)
            if (mode.license) mode.name,
          'upscale_gpu',
        ]) {
          yield LicenseEntryWithLineBreaks([
            name,
          ], await rootBundle.loadString('assets/${name}_license_glitch.txt'));
        }
      });
    }
    try {
      return MangaUpscaleModeGlitch.parse(await (await _file()).readAsString());
    } catch (_) {
      return MangaUpscaleModeGlitch.off;
    }
  }

  Future<void> set(MangaUpscaleModeGlitch value) => writeGlitch(() async {
    await writeTextFileGlitch(await _file(), value.name);
    return value;
  });
}

final titleReaderSettingsChangedGlitch = ValueNotifier(0);

final mangaUpscaleOverrideProviderGlitch =
    AsyncNotifierProvider.family<
      MangaUpscaleOverrideGlitch,
      MangaUpscaleModeGlitch?,
      int
    >(MangaUpscaleOverrideGlitch.new);

class MangaUpscaleOverrideGlitch
    extends AsyncNotifier<MangaUpscaleModeGlitch?> {
  MangaUpscaleOverrideGlitch(this.mangaId);
  final int mangaId;

  static Future<void> resetAll() {
    return mangaUpscaleWritesGlitch.run(() async {
      final directory = Directory(
        '${(await getApplicationSupportDirectory()).path}/glitch_manga_upscale_overrides',
      );
      if (await directory.exists()) {
        await for (final file in directory.list()) {
          if (file is File &&
              RegExp(r'^\d+$').hasMatch(file.uri.pathSegments.last)) {
            await file.writeAsString('default', flush: true);
          }
        }
      }
      titleReaderSettingsChangedGlitch.value++;
    });
  }

  static Future<void> delete(int mangaId) =>
      deleteTitleSettingFileGlitch(mangaUpscaleOverridesDirGlitch, mangaId);

  Future<File> _file() async => File(
    '${(await getApplicationSupportDirectory()).path}/glitch_manga_upscale_overrides/$mangaId',
  );
  @override
  Future<MangaUpscaleModeGlitch?> build() async {
    try {
      final file = await _file();
      if (!await file.exists()) return null;
      final value = await file.readAsString();
      return MangaUpscaleModeGlitch.values
          .where((mode) => mode.name == value)
          .firstOrNull;
    } on FileSystemException catch (error) {
      if (error.osError?.errorCode == 2) return null;
      rethrow;
    }
  }

  Future<void> set(MangaUpscaleModeGlitch? value) async {
    await mangaUpscaleWritesGlitch.run(() async {
      await future;
      await writeTextFileGlitch(await _file(), value?.name ?? 'default');
      if (ref.mounted) state = AsyncData(value);
      titleReaderSettingsChangedGlitch.value++;
    });
  }
}

final requestedMangaUpscaleProviderGlitch =
    Provider.family<AsyncValue<MangaUpscaleModeGlitch>, int?>((ref, mangaId) {
      var fallback = ref.watch(mangaUpscaleProviderGlitch);
      if (mangaId == null) return fallback;
      final global = fallback;
      fallback = ref
          .watch(extensionMangaUpscaleProviderGlitch)
          .when(
            data: (modes) {
              if (modes.isEmpty) return global;
              final sourceId = ref.watch(
                mangaUpscaleSourceProviderGlitch(mangaId),
              );
              final mode = modes[sourceId];
              return mode == null ||
                      (mode == MangaUpscaleModeGlitch.metalfx &&
                          !metalFXPlatformGlitch)
                  ? global
                  : AsyncData(mode);
            },
            loading: () => const AsyncLoading(),
            error: (error, stack) => AsyncError(error, stack),
          );
      return ref
          .watch(mangaUpscaleOverrideProviderGlitch(mangaId))
          .when(
            data: (mode) =>
                mode == null ||
                    (mode == MangaUpscaleModeGlitch.metalfx &&
                        !metalFXPlatformGlitch)
                ? fallback
                : AsyncData(mode),
            loading: () => const AsyncLoading(),
            error: (error, stack) => AsyncError(error, stack),
          );
    });

final mangaUpscaleSourceProviderGlitch = Provider.family<int?, int>(
  (ref, id) => mangaRepository.findById(id)?.sourceId,
);

final extensionMangaUpscaleProviderGlitch =
    AsyncNotifierProvider<
      ExtensionUpscaleSettingGlitch<MangaUpscaleModeGlitch>,
      Map<int, MangaUpscaleModeGlitch>
    >(
      () => ExtensionUpscaleSettingGlitch(
        'glitch_extension_manga_upscale.json',
        MangaUpscaleModeGlitch.values,
      ),
    );

final availableMangaUpscaleModesProviderGlitch =
    Provider<List<MangaUpscaleModeGlitch>>((ref) {
      if (NeuralEngineGlitch.android) {
        ref.watch(neuralEngineProviderGlitch);
        ref.watch(npuPrepareProviderGlitch);
      }
      final installed =
          ref.watch(installedUpscaleModelsProviderGlitch).value ?? <int>{};
      return MangaUpscaleModeGlitch.local
          .where(
            (mode) =>
                mode == MangaUpscaleModeGlitch.off ||
                mode == MangaUpscaleModeGlitch.metalfx ||
                (NeuralEngineGlitch.android &&
                    neuralEngineAppliesGlitch(mode.nativeMode)) ||
                installed.contains(mode.nativeMode),
          )
          .toList();
    });

final mangaUpscaleChoicesProviderGlitch =
    Provider<List<MangaUpscaleModeGlitch>>(
      (ref) => [
        ...ref.watch(availableMangaUpscaleModesProviderGlitch),
        MangaUpscaleModeGlitch.remote,
      ],
    );

final effectiveMangaUpscaleProviderGlitch =
    Provider.family<AsyncValue<MangaUpscaleModeGlitch>, int?>((ref, id) {
      final requested = ref.watch(requestedMangaUpscaleProviderGlitch(id));
      final available = ref.watch(availableMangaUpscaleModesProviderGlitch);
      final mode = requested.value;
      if (mode == null || mode.remoteOnly || available.contains(mode)) {
        return requested;
      }
      final remote = ref.watch(remoteUpscaleConfigProviderGlitch).value;
      return requested.whenData(
        (mode) => !mode.localOnly && remote?.activeFor(mode.nativeMode) == true
            ? mode
            : MangaUpscaleModeGlitch.off,
      );
    });
