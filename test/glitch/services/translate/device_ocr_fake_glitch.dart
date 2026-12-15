import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/providers/ocr_compute_units_glitch.dart';
import 'package:mangayomi/glitch/services/translate/device_ocr_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/model_catalog_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/model_store_glitch.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';

class DeviceOcrFakeGlitch {
  DeviceOcrFakeGlitch._(this.root, this._store);
  final Directory root;
  final UpscaleModelStoreGlitch _store;
  final calls = <String>[];
  final gates = <String, Completer<void>>{};
  int interleaved = 0;
  String? active;
  String? loadError;
  String backend = 'fake';
  String? lastSource;
  final loads = <bool?>[];
  final units = <String?>[];
  final decodes = <String?>[];
  List<String> reportLines = const [];
  int checkToken = 14;
  int regions = 1;
  int size = 128;
  bool checkError = false;

  static Future<DeviceOcrFakeGlitch> install() async {
    final root = Directory.systemTemp.createTempSync('device-ocr-fake');
    final dir = Directory(
      '${root.path}/glitch_models/$upscaleModelRevisionGlitch/apple/$deviceOcrModelModeGlitch',
    )..createSync(recursive: true);
    final vocab = List<String>.filled(16003, '');
    for (var i = 0; i < 10; i++) {
      vocab[14 + i] = 'p$i';
    }
    final files = <String, List<int>>{
      'vocab.json': utf8.encode(jsonEncode(vocab)),
      'pos_embedding.bin': Float32List(256 * 768).buffer.asUint8List(),
      'config.json': utf8.encode(
        jsonEncode({
          'bos': 16001,
          'eos': 16002,
          'pad': 16000,
          'text_rope_offset': 64.0,
        }),
      ),
    };
    for (final entry in files.entries) {
      File('${dir.path}/${entry.key}').writeAsBytesSync(entry.value);
    }
    final store = UpscaleModelStoreGlitch(
      directory: () async => root,
      platform: 'apple',
      catalog: {
        'apple-$deviceOcrModelModeGlitch': {
          'size': 0,
          'sha256': '',
          'files': {
            for (final entry in files.entries)
              entry.key: {
                'size': entry.value.length,
                'sha256': sha256.convert(entry.value).toString(),
              },
          },
        },
      },
    );
    final fake = DeviceOcrFakeGlitch._(root, store);
    OcrComputeUnitsGlitch.store.file = () async =>
        File('${root.path}/glitch_ocr_compute_units');
    OcrComputeUnitsGlitch.decodeStore.file = () async =>
        File('${root.path}/glitch_ocr_decode_units');
    await OcrComputeUnitsGlitch.store.reload();
    await OcrComputeUnitsGlitch.decodeStore.reload();
    deviceOcrPlatformGlitch = true;
    deviceOcrStoreGlitch = store;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(deviceOcrChannelGlitch, fake._handle);
    expect(await Zone.root.run(deviceOcrSupportedGlitch), isTrue);
    fake.calls.clear();
    deviceOcrTurnGlitch = DbWriteQueue();
    return fake;
  }

  Future<void> uninstall() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(deviceOcrChannelGlitch, null);
    deviceOcrStoreGlitch = UpscaleModelStoreGlitch.instance;
    deviceOcrPlatformGlitch =
        Platform.isIOS || Platform.isAndroid || Platform.isMacOS;
    _store.dispose();
    root.deleteSync(recursive: true);
  }

  Iterable<String> get detected =>
      calls.where((c) => c.startsWith('detect ')).map((c) => c.substring(7));

  Future<Object?> _handle(MethodCall call) async {
    final args = call.arguments is Map ? call.arguments as Map : const {};
    final source = args['source'] as String?;
    final name = source?.split('/').last;
    calls.add(name == null ? call.method : '${call.method} $name');
    switch (call.method) {
      case 'supported':
        return true;
      case 'report':
        return reportLines;
      case 'load':
        loads.add(args['htp'] as bool?);
        units.add(args['units'] as String?);
        decodes.add(args['decode'] as String?);
        if (loadError != null) {
          throw PlatformException(code: 'load', message: loadError);
        }
        return backend;
      case 'detect':
        if (active != null) interleaved++;
        active = name;
        await gates[name]?.future;
        final prob = Float32List(64 * 64);
        for (var r = 0; r < regions; r++) {
          for (var y = 10 + r * 6; y < 13 + r * 6; y++) {
            for (var x = 8; x < 20; x++) {
              prob[y * 64 + x] = 0.9;
            }
          }
        }
        return {
          'width': size,
          'height': size,
          'prob': prob,
          'rw': 64,
          'rh': 64,
        };
      case 'crops':
        lastSource = name;
        if (name!.startsWith('glitch_ocr_')) {
          return [
            for (final size in args['sizes'] as List)
              Uint8List(((size as List)[0] as int) * (size[1] as int) * 3),
          ];
        }
        if (active != name) interleaved++;
        return [
          for (final size in args['sizes'] as List)
            Uint8List(((size as List)[0] as int) * (size[1] as int) * 3),
        ];
      case 'prefill':
        await gates['prefill']?.future;
        if (lastSource!.startsWith('glitch_ocr_')) {
          if (checkError) {
            throw PlatformException(code: 'prefill', message: 'htp');
          }
          return checkToken;
        }
        return 14 + int.parse(RegExp(r'\d+').firstMatch(active!)!.group(0)!);
      case 'decode':
        return 16002;
      case 'plain':
        if (active != name) interleaved++;
        active = null;
        return [for (final _ in args['rects'] as List) true];
    }
    throw StateError(call.method);
  }
}
