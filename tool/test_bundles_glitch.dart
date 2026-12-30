import 'dart:io';

const _alone = <String>{
  'test/glitch/modules/manga/reader/upscale_interaction_glitch_test.dart',
  'test/glitch/modules/manga/reader/subsampling_scale_image_view/src/page_drag_glitch_test.dart',
  'test/glitch/modules/novel/widgets/novel_boundary_theme_glitch_test.dart',
  'test/glitch/services/download_engine/assistant_probe_glitch_test.dart',
  'test/modules/more/about/licenses_screen_test.dart',
  'test/services/download_manager/download_retry_test.dart',
  'test/glitch/services/http/certificate_policy_glitch_test.dart',
  'test/glitch/services/http/hls_recovery_glitch_test.dart',
  'test/glitch/services/translate/page_translate_cache_glitch_test.dart',
  'test/glitch/services/wireguard/exit_route_glitch_test.dart',
  'test/glitch/services/live_sync/runtime_glitch_test.dart',
  'test/glitch/services/live_sync/e2ee_secrets_glitch_test.dart',
  'test/glitch/services/live_sync/live_sync_secure_storage_glitch_test.dart',
  'test/glitch/services/live_sync/settings_runtime_glitch_test.dart',
  'test/glitch/services/secure_storage_glitch_test.dart',
  'test/glitch/services/translate/device_ocr_glitch_test.dart',
  'test/glitch/services/translate/download_translate_queue_glitch_test.dart',
};

const _bundles = {'plain': 3, 'widget': 2, 'bound': 4, 'mixed': 2};

void main() {
  final out = Directory('build/test_bundles_glitch');
  if (out.existsSync()) out.deleteSync(recursive: true);
  out.createSync(recursive: true);
  File('${out.path}/flutter_test_config.dart').writeAsStringSync(
    "export '../../test/glitch/services/http/flutter_test_config.dart';\n",
  );
  final files =
      Directory('test')
          .listSync(recursive: true)
          .whereType<File>()
          .map((f) => f.path.replaceAll(r'\', '/'))
          .where((p) => p.endsWith('_test.dart'))
          .toList()
        ..sort();
  final alone = <String>[];
  final kinds = {for (final kind in _bundles.keys) kind: <String>[]};
  for (final path in files) {
    final text = File(path).readAsStringSync();
    if (_alone.contains(path) ||
        text.contains('RustLib.init(') ||
        text.contains(RegExp('^@', multiLine: true)) ||
        !text.contains(
          RegExp(r'^void main\(\) (async )?\{', multiLine: true),
        )) {
      alone.add(path);
      continue;
    }
    final widgets = text.contains('testWidgets(');
    final plain = text.contains(RegExp(r'^\s*test\(', multiLine: true));
    if (text.contains('runAsync')) {
      alone.add(path);
      continue;
    }
    kinds[widgets
            ? (plain ? 'mixed' : 'widget')
            : text.contains('TestWidgetsFlutterBinding')
            ? (plain ? 'bound' : 'widget')
            : 'plain']!
        .add(path);
  }
  final paths = <String>[];
  for (final MapEntry(key: kind, value: list) in kinds.entries) {
    final bundles = List.generate(_bundles[kind]!, (_) => <String>[]);
    for (final path in list) {
      bundles[path.codeUnits.fold(0, (a, b) => a + b) % bundles.length].add(
        path,
      );
    }
    for (final (i, members) in bundles.indexed) {
      final file = File('${out.path}/${kind}_$i.dart');
      file.writeAsStringSync(
        [
          if (kind == 'plain') "import 'dart:io';",
          "import 'package:flutter_test/flutter_test.dart';",
          for (final (n, path) in members.indexed)
            "import '../../$path' as t$n;",
          'void main() {',
          if (kind == 'plain') '  setUp(() => HttpOverrides.global = null);',
          for (final (n, path) in members.indexed)
            "  group('$path', t$n.main);",
          '}',
          '',
        ].join('\n'),
      );
      paths.add(file.path);
    }
  }
  stdout.writeln([...paths, ...alone].join(' '));
}
