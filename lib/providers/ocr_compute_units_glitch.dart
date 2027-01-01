import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/services/file_setting_glitch.dart';

const ocrComputeUnitChoicesGlitch = ['auto', 'gpu', 'cpu'];

class OcrComputeUnitsGlitch {
  OcrComputeUnitsGlitch._();

  static final store = FileSettingGlitch<String>(
    'glitch_ocr_compute_units',
    'auto',
    (text) {
      final value = jsonDecode(text);
      return ocrComputeUnitChoicesGlitch.contains(value)
          ? value as String
          : 'auto';
    },
  );

  static final decodeStore = FileSettingGlitch<String>(
    'glitch_ocr_decode_units',
    'auto',
    (text) {
      final value = jsonDecode(text);
      return ocrComputeUnitChoicesGlitch.contains(value)
          ? value as String
          : 'auto';
    },
  );

  static String get current => store.current;
  static String get decode => decodeStore.current;
  static Future<void> load() => Future.wait([store.load(), decodeStore.load()]);
}

final ocrDecodeUnitsProviderGlitch =
    AsyncNotifierProvider<OcrDecodeUnitsNotifierGlitch, String>(
      OcrDecodeUnitsNotifierGlitch.new,
    );

class OcrDecodeUnitsNotifierGlitch extends AsyncNotifier<String>
    with SerialWritesGlitch<String> {
  @override
  Future<String> build() async {
    await OcrComputeUnitsGlitch.load();
    return OcrComputeUnitsGlitch.decode;
  }

  Future<void> set(String value) =>
      writeGlitch(() => OcrComputeUnitsGlitch.decodeStore.save(value));
}

final ocrComputeUnitsProviderGlitch =
    AsyncNotifierProvider<OcrComputeUnitsNotifierGlitch, String>(
      OcrComputeUnitsNotifierGlitch.new,
    );

class OcrComputeUnitsNotifierGlitch extends AsyncNotifier<String>
    with SerialWritesGlitch<String> {
  @override
  Future<String> build() async {
    await OcrComputeUnitsGlitch.load();
    return OcrComputeUnitsGlitch.current;
  }

  Future<void> set(String value) =>
      writeGlitch(() => OcrComputeUnitsGlitch.store.save(value));
}
