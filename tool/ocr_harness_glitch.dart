import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:mangayomi/glitch/providers/ocr_compute_units_glitch.dart';
import 'package:mangayomi/glitch/services/translate/ai_api_glitch.dart';
import 'package:mangayomi/glitch/services/translate/device_ocr_glitch.dart';
import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/model_store_glitch.dart';

final _page = Platform.environment['PAGE'] ?? '';
final _bundle = Platform.environment['BUNDLE'] ?? '';
final _units = Platform.environment['UNITS'] ?? 'auto';
final _decode = Platform.environment['DECODE'] ?? 'auto';
final _lines = Platform.environment['LINES'] == '1';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SizedBox.shrink());
  var code = 1;
  try {
    deviceOcrLogGlitch = stdout.writeln;
    OcrComputeUnitsGlitch.store.file = () async =>
        File('${Directory.systemTemp.path}/glitch_ocr_harness_units');
    await OcrComputeUnitsGlitch.store.save(_units);
    OcrComputeUnitsGlitch.decodeStore.file = () async =>
        File('${Directory.systemTemp.path}/glitch_ocr_harness_decode');
    await OcrComputeUnitsGlitch.decodeStore.save(_decode);
    final store = UpscaleModelStoreGlitch.instance;
    await store.load();
    final root =
        '${(await store.directory()).path}/glitch_models/1/${store.platform}';
    final target = Directory('$root/$deviceOcrModelModeGlitch');
    if (!await target.exists()) {
      await Process.run('cp', ['-R', _bundle, target.path]);
    }
    store.installedModes.add(deviceOcrModelModeGlitch);
    stdout.writeln(
      'supported=${await deviceOcrSupportedGlitch()} ready=${await deviceOcrReadyGlitch()}',
    );
    if (_lines) deviceOcrBlockMaxCharsGlitch = 0;
    if (await FileSystemEntity.isDirectory(_page)) {
      final pages =
          Directory(_page)
              .listSync()
              .whereType<File>()
              .map((f) => f.path)
              .where((p) => p.endsWith('.png'))
              .toList()
            ..sort();
      await deviceOcrWarmUpGlitch();
      await deviceOcrReportGlitch;
      for (final page in pages) {
        await deviceRecognizePageGlitch(page);
        await deviceRecognizePageGlitch(page);
      }
      await stdout.flush();
      exit(0);
    }
    final started = DateTime.now();
    final blocks = await deviceRecognizePageGlitch(_page);
    stdout.writeln(
      'ocr ${DateTime.now().difference(started).inMilliseconds} ms (first, includes model load), ${blocks.length} blocks',
    );
    final reportStarted = DateTime.now();
    await deviceOcrReportGlitch;
    stdout.writeln(
      'report ${DateTime.now().difference(reportStarted).inMilliseconds} ms (waited after first page)',
    );
    final again = DateTime.now();
    await deviceRecognizePageGlitch(_page);
    stdout.writeln(
      'ocr ${DateTime.now().difference(again).inMilliseconds} ms (second)',
    );
    for (final b in blocks) {
      stdout.writeln(
        '  ${b.rect} ${b.vertical ? 'V' : 'H'} plain=${b.plain} ${jsonEncode(b.text)}',
      );
    }
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final body = jsonDecode(await utf8.decoder.bind(request).join());
      final user = (body['messages'] as List).single['content'] as String;
      final ids = [
        for (final s in jsonDecode(user)['segments'] as List) s['id'] as int,
      ];
      request.response
        ..headers.contentType = ContentType.json
        ..write(
          jsonEncode({
            'stop_reason': 'end_turn',
            'content': [
              {
                'type': 'text',
                'text': jsonEncode({
                  'segments': [
                    for (final id in ids) {'id': id, 'text': 'T$id'},
                  ],
                }),
              },
            ],
          }),
        )
        ..close();
    });
    aiApiEndpointsGlitch['claude'] = Uri.parse(
      'http://127.0.0.1:${server.port}/v1/',
    );
    // ignore: invalid_use_of_visible_for_testing_member
    aiApiPresetKeyGlitch('claude', 'harness');
    final started2 = DateTime.now();
    final translated = await translatePageGlitch(
      _page,
      source: 'ja',
      target: 'ko',
      ocr: PageTranslateSettingGlitch.ocrDevice,
      translator: 'claude',
      onStage: (stage) => stdout.writeln('stage $stage'),
    );
    stdout.writeln(
      'translate ${DateTime.now().difference(started2).inMilliseconds} ms (OCR cached)',
    );
    stdout.writeln(jsonEncode([for (final b in translated) b.toJson()]));
    await server.close(force: true);
    code = translated.isNotEmpty ? 0 : 2;
  } catch (error, stack) {
    stdout.writeln('harness failed: $error\n$stack');
  }
  await stdout.flush();
  exit(code);
}
