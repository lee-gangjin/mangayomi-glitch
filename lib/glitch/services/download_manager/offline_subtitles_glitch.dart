import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:mangayomi/glitch/models/download_job_glitch.dart';
import 'package:mangayomi/models/video.dart';
import 'package:mangayomi/utils/extensions/string_extensions.dart';
import 'package:path/path.dart' as p;

const _order = '.order-glitch.json';
const _extensions = ['.srt', '.ass', '.ssa', '.vtt'];

String? _extension(List<int> bytes) {
  final utf16 =
      bytes.length >= 2 &&
      (bytes[0] == 0xff && bytes[1] == 0xfe ||
          bytes[0] == 0xfe && bytes[1] == 0xff);
  final head = const Utf8Decoder(allowMalformed: true)
      .convert(bytes, utf16 ? 2 : 0, bytes.length.clamp(0, 4096))
      .replaceAll('\x00', '')
      .trimLeft();
  if (head.startsWith('WEBVTT')) return '.vtt';
  if (head.contains('[V4 Styles]') ||
      RegExp(r'^ScriptType:\s*v4\.00\s*$', multiLine: true).hasMatch(head)) {
    return '.ssa';
  }
  if (head.contains('[Script Info]') ||
      head.contains('[Events]') ||
      head.startsWith('Dialogue:')) {
    return '.ass';
  }
  return RegExp(r'\d+:\d+[^\r\n]*-->\s*\d+:').hasMatch(head) ? '.srt' : null;
}

Future<void> saveOfflineSubtitlesGlitch(
  Directory directory,
  List<Track> tracks,
  Future<List<int>> Function(Track, String) load,
  void Function() check,
) async {
  final names = <String>{};
  final order = <String>[];
  for (final track in tracks) {
    check();
    final content = track.file?.trim() ?? '';
    final label = track.label?.trim() ?? '';
    if (content.isEmpty || label.isEmpty || label.contains('://')) continue;
    final base = label.replaceForbiddenCharacters(' ').trim();
    if (base.isEmpty) continue;
    var name = base;
    for (var n = 2; !names.add(name.toLowerCase()); n++) {
      name = '$base ($n)';
    }
    try {
      final path = p.join(directory.path, name);
      final saved = _extensions
          .map((ext) => File('$path$ext'))
          .where((f) => f.existsSync() && f.lengthSync() > 0)
          .firstOrNull;
      if (saved != null) {
        order.add(p.basename(saved.path));
        continue;
      }
      final bytes = await load(track, content);
      check();
      final ext = _extension(bytes);
      if (ext == null) continue;
      await directory.create(recursive: true);
      await _write('$path$ext', bytes, check);
      order.add('$name$ext');
    } on DownloadCancelledGlitch {
      rethrow;
    } catch (_) {
      check();
    }
  }
  if (order.isEmpty) return;
  try {
    await _write(
      p.join(directory.path, _order),
      utf8.encode(jsonEncode(order)),
      check,
    );
  } on FileSystemException {
    check();
  }
}

Future<void> _write(String path, List<int> bytes, void Function() check) async {
  final staged = File('$path.part');
  try {
    await staged.writeAsBytes(bytes);
    check();
    staged.renameSync(path);
  } finally {
    if (staged.existsSync()) staged.deleteSync();
  }
}

Iterable<String> _readOrder(Directory directory) {
  final file = File(p.join(directory.path, _order));
  if (FileSystemEntity.typeSync(file.path, followLinks: false) !=
      FileSystemEntityType.file) {
    return const [];
  }
  try {
    if (file.lengthSync() > 1024 * 1024) return const [];
    final names = jsonDecode(file.readAsStringSync());
    if (names is List) return names.whereType<String>();
  } on Exception {
    return const [];
  }
  return const [];
}

Future<List<Track>> loadOfflineSubtitlesGlitch(
  String chapter,
  String? downloaded,
) => Isolate.run(() => offlineSubtitlesGlitch(chapter, downloaded));

List<Track> offlineSubtitlesGlitch(String chapter, String? downloaded) {
  final tracks = <String, Track>{};
  for (final base in <String>{?downloaded, chapter}) {
    final directory = Directory('${base}_subtitles');
    if (!directory.existsSync()) continue;
    final files = {
      for (final entry in directory.listSync(followLinks: false))
        if (entry is File &&
            !entry.path.endsWith('.part') &&
            p.basename(entry.path) != _order &&
            entry.statSync().size > 0)
          p.basename(entry.path): entry,
    };
    for (final name in {..._readOrder(directory), ...files.keys}) {
      final file = files[name];
      if (file == null) continue;
      tracks.putIfAbsent(
        name,
        () => Track(
          label: _extensions.contains(p.extension(name).toLowerCase())
              ? p.basenameWithoutExtension(name)
              : name,
          file: file.uri.toString(),
        ),
      );
    }
  }
  return tracks.values.toList();
}
