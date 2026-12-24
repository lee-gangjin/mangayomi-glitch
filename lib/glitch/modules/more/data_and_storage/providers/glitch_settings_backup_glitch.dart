import 'dart:convert';
import 'dart:io';

import 'package:mangayomi/glitch/services/atomic_json_glitch.dart';
import 'package:flutter/services.dart' show RootIsolateToken;

import 'package:path_provider/path_provider.dart';

const glitchBackupFilesGlitch = [
  'glitch_manga_upscale',
  'glitch_download_upscale',
  'glitch_upscale_label',
  'glitch_upscale_downloadLabel',
  'glitch_upscale_queue',
  'glitch_upscale_prefetch',
  'glitch_translate_prefetch',
  'glitch_upscale_limit.json',
  'glitch_fit_resize',
  'glitch_back_dead_zone',
  'glitch_page_curl',
  'glitch_skip_chapter_page',
  'glitch_unfolded_reader_margin',
  'glitch_ocr_compute_units',
  'glitch_ocr_decode_units',
  'glitch_tts_engine',
  'glitch_seek_hide',
  'glitch_menu_always',
  'glitch_duo_reader_rail',
  'glitch_adaptive_ground',
  'glitch_grid_extent',
  'glitch_neural_engine',
  'glitch_download_translate',
  'glitch_ocr_preload',
  'glitch_system_bars.json',
  'glitch_player_input.json',
  'glitch_page_turn.json',
  'glitch_remote_upscale.json',
  'glitch_cast_assistant',
  'glitch_page_translate',
  'glitch_ai_api.json',
  'glitch_reader_keys.json',
  'glitch_novel_defaults.json',
  'glitch_extension_reading.json',
  'glitch_extension_manga_upscale.json',
  'glitch_extension_video_upscale.json',
  'glitch_library_update.json',
  'glitch_detail_visibility.json',
  'glitch_chapter_number_notice.json',
  'glitch_browse_layout.json',
  'glitch_network.json',
  'glitch_download_ahead_novel',
  'glitch_download_ahead_anime',
  'glitch_download_assistant',
  'glitch_frame_interpolation_mode',
  'glitch_video_upscale_mode',
  'glitch_video_overlay',
  'glitch_live_sync_settings.json',
  'glitch_exit_nodes.json',
  'glitch_source_exit.json',
];

const glitchBackupOverridesDirGlitch = 'glitch_manga_upscale_overrides';
const _overrideDirs = [
  glitchBackupOverridesDirGlitch,
  'glitch_page_translate_overrides',
];
int _maxFileBytes(String name) =>
    name == 'glitch_browse_layout.json' ? 262144 : 65536;
final _overrideName = RegExp(r'^\d+$');

Future<Map<String, String>> backupGlitchSettingsGlitch([
  Future<Directory> Function() directory = getApplicationSupportDirectory,
]) async {
  if (identical(directory, getApplicationSupportDirectory) &&
      RootIsolateToken.instance == null) {
    return const {};
  }
  final Directory root;
  try {
    root = await directory();
  } catch (_) {
    return const {};
  }
  final result = <String, String>{};
  Future<void> read(String name) async {
    final file = File('${root.path}/$name');
    if (!await file.exists() || await file.length() > _maxFileBytes(name)) {
      return;
    }
    try {
      result[name] = await file.readAsString();
      // ignore: empty_catches
    } on FileSystemException {}
  }

  for (final name in glitchBackupFilesGlitch) {
    await read(name);
  }
  for (final dir in _overrideDirs) {
    final overrides = Directory('${root.path}/$dir');
    if (await overrides.exists()) {
      await for (final entry in overrides.list()) {
        final name = entry.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
        if (entry is File && _overrideName.hasMatch(name)) {
          await read('$dir/$name');
        }
      }
    }
  }
  return result;
}

bool _allowed(String name) =>
    glitchBackupFilesGlitch.contains(name) ||
    _overrideDirs.any(
      (dir) =>
          name.startsWith('$dir/') &&
          _overrideName.hasMatch(name.substring(dir.length + 1)),
    );

Future<List<String>> writeGlitchSettingsBackupGlitch(
  Map<String, dynamic> backup, [
  Future<Directory> Function() directory = getApplicationSupportDirectory,
]) async {
  final section = backup['glitch'];
  if (section is! Map || section.isEmpty) return const [];
  final Directory root;
  try {
    root = await directory();
  } catch (_) {
    return const [];
  }
  final written = <String>[];
  for (final entry in section.entries) {
    final name = entry.key, content = entry.value;
    if (name is! String ||
        content is! String ||
        !_allowed(name) ||
        utf8.encode(content).length > _maxFileBytes(name)) {
      continue;
    }
    await writeTextFileGlitch(File('${root.path}/$name'), content);
    written.add(name);
  }
  return written;
}
