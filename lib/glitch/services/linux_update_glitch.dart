import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import 'desktop_update_glitch.dart';

Future<void> verifyLinuxAppImageGlitch(String path, String hash) async {
  final file = File(path);
  if ((await sha256.bind(file.openRead()).first).toString() != hash) {
    throw const DesktopUpdateErrorGlitch('integrity');
  }
  final input = await file.open();
  try {
    final header = await input.read(20);
    if (header.length != 20 ||
        header[0] != 0x7f ||
        header[1] != 0x45 ||
        header[2] != 0x4c ||
        header[3] != 0x46 ||
        header[4] != 2 ||
        header[5] != 1 ||
        header[8] != 0x41 ||
        header[9] != 0x49 ||
        header[10] != 2 ||
        header[18] != 62 ||
        header[19] != 0) {
      throw const DesktopUpdateErrorGlitch('archive');
    }
  } finally {
    await input.close();
  }
}

Map<String, String> linuxUpdateEnvironmentGlitch(Map<String, String> source) {
  final environment = Map<String, String>.from(source);
  final appDir = environment['APPDIR'];
  if (appDir != null && appDir.isNotEmpty) {
    for (final key in environment.keys.toList()) {
      if (environment[key]!.contains(appDir)) environment.remove(key);
    }
  }
  for (final key in [
    'APPIMAGE',
    'APPDIR',
    'ARGV0',
    'OWD',
    'LD_PRELOAD',
    'MANGAYOMI_UPDATE_WORK',
  ]) {
    environment.remove(key);
  }
  for (final key in [
    'LD_LIBRARY_PATH',
    'GTK_IM_MODULE',
    'GTK_IM_MODULE_FILE',
    'GIO_LAUNCH_DESKTOP',
  ]) {
    final host = environment['GLITCH_HOST_$key'];
    host == null ? environment.remove(key) : environment[key] = host;
  }
  if (p.basename(appDir ?? '').startsWith('appimage_extracted_')) {
    environment['APPIMAGE_EXTRACT_AND_RUN'] = '1';
  }
  environment['PATH'] = '/usr/bin:/bin';
  return environment;
}

Future<String?> _linkGlitch(String path) async {
  try {
    return await Link(path).target();
  } on FileSystemException {
    return null;
  }
}

Future<String?> linuxAppImageTargetGlitch({
  String proc = '/proc',
  Map<String, String>? environment,
}) async {
  try {
    final source = environment ?? Platform.environment;
    final target = source['APPIMAGE'];
    final appDir = source['APPDIR'];
    if (target == null ||
        appDir == null ||
        !p.isAbsolute(target) ||
        !target.endsWith('.AppImage') ||
        await File(target).resolveSymbolicLinks() != target ||
        await File('$proc/self/exe').resolveSymbolicLinks() !=
            '$appDir/usr/bin/mangayomi-glitch') {
      return null;
    }
    final status = await File('$proc/self/status').readAsLines();
    final parent = status
        .firstWhere((line) => line.startsWith('PPid:'))
        .split(':')
        .last
        .trim();
    if (await _linkGlitch('$proc/$parent/exe') == target) return target;
    if (await _linkGlitch('$proc/self/fd/1023') != appDir) return null;
    final pipes = {
      await for (final fd in Directory('$proc/self/fd').list())
        if (await _linkGlitch(fd.path) case final link?
            when link.startsWith('pipe:'))
          link,
    };
    await for (final process in Directory(proc).list()) {
      if (!RegExp(r'^\d+$').hasMatch(p.basename(process.path)) ||
          await _linkGlitch('${process.path}/exe') != target) {
        continue;
      }
      try {
        await for (final fd in Directory('${process.path}/fd').list()) {
          if (pipes.contains(await _linkGlitch(fd.path))) return target;
        }
      } on FileSystemException {
        continue;
      }
    }
  } on FileSystemException {
    return null;
  }
  return null;
}

class LinuxUpdateGlitch {
  final DesktopPackageGlitch package;
  LinuxUpdateGlitch(this.package);
  Directory? _stage;
  String? _download;
  String? _target;
  String? _originalHash;
  String? _identity;
  bool get canInstall => _stage != null;

  Future<void> prepare(Directory work, String download) async {
    await verifyLinuxAppImageGlitch(download, package.hash);
    _download = download;
    try {
      final target = await linuxAppImageTargetGlitch();
      if (target == null) return;
      final script = await rootBundle.loadString(
        'assets/desktop_update_glitch/linux_update_glitch.sh',
      );
      final check = File(p.join(work.path, 'linux_update_glitch.sh'));
      await check.writeAsString(script, flush: true);
      final result = await Process.run(
        '/bin/sh',
        [check.path, 'check', target],
        environment: linuxUpdateEnvironmentGlitch(Platform.environment),
        includeParentEnvironment: false,
      );
      if (result.exitCode != 0) return;
      _identity = result.stdout.toString().trim();
      _originalHash = (await sha256.bind(File(target).openRead()).first)
          .toString();
      _stage = await Directory(p.dirname(target))
          .createTemp('.mangayomi-update-');
      _target = target;
      await File(p.join(_stage!.path, 'linux_update_glitch.sh'))
          .writeAsString(script);
      await File(download).copy(p.join(_stage!.path, 'package.AppImage'));
      await File(p.join(_stage!.path, 'config.json')).writeAsString(
        jsonEncode({'target': target, 'sha256': package.hash}),
        flush: true,
      );
      _download = p.join(_stage!.path, 'package.AppImage');
    } on FileSystemException {
      await clean();
    }
  }

  Future<int> install() async {
    final stage = _stage;
    if (stage == null) throw const DesktopUpdateErrorGlitch('location');
    return startUpdateHelperGlitch(
      stage.path,
      () async => (await Process.start(
        '/bin/sh',
        [
          p.join(stage.path, 'linux_update_glitch.sh'),
          'install',
          stage.path,
          _target!,
          '$pid',
          _identity!,
          _originalHash!,
          package.hash,
        ],
        environment: linuxUpdateEnvironmentGlitch(Platform.environment),
        includeParentEnvironment: false,
        mode: ProcessStartMode.detached,
      )).pid,
    );
  }

  Future<String> save(String directory) async {
    final download = _download;
    if (download == null) throw const DesktopUpdateErrorGlitch('integrity');
    final folder = await Directory(directory).createTemp('mangayomi-update-');
    final output = p.join(folder.path, package.url.pathSegments.single);
    try {
      await File(download).copy(output);
      await verifyLinuxAppImageGlitch(output, package.hash);
      final result = await Process.run(
        '/bin/chmod',
        ['700', output],
        environment: linuxUpdateEnvironmentGlitch(Platform.environment),
        includeParentEnvironment: false,
      );
      if (result.exitCode != 0) {
        throw const DesktopUpdateErrorGlitch('location');
      }
      return output;
    } catch (_) {
      await folder.delete(recursive: true);
      rethrow;
    }
  }

  Future<void> clean() async {
    final stage = _stage;
    _stage = null;
    if (stage != null) await stage.delete(recursive: true);
  }
}

Future<void> acknowledgeLinuxUpdateGlitch() async {
  final work = Platform.environment['MANGAYOMI_UPDATE_WORK'];
  if (work == null) return;
  try {
    final target = await linuxAppImageTargetGlitch();
    if (target == null ||
        !p.isAbsolute(work) ||
        p.dirname(work) != p.dirname(target) ||
        !p.basename(work).startsWith('.mangayomi-update-') ||
        await Directory(work).resolveSymbolicLinks() != work) {
      return;
    }
    final config = jsonDecode(
      await File(p.join(work, 'config.json')).readAsString(),
    ) as Map;
    if (config['target'] != target) return;
    await verifyLinuxAppImageGlitch(target, config['sha256'] as String);
    await File(p.join(work, 'app-ready')).writeAsString('$pid', flush: true);
  } catch (_) {}
}
