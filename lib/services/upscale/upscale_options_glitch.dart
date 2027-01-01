import 'package:mangayomi/utils/atomic_json.dart';
import 'package:mangayomi/services/file_setting_glitch.dart';

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import 'package:mangayomi/services/upscale/upscale_glitch.dart';

enum UpscaleOptionGlitch {
  label,
  downloadLabel,
  queue;

  bool get defaultValue => this == label;
  String title(bool ko) => switch (this) {
    label => ko ? '업스케일 문구 표시' : 'Show upscale label',
    downloadLabel => ko ? '다운로드 업스케일 문구 표시' : 'Show download upscale label',
    queue => ko ? '업스케일 대기 표시' : 'Show upscale queue',
  };
}

final upscaleOptionProviderGlitch =
    AsyncNotifierProvider.family<
      UpscaleOptionSettingGlitch,
      bool,
      UpscaleOptionGlitch
    >(UpscaleOptionSettingGlitch.new);

class UpscaleOptionSettingGlitch extends AsyncNotifier<bool>
    with SerialWritesGlitch<bool> {
  UpscaleOptionSettingGlitch(this.option);
  final UpscaleOptionGlitch option;
  Future<File> _file() async => File(
    '${(await getApplicationSupportDirectory()).path}/glitch_upscale_${option.name}',
  );

  @override
  Future<bool> build() async {
    try {
      return switch (await (await _file()).readAsString()) {
        'true' => true,
        'false' => false,
        _ => option.defaultValue,
      };
    } on FileSystemException {
      return option.defaultValue;
    }
  }

  Future<void> set(bool value) => writeGlitch(() async {
    await writeJsonFileGlitch(await _file(), value);
    return value;
  });
}

final downloadUpscaleProviderGlitch =
    AsyncNotifierProvider<MangaUpscaleSettingGlitch, MangaUpscaleModeGlitch>(
      () => MangaUpscaleSettingGlitch(fileName: 'glitch_download_upscale'),
    );
