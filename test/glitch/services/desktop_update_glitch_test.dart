import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/desktop_update_glitch.dart';

void main() {
  test('desktop metadata accepts only the expected verified public package', () {
    Map<String, dynamic> feed({String? url}) => {
      'version': '0.9.9-glitch.36',
      'buildNumber': 12736,
      'packages': {
        'macos': {
          'url':
              url ??
              'https://github.com/lee-gangjin/mangayomi-glitch/releases/download/v0.9.9-glitch.36/ToonViewer-v0.9.9-glitch.36-macos.zip',
          'size': 100,
          'sha256': 'a' * 64,
        },
      },
    };
    expect(DesktopPackageGlitch(feed(), '0.9.9-glitch.36', 'macos').size, 100);
    expect(
      DesktopPackageGlitch(
        feed(
          url:
              'https://github.com/lee-gangjin/mangayomi-glitch/releases/download/v0.9.9-glitch.36/mangayomi-glitch-v0.9.9-glitch.36-macos.zip',
        ),
        '0.9.9-glitch.36',
        'macos',
      ).size,
      100,
    );
    for (final field in {
      'url': [
        'http://github.com/lee-gangjin/mangayomi-glitch/releases/download/v1/ToonViewer-v1-macos.zip',
        'https://evil.example/lee-gangjin/mangayomi-glitch/releases/download/v1/ToonViewer-v1-macos.zip',
        'https://github.com/other/repo/releases/download/v1/ToonViewer-v1-macos.zip',
        'https://github.com/lee-gangjin/mangayomi-glitch/releases/download/v1/ToonViewer-v1-macos.zip?x=1',
        'https://github.com/lee-gangjin/mangayomi-glitch/releases/download/v1/ToonViewer-v1-windows-x64.zip',
      ],
      'size': [0, -1, 2 << 30],
      'sha256': ['invalid', ''],
    }.entries) {
      for (final bad in field.value) {
        final data = feed();
        (data['packages']['macos'] as Map)[field.key] = bad;
        expect(
          () => DesktopPackageGlitch(data, '0.9.9-glitch.36', 'macos'),
          throwsA(isA<DesktopUpdateErrorGlitch>()),
        );
      }
    }
    expect(
      () => DesktopPackageGlitch(feed(), '0.9.9-glitch.35', 'macos'),
      throwsA(isA<DesktopUpdateErrorGlitch>()),
    );
    expect(
      () => DesktopPackageGlitch(
        {'version': 'old', 'assets': []},
        'old',
        'macos',
      ),
      throwsA(anything),
    );
  });

  test('install target excludes translocated and disk image apps', () {
    expect(
      desktopInstallTargetGlitch(
        '/Applications/Mangayomi Glitch.app/Contents/MacOS/Mangayomi Glitch',
        true,
      ),
      '/Applications/Mangayomi Glitch.app',
    );
    expect(
      desktopInstallTargetGlitch(
        r'C:\Apps\ToonViewer\ToonViewer.exe',
        false,
      ),
      r'C:\Apps\ToonViewer',
    );
    for (final path in [
      '/Volumes/test/Mangayomi Glitch.app/Contents/MacOS/Mangayomi Glitch',
      '/private/tmp/AppTranslocation/test/Mangayomi Glitch.app/Contents/MacOS/Mangayomi Glitch',
      '/tmp/test',
      'relative.exe',
    ]) {
      expect(
        () => desktopInstallTargetGlitch(path, true),
        throwsA(isA<DesktopUpdateErrorGlitch>()),
      );
    }
  });

  test('Windows update work stays in the writable app folder', () async {
    final root = await Directory.systemTemp.createTemp('glitch-permissions-');
    final app = await Directory('${root.path}/app').create();
    addTearDown(() async {
      await Process.run('chmod', ['755', root.path]);
      await root.delete(recursive: true);
    });
    expect((await Process.run('chmod', ['555', root.path])).exitCode, 0);
    try {
      await root.createTemp('old-updater-');
      markTestSkipped('This user can bypass directory write permissions.');
      return;
    } on FileSystemException {
      final work = await createDesktopUpdateWorkGlitch(app.path, false);
      expect(work.parent.path, app.path);
      expect(await work.exists(), true);
    }
  }, skip: Platform.isWindows);

  test(
    'startup acknowledgement accepts new and previous Windows work paths',
    () {
      const target = r'C:\Apps\Mangayomi';
      for (final work in [
        r'C:\Apps\Mangayomi\.mangayomi-update-new',
        r'C:\Apps\.mangayomi-update-previous',
      ]) {
        expect(desktopUpdateWorkMatchesGlitch(work, target, false), true);
      }
      for (final work in [
        r'C:\Other\.mangayomi-update-other',
        r'C:\Apps\Mangayomi\unrelated',
        r'.mangayomi-update-relative',
      ]) {
        expect(desktopUpdateWorkMatchesGlitch(work, target, false), false);
      }
      expect(
        desktopUpdateWorkMatchesGlitch(
          '/Applications/.mangayomi-update-mac',
          '/Applications/Mangayomi Glitch.app',
          true,
        ),
        true,
      );
      expect(
        desktopUpdateWorkMatchesGlitch(
          '/Applications/Mangayomi Glitch.app/.mangayomi-update-mac',
          '/Applications/Mangayomi Glitch.app',
          true,
        ),
        false,
      );
    },
  );

  test(
    'protected installation stages in the user temporary directory',
    () async {
      final root = await Directory.systemTemp.createTemp('glitch-readonly-');
      addTearDown(() async {
        await Process.run('chmod', ['755', root.path]);
        await root.delete(recursive: true);
      });
      await Process.run('chmod', ['555', root.path]);
      final work = await createDesktopUpdateWorkGlitch(root.path, false);
      addTearDown(() => work.delete(recursive: true));
      if (work.parent.path == root.path) {
        markTestSkipped('This user bypasses directory write permissions.');
        return;
      }
      expect(work.parent.path, Directory.systemTemp.path);
      expect(
        desktopUpdateWorkMatchesGlitch(work.path, root.path, false),
        isTrue,
      );
    },
    skip: Platform.isWindows,
  );

  test('temporary work acknowledgement rejects unrelated directories', () {
    expect(
      desktopUpdateWorkMatchesGlitch(
        r'C:\Users\user\Temp\.mangayomi-update-test',
        r'C:\Program Files\Mangayomi',
        false,
        temporaryDirectory: r'C:\Users\user\Temp',
      ),
      isTrue,
    );
    expect(
      desktopUpdateWorkMatchesGlitch(
        r'C:\Other\.mangayomi-update-test',
        r'C:\Program Files\Mangayomi',
        false,
        temporaryDirectory: r'C:\Users\user\Temp',
      ),
      isFalse,
    );
  });

  test('archive checks integrity, traversal, duplicate names, symlinks and package layout', () async {
    final dir = await Directory.systemTemp.createTemp('glitch-archive-test-');
    addTearDown(() => dir.delete(recursive: true));
    Future<void> check(
      String? entry, {
      bool invalid = true,
      bool wrongHash = false,
    }) async {
      final archive = Archive()
        ..add(ArchiveFile.string('ToonViewer.exe', 'MZ'))
        ..add(ArchiveFile.string(r'data\app.so', 'data'));
      if (entry != null) archive.add(ArchiveFile.string(entry, 'x'));
      final bytes = ZipEncoder().encode(archive);
      final file = await File('${dir.path}/package.zip').writeAsBytes(bytes);
      final result = verifyDesktopArchiveGlitch(
        file.path,
        wrongHash ? '0' * 64 : sha256.convert(bytes).toString(),
        false,
      );
      if (invalid) {
        await expectLater(result, throwsA(isA<DesktopUpdateErrorGlitch>()));
      } else {
        await result;
      }
    }

    await check(null, invalid: false);
    for (final path in [
      '../outside.dll',
      '/outside.dll',
      r'data\..\outside.dll',
      'data/CON.txt',
      'data/a:stream',
      'data/app.so',
      'TOONVIEWER.EXE',
      'personal.txt',
      'data/space /file',
    ]) {
      await check(path);
    }
    await check(null, wrongHash: true);
    final mac = Archive()
      ..add(
        ArchiveFile.string(
          'Mangayomi Glitch.app/Contents/MacOS/Mangayomi Glitch',
          'app',
        ),
      )
      ..add(
        ArchiveFile.string('Mangayomi Glitch.app/Contents/Info.plist', 'plist'),
      )
      ..add(
        (ArchiveFile.string(
          'Mangayomi Glitch.app/Contents/link',
          '../../../../escape',
        )..mode = 0xa1ff),
      );
    final bytes = ZipEncoder().encode(mac);
    final file = await File('${dir.path}/mac.zip').writeAsBytes(bytes);
    await expectLater(
      verifyDesktopArchiveGlitch(
        file.path,
        sha256.convert(bytes).toString(),
        true,
      ),
      throwsA(isA<DesktopUpdateErrorGlitch>()),
    );
  });

  test('current release desktop archives pass preflight when supplied', () async {
    final directory = Platform.environment['GLITCH_UPDATE_PACKAGE_TEST_DIR'];
    if (directory == null) return;
    for (final mac in [true, false]) {
      final path =
          '$directory/mangayomi-glitch-v0.9.9-glitch.35-${mac ? 'macos' : 'windows-x64'}.zip';
      final hash = (await sha256.bind(File(path).openRead()).first).toString();
      await verifyDesktopArchiveGlitch(path, hash, mac);
    }
  });
}
