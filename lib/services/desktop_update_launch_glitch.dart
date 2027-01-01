import 'dart:convert';
import 'dart:io';

Future<int> launchDesktopUpdateWindowsGlitch(
  String powershell,
  String script,
  String work,
) async {
  String literal(String value) => "'${value.replaceAll("'", "''")}'";
  final command = '& ${literal(script)} -Work ${literal(work)}';
  final encoded = base64Encode([
    for (final unit in command.codeUnits) ...[unit & 255, unit >> 8],
  ]);
  final detachedCommand =
      '\$ErrorActionPreference = \'Stop\'; '
      '(Start-Process -FilePath ${literal(powershell)} '
      "-ArgumentList '-NoProfile','-NonInteractive','-ExecutionPolicy',"
      "'Bypass','-EncodedCommand','$encoded' "
      '-WindowStyle Hidden -PassThru).Id';
  final result = await Process.run(powershell, [
    '-NoProfile',
    '-NonInteractive',
    '-ExecutionPolicy',
    'Bypass',
    '-Command',
    detachedCommand,
  ]);
  final childPid = int.tryParse(result.stdout.toString().trim());
  if (result.exitCode != 0 || childPid == null || childPid <= 0) {
    throw ProcessException(
      powershell,
      const [],
      'Update helper launch failed: ${result.stderr}',
      result.exitCode,
    );
  }
  return childPid;
}
