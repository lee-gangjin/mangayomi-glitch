import 'dart:async';
import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import 'desktop_update_launch_glitch.dart';
import 'linux_update_glitch.dart';

const desktopUpdateFeedGlitch =
    'https://github.com/lee-gangjin/mangayomi-glitch/releases/download/toonviewer-feed/latest.json';

const _allowedRedirectHosts = {
  'github.com',
  'objects.githubusercontent.com',
  'release-assets.githubusercontent.com',
};

class DesktopUpdateErrorGlitch implements Exception {
  final String code;
  const DesktopUpdateErrorGlitch(this.code);
}

class DesktopPackageGlitch {
  final Uri url;
  final int size;
  final String hash;
  final int build;

  DesktopPackageGlitch(
    Map<String, dynamic> feed,
    String version,
    String platform,
  ) : this._(
        feed,
        version,
        platform,
        (feed['packages'] as Map?)?[platform] as Map?,
      );

  DesktopPackageGlitch._(
    Map<String, dynamic> feed,
    String version,
    String platform,
    Map? package,
  ) : url = Uri.tryParse('${package?['url']}') ?? Uri(),
      size = (package?['size'] as int?) ?? 0,
      hash = '${package?['sha256']}',
      build = (feed['buildNumber'] as int?) ?? 0 {
    final origin = Uri.parse(desktopUpdateFeedGlitch);
    final isReleasePath =
        url.pathSegments.length == 6 &&
        origin.pathSegments.length >= 2 &&
        url.pathSegments[0] == origin.pathSegments[0] &&
        url.pathSegments[1] == origin.pathSegments[1] &&
        url.pathSegments[2] == 'releases' &&
        url.pathSegments[3] == 'download' &&
        url.pathSegments[4].isNotEmpty;
    if (feed['version'] != version ||
        url.scheme != 'https' ||
        url.origin != origin.origin ||
        url.userInfo.isNotEmpty ||
        url.hasQuery ||
        url.hasFragment ||
        !isReleasePath ||
        !RegExp(switch (platform) {
          'linux' =>
            '^(mangayomi-glitch|ToonViewer)-v${RegExp.escape(version)}-linux-x86_64\\.AppImage\$',
          'macos' =>
            r'^(mangayomi-glitch|ToonViewer)-[a-zA-Z0-9.\-]+-macos\.zip$',
          _ =>
            r'^(mangayomi-glitch|ToonViewer)-[a-zA-Z0-9.\-]+-windows-x64\.zip$',
        }).hasMatch(url.pathSegments.last) ||
        size <= 0 ||
        size > 1 << 30 ||
        build <= 0 ||
        !RegExp(r'^[0-9a-f]{64}$').hasMatch(hash)) {
      throw const DesktopUpdateErrorGlitch('metadata');
    }
  }
}

String desktopInstallTargetGlitch(String executable, bool mac) {
  final paths = mac ? p.posix : p.windows;
  if (!paths.isAbsolute(executable)) {
    throw const DesktopUpdateErrorGlitch('location');
  }
  if (!mac) {
    final exe = paths.basename(executable).toLowerCase();
    if (exe != 'toonviewer.exe' && exe != 'mangayomi-glitch.exe') {
      throw const DesktopUpdateErrorGlitch('location');
    }
    return paths.dirname(executable);
  }
  final target = paths.dirname(paths.dirname(paths.dirname(executable)));
  if (!target.endsWith('.app') ||
      paths.relative(executable, from: target) !=
          'Contents/MacOS/Mangayomi Glitch' ||
      target.startsWith('/Volumes/') ||
      target.contains('/AppTranslocation/')) {
    throw const DesktopUpdateErrorGlitch('location');
  }
  return target;
}

Future<Directory> createDesktopUpdateWorkGlitch(String target, bool mac) async {
  try {
    return await Directory(mac ? p.dirname(target) : target)
        .createTemp('.mangayomi-update-');
  } on FileSystemException {
    return Directory.systemTemp.createTemp('.mangayomi-update-');
  }
}

bool desktopUpdateWorkMatchesGlitch(
  String work,
  String target,
  bool mac, {
  String? temporaryDirectory,
}) {
  final paths = mac ? p.posix : p.windows;
  return paths.isAbsolute(work) &&
      paths.basename(work).startsWith('.mangayomi-update-') &&
      (paths.equals(
            paths.dirname(work),
            temporaryDirectory ?? Directory.systemTemp.path,
          ) ||
          paths.equals(paths.dirname(work), paths.dirname(target)) ||
          (!mac && paths.equals(paths.dirname(work), target)));
}

Future<void> verifyDesktopArchiveGlitch(
  String path,
  String hash,
  bool mac,
) async {
  if ((await sha256.bind(File(path).openRead()).first).toString() != hash) {
    throw const DesktopUpdateErrorGlitch('integrity');
  }
  final input = InputFileStream(path);
  try {
    final directory = ZipDirectory()..read(input);
    if (directory.fileHeaders.any(
      (entry) =>
          (entry.externalFileAttributes >> 16) & 0xf000 == 0xa000 &&
          entry.uncompressedSize > 4096,
    )) {
      throw const DesktopUpdateErrorGlitch('archive');
    }
    input.reset();
    final decoder = ZipDecoder();
    final archive = decoder.decodeStream(input);
    final names = <String>{};
    final links = <String>[];
    var total = 0;
    if (archive.isEmpty || decoder.directory.fileHeaders.length > 20000) {
      throw const DesktopUpdateErrorGlitch('archive');
    }
    for (final file in archive) {
      final name = file.name
          .replaceAll('\\', '/')
          .replaceFirst(RegExp(r'/$'), '');
      final parts = name.split('/');
      final type = file.mode & 0xf000;
      total += file.size;
      if (name.isEmpty ||
          parts.any(
            (s) =>
                s.isEmpty ||
                s == '.' ||
                s == '..' ||
                RegExp(r'[\x00-\x1f:<>"|?*]').hasMatch(s) ||
                s.endsWith('.') ||
                s.endsWith(' ') ||
                (!mac &&
                    RegExp(
                      r'^(con|prn|aux|nul|com[0-9]|lpt[0-9])(\.|$)',
                      caseSensitive: false,
                    ).hasMatch(s)),
          ) ||
          !names.add(name.toLowerCase()) ||
          total > 2 << 30 ||
          (type != 0 && type != 0x8000 && type != 0x4000 && type != 0xa000) ||
          (type == 0xa000 && !file.isSymbolicLink) ||
          (mac
              ? parts.first != 'Mangayomi Glitch.app'
              : parts.first != 'data' &&
                    (parts.length != 1 ||
                        !(name.toLowerCase().endsWith('.dll') ||
                            name.toLowerCase() == 'toonviewer.exe')))) {
        throw const DesktopUpdateErrorGlitch('archive');
      }
      if (file.isSymbolicLink) {
        final link = file.symbolicLink!;
        final resolved = p.posix.normalize(
          p.posix.join(p.posix.dirname(name), link),
        );
        if (!mac ||
            p.posix.isAbsolute(link) ||
            link.contains('\\') ||
            !resolved.startsWith('Mangayomi Glitch.app/')) {
          throw const DesktopUpdateErrorGlitch('archive');
        }
        links.add(name.toLowerCase());
      }
    }
    if (decoder.directory.fileHeaders.length != archive.length ||
        links.any((link) => names.any((name) => name.startsWith('$link/'))) ||
        !names.contains(
          mac
              ? 'mangayomi glitch.app/contents/macos/mangayomi glitch'
              : 'toonviewer.exe',
        ) ||
        !names.contains(
          mac ? 'mangayomi glitch.app/contents/info.plist' : 'data/app.so',
        )) {
      throw const DesktopUpdateErrorGlitch('archive');
    }
    for (final header in decoder.directory.fileHeaders) {
      if (header.filename != header.file?.filename ||
          header.generalPurposeBitFlag & 1 != 0) {
        throw const DesktopUpdateErrorGlitch('archive');
      }
    }
  } finally {
    await input.close();
  }
}

Future<int> startUpdateHelperGlitch(
  String work,
  Future<int> Function() start,
) async {
  final ready = File(p.join(work, 'helper-ready'));
  if (await ready.exists()) await ready.delete();
  final helper = await start();
  for (var i = 0; i < 100; i++) {
    if (await ready.exists()) return helper;
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  Process.killPid(helper);
  throw const DesktopUpdateErrorGlitch('install');
}

class DesktopUpdaterGlitch {
  final _client = HttpClient()..badCertificateCallback = (_, _, _) => false;
  Directory? _work;
  bool _cancelled = false;
  bool _running = false;
  bool handedOff = false;
  int? _helperPid;
  String? _target;
  LinuxUpdateGlitch? _linux;
  bool get canInstall => !Platform.isLinux || _linux?.canInstall == true;
  Future<String> saveLinux(String directory) => _linux!.save(directory);

  Future<HttpClientResponse> _get(Uri uri) async {
    var current = uri;
    for (var redirects = 0; redirects <= 5; redirects++) {
      final request = await _client
          .getUrl(current)
          .timeout(const Duration(seconds: 20));
      request.followRedirects = false;
      final response = await request.close().timeout(
        const Duration(seconds: 20),
      );
      if (response.statusCode == 200) {
        return response;
      }
      final location = response.headers.value(HttpHeaders.locationHeader);
      if (response.isRedirect && location != null && redirects < 5) {
        await response.drain<void>().timeout(const Duration(seconds: 20));
        final next = current.resolve(location);
        if (next.scheme != 'https' ||
            next.userInfo.isNotEmpty ||
            !_allowedRedirectHosts.contains(next.host.toLowerCase())) {
          throw const DesktopUpdateErrorGlitch('network');
        }
        current = next;
        continue;
      }
      await response.drain<void>().timeout(const Duration(seconds: 20));
      throw const DesktopUpdateErrorGlitch('network');
    }
    throw const DesktopUpdateErrorGlitch('network');
  }

  void _checkCancelled() {
    if (_cancelled) throw const DesktopUpdateErrorGlitch('cancelled');
  }

  Future<void> prepare(String version, void Function(int, int) progress) async {
    _running = true;
    try {
      if (Platform.isLinux && Abi.current() != Abi.linuxX64) {
        throw const DesktopUpdateErrorGlitch('architecture');
      }
      final response = await _get(Uri.parse(desktopUpdateFeedGlitch));
      final bytes = <int>[];
      await for (final chunk in response.timeout(const Duration(seconds: 20))) {
        bytes.addAll(chunk);
        if (bytes.length > 65536) {
          throw const DesktopUpdateErrorGlitch('metadata');
        }
      }
      final package = DesktopPackageGlitch(
        jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>,
        version,
        Platform.operatingSystem,
      );
      if (Platform.isLinux) {
        _linux = LinuxUpdateGlitch(package);
        _work = await Directory.systemTemp.createTemp('.mangayomi-update-');
      } else {
        _target = desktopInstallTargetGlitch(
          await File(Platform.resolvedExecutable).resolveSymbolicLinks(),
          Platform.isMacOS,
        );
        try {
          _work = await createDesktopUpdateWorkGlitch(
            _target!,
            Platform.isMacOS,
          );
        } on FileSystemException {
          throw const DesktopUpdateErrorGlitch('location');
        }
      }
      final work = _work!.path;
      final path = p.join(work, 'package.zip');
      final download = await _get(package.url);
      if (download.contentLength != -1 &&
          download.contentLength != package.size) {
        throw const DesktopUpdateErrorGlitch('integrity');
      }
      final file = await File(path).open(mode: FileMode.write);
      var received = 0;
      try {
        await for (final chunk in download.timeout(
          const Duration(seconds: 30),
        )) {
          _checkCancelled();
          received += chunk.length;
          if (received > package.size) {
            throw const DesktopUpdateErrorGlitch('integrity');
          }
          await file.writeFrom(chunk);
          progress(received, package.size);
        }
      } finally {
        await file.close();
      }
      if (received != package.size) {
        throw const DesktopUpdateErrorGlitch('integrity');
      }
      progress(0, 0);
      if (Platform.isLinux) {
        await _linux!.prepare(_work!, path);
        if (_linux!.canInstall) {
          await _work!.delete(recursive: true);
          _work = null;
        }
        _checkCancelled();
        return;
      }
      await Isolate.run(
        () => verifyDesktopArchiveGlitch(path, package.hash, Platform.isMacOS),
      );
      _checkCancelled();
      final script = Platform.isMacOS
          ? 'desktop_update_glitch.sh'
          : 'desktop_update_glitch.ps1';
      await File(p.join(work, script)).writeAsString(
        await rootBundle.loadString('assets/desktop_update_glitch/$script'),
      );
      await File(p.join(work, 'config.json')).writeAsString(
        jsonEncode({
          'target': _target,
          'pid': pid,
          'version': version,
          'build': package.build,
        }),
      );
      if (Platform.isMacOS) {
        await _run('/usr/bin/ditto', ['-x', '-k', path, p.join(work, 'new')]);
        final app = p.join(work, 'new', 'Mangayomi Glitch.app');
        await _run('/usr/bin/codesign', [
          '--verify',
          '--deep',
          '--strict',
          app,
        ]);
        final plist = p.join(app, 'Contents', 'Info.plist');
        for (final entry in {
          'CFBundleIdentifier': 'me.espr.mangayomi',
          'CFBundleVersion': '${package.build}',
        }.entries) {
          final result = await _run('/usr/libexec/PlistBuddy', [
            '-c',
            'Print ${entry.key}',
            plist,
          ]);
          if (result.stdout.toString().trim() != entry.value) {
            throw const DesktopUpdateErrorGlitch('integrity');
          }
        }
      } else {
        await _run(_powershell, [
          '-NoProfile',
          '-NonInteractive',
          '-ExecutionPolicy',
          'Bypass',
          '-File',
          p.join(work, script),
          '-Work',
          work,
          '-Prepare',
        ]);
      }
      _checkCancelled();
    } catch (_) {
      await _clean();
      rethrow;
    } finally {
      _running = false;
      _client.close(force: true);
    }
  }

  Future<void> install() async {
    _checkCancelled();
    if (Platform.isLinux) {
      _helperPid = await _linux!.install();
    } else {
      final work = _work!.path;
      _helperPid = await startUpdateHelperGlitch(
        work,
        () async => Platform.isMacOS
            ? (await Process.start('/bin/sh', [
                p.join(work, 'desktop_update_glitch.sh'),
                work,
                _target!,
                '$pid',
              ], mode: ProcessStartMode.detached)).pid
            : await launchDesktopUpdateWindowsGlitch(
                _powershell,
                p.join(work, 'desktop_update_glitch.ps1'),
                work,
              ),
      );
    }
    handedOff = true;
  }

  void abortInstall() {
    final helper = _helperPid;
    if (helper != null) Process.killPid(helper);
    _helperPid = null;
    handedOff = false;
  }

  Future<void> cancel() async {
    if (handedOff) return;
    _cancelled = true;
    _client.close(force: true);
    if (!_running) await _clean();
  }

  Future<void> _clean() async {
    try {
      await _linux?.clean();
      await _work?.delete(recursive: true);
    } on FileSystemException {
      _work = null;
      return;
    }
    _work = null;
  }
}

String get _powershell => p.join(
  Platform.environment['SystemRoot'] ?? r'C:\Windows',
  'System32',
  'WindowsPowerShell',
  'v1.0',
  'powershell.exe',
);

Future<ProcessResult> _run(String executable, List<String> args) async {
  final result = await Process.run(executable, args);
  if (result.exitCode != 0) throw const DesktopUpdateErrorGlitch('install');
  return result;
}

Future<void> acknowledgeDesktopUpdateGlitch() async {
  if (Platform.isLinux) {
    await acknowledgeLinuxUpdateGlitch();
    return;
  }
  if (!Platform.isMacOS && !Platform.isWindows) return;
  final work = Platform.environment['MANGAYOMI_UPDATE_WORK'];
  if (work == null) return;
  try {
    final target = desktopInstallTargetGlitch(
      await File(Platform.resolvedExecutable).resolveSymbolicLinks(),
      Platform.isMacOS,
    );
    if (!desktopUpdateWorkMatchesGlitch(work, target, Platform.isMacOS)) return;
    final config = jsonDecode(
      await File(p.join(work, 'config.json')).readAsString(),
    ) as Map;
    if (config['target'] != target) return;
    await File(p.join(work, 'app-ready')).writeAsString('$pid', flush: true);
  } catch (e) {
    stderr.writeln(
      '[DesktopUpdateGlitch] failed to write app-ready sentinel: $e',
    );
  }
}
