import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/desktop_update_glitch.dart';
import 'package:mangayomi/glitch/services/linux_update_glitch.dart';

void main() {
  test('Linux metadata requires exact version, architecture, origin and hash', () {
    Map<String, dynamic> feed() => {
      'version': '0.9.674',
      'buildNumber': 13426,
      'packages': {
        'linux': <String, dynamic>{
          'url': 'https://github.com/lee-gangjin/mangayomi-glitch/releases/download/v0.9.674/mangayomi-glitch-v0.9.674-linux-x86_64.AppImage',
          'size': 100,
          'sha256': 'a' * 64,
        },
      },
    };
    expect(DesktopPackageGlitch(feed(), '0.9.674', 'linux').size, 100);
    for (final entry in {
      'url': [
        'https://evil.example/lee-gangjin/mangayomi-glitch/releases/download/v0.9.674/mangayomi-glitch-v0.9.674-linux-x86_64.AppImage',
        'https://github.com/other/repo/releases/download/v0.9.674/mangayomi-glitch-v0.9.674-linux-x86_64.AppImage',
        'https://github.com/lee-gangjin/mangayomi-glitch/releases/download/v0.9.674/mangayomi-glitch-v0.9.673-linux-x86_64.AppImage',
        'https://github.com/lee-gangjin/mangayomi-glitch/releases/download/v0.9.674/mangayomi-glitch-v0.9.674-linux-arm64.AppImage',
        'https://github.com/lee-gangjin/mangayomi-glitch/releases/download/v0.9.674/mangayomi-glitch-v0.9.674-linux-x86_64.AppImage?x=1',
      ],
      'sha256': ['', null, 'bad'],
      'size': [0, -1, 2 << 30],
    }.entries) {
      for (final value in entry.value) {
        final data = feed();
        data['packages']['linux'][entry.key] = value;
        expect(
          () => DesktopPackageGlitch(data, '0.9.674', 'linux'),
          throwsA(isA<DesktopUpdateErrorGlitch>()),
        );
      }
    }
    expect(
      () => DesktopPackageGlitch({'version': '0.9.673'}, '0.9.673', 'linux'),
      throwsA(isA<DesktopUpdateErrorGlitch>()),
    );
  });

  test(
    'AppImage hash and ELF architecture are checked without executing it',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'linux-update-test-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/test.AppImage');
      final bytes = List<int>.filled(64, 0);
      bytes.setRange(0, 6, [0x7f, 0x45, 0x4c, 0x46, 2, 1]);
      bytes.setRange(8, 11, [0x41, 0x49, 2]);
      bytes[18] = 62;
      await file.writeAsBytes(bytes);
      await verifyLinuxAppImageGlitch(
        file.path,
        sha256.convert(bytes).toString(),
      );
      final updater = LinuxUpdateGlitch(
        DesktopPackageGlitch(
          {
            'version': '0.9.674',
            'buildNumber': 13426,
            'packages': {
              'linux': {
                'url': 'https://github.com/lee-gangjin/mangayomi-glitch/releases/download/v0.9.674/mangayomi-glitch-v0.9.674-linux-x86_64.AppImage',
                'size': bytes.length,
                'sha256': sha256.convert(bytes).toString(),
              },
            },
          },
          '0.9.674',
          'linux',
        ),
      );
      await updater.prepare(directory, file.path);
      expect(updater.canInstall, isFalse);
      final saved = File(await updater.save(directory.path));
      expect(await saved.readAsBytes(), bytes);
      expect((await saved.stat()).mode & 0x1ff, 0x1c0);
      await file.writeAsString('corrupted');
      final before = await directory.list().length;
      await expectLater(
        updater.save(directory.path),
        throwsA(isA<DesktopUpdateErrorGlitch>()),
      );
      expect(await directory.list().length, before);
      expect(await saved.readAsBytes(), bytes);
      await file.writeAsBytes(bytes);
      await expectLater(
        verifyLinuxAppImageGlitch(file.path, '0' * 64),
        throwsA(isA<DesktopUpdateErrorGlitch>()),
      );
      bytes[18] = 183;
      await file.writeAsBytes(bytes);
      await expectLater(
        verifyLinuxAppImageGlitch(file.path, sha256.convert(bytes).toString()),
        throwsA(isA<DesktopUpdateErrorGlitch>()),
      );
    },
  );

  test('restart drops old mounted libraries and preserves user data paths', () {
    final environment = linuxUpdateEnvironmentGlitch({
      'APPDIR': '/tmp/.mount_old',
      'APPIMAGE': '/home/user/app.AppImage',
      'LD_LIBRARY_PATH': '/tmp/.mount_old/usr/lib',
      'GIO_EXTRA_MODULES': '/tmp/.mount_old/gio',
      'LD_PRELOAD': '/evil.so',
      'HOME': '/home/user',
      'XDG_CONFIG_HOME': '/home/user/app.AppImage.config',
      'WAYLAND_DISPLAY': 'wayland-0',
      'DISPLAY': ':0',
      'XDG_RUNTIME_DIR': '/run/user/1000',
      'GTK_IM_MODULE_FILE': '/run/user/1000/mangayomi-glitch-immodules.cache',
    });
    expect(environment.keys, isNot(contains('APPDIR')));
    expect(environment.keys, isNot(contains('GIO_EXTRA_MODULES')));
    expect(environment.keys, isNot(contains('LD_LIBRARY_PATH')));
    expect(environment.keys, isNot(contains('GTK_IM_MODULE_FILE')));
    expect(environment['HOME'], '/home/user');
    expect(environment['XDG_CONFIG_HOME'], '/home/user/app.AppImage.config');
    expect(environment['WAYLAND_DISPLAY'], 'wayland-0');
  });

  test('an extracted AppImage restarts extracted, a mounted one does not', () {
    const key = 'APPIMAGE_EXTRACT_AND_RUN';
    expect(
      linuxUpdateEnvironmentGlitch({
        'APPDIR': '/tmp/appimage_extracted_0123456789abcdef',
      })[key],
      '1',
    );
    expect(
      linuxUpdateEnvironmentGlitch({'APPDIR': '/tmp/.mount_MangayAbCdEf'}).keys,
      isNot(contains(key)),
    );
  });

  test('restart gives back the host environment the AppImage changed', () {
    final environment = linuxUpdateEnvironmentGlitch({
      'APPDIR': '/tmp/.mount_old',
      'LD_LIBRARY_PATH': '/tmp/.mount_old/usr/lib:/host/lib',
      'GTK_IM_MODULE': 'fcitx:wayland',
      'GTK_IM_MODULE_FILE': '/run/user/1000/mangayomi-glitch-immodules.cache',
      'GIO_LAUNCH_DESKTOP': '/tmp/.mount_old/usr/libexec/host-launch-glitch.sh',
      'GLITCH_HOST_ENVIRONMENT': '1',
      'GLITCH_HOST_PATH': '/home/user/bin:/usr/bin',
      'GLITCH_HOST_LD_LIBRARY_PATH': '/host/lib',
      'GLITCH_HOST_GTK_IM_MODULE': 'fcitx',
      'GLITCH_HOST_GTK_IM_MODULE_FILE': '',
    });
    expect(environment['GTK_IM_MODULE'], 'fcitx');
    expect(environment['LD_LIBRARY_PATH'], '/host/lib');
    expect(environment['GLITCH_HOST_PATH'], '/home/user/bin:/usr/bin');
    expect(environment['GTK_IM_MODULE_FILE'], '');
    expect(environment.keys, isNot(contains('GIO_LAUNCH_DESKTOP')));
  });

  test(
    'AppImage path must belong to the running mount, not another image',
    () async {
      final directory = await Directory.systemTemp.createTemp('linux-origin-');
      addTearDown(() => directory.delete(recursive: true));
      final root = await directory.resolveSymbolicLinks();
      final target = '$root/app.AppImage';
      final appDir = '$root/mount';
      final proc = '$root/proc';
      await File(target).writeAsString('image');
      await Directory('$appDir/usr/bin').create(recursive: true);
      await File('$appDir/usr/bin/mangayomi-glitch').writeAsString('app');
      await Directory('$proc/self/fd').create(recursive: true);
      await Directory('$proc/1').create();
      await Directory('$proc/2/fd').create(recursive: true);
      await Link('$proc/self/exe').create('$appDir/usr/bin/mangayomi-glitch');
      await Link('$proc/self/fd/1023').create(appDir);
      await Link('$proc/self/fd/3').create('pipe:[100]');
      await Directory('$proc/3/fd').create(recursive: true);
      await Link('$proc/3/exe').create('$root/other.AppImage');
      await Link('$proc/3/fd/4').create('pipe:[100]');
      await Link('$proc/2/exe').create(target);
      await Link('$proc/2/fd/4').create(target);
      await Link('$proc/2/fd/5').create('/dev/fuse');
      await Link('$proc/2/fd/6').create('pipe:[999]');
      await File('$proc/self/status').writeAsString('PPid:\t1\n');
      final environment = {'APPIMAGE': target, 'APPDIR': appDir};
      expect(
        await linuxAppImageTargetGlitch(proc: proc, environment: environment),
        isNull,
      );
      await Link('$proc/2/fd/6').update('pipe:[100]');
      expect(
        await linuxAppImageTargetGlitch(proc: proc, environment: environment),
        target,
      );
      await Link('$proc/self/fd/1023').delete();
      expect(
        await linuxAppImageTargetGlitch(proc: proc, environment: environment),
        isNull,
      );
      await Link('$proc/1/exe').create(target);
      expect(
        await linuxAppImageTargetGlitch(proc: proc, environment: environment),
        target,
      );
    },
  );
}
