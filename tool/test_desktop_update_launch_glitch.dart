import 'dart:convert';
import 'dart:io';

// ignore: avoid_relative_lib_imports
import '../lib/services/desktop_update_launch_glitch.dart';

Future<void> main(List<String> args) async {
  if (!Platform.isWindows) throw StateError('Windows is required');
  final powershell =
      '${Platform.environment['SystemRoot']}\\System32\\WindowsPowerShell\\v1.0\\powershell.exe';
  if (args.isNotEmpty) {
    final helperPid = await launchDesktopUpdateWindowsGlitch(
      powershell,
      '${args.single}\\helper.ps1',
      args.single,
    );
    stdout.writeln(helperPid);
    return;
  }
  for (final name in ['mangayomi-glitch-v0.9.9-', "glitch 한글 ' "]) {
    final root = await Directory.systemTemp.createTemp(name);
    int? helperPid;
    try {
      await File('${root.path}\\helper.ps1').writeAsString(r'''
param([string]$Work)
$ErrorActionPreference = 'Stop'
[IO.File]::WriteAllText((Join-Path $Work 'helper-ready'), 'ready')
Start-Sleep -Seconds 2
[IO.File]::WriteAllText((Join-Path $Work 'survived'), 'ready')
Start-Sleep -Seconds 30
''');
      final parent = await Process.run(
        Platform.resolvedExecutable,
        [Platform.script.toFilePath(), root.path],
        stdoutEncoding: utf8,
        stderrEncoding: const Utf8Codec(allowMalformed: true),
      );
      helperPid = int.tryParse(parent.stdout.toString().trim());
      if (parent.exitCode != 0 || helperPid == null) {
        throw StateError('Launcher failed: ${parent.stdout} ${parent.stderr}');
      }
      final ready = File('${root.path}\\survived');
      final watch = Stopwatch()..start();
      while (!await ready.exists() &&
          watch.elapsed < const Duration(seconds: 10)) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      if (!await ready.exists()) {
        throw StateError('Helper did not survive parent');
      }
      stdout.writeln('PASS: helper survives Dart parent exit; path=$name');
    } finally {
      if (helperPid != null) Process.killPid(helperPid);
      await root.delete(recursive: true);
    }
  }
}
