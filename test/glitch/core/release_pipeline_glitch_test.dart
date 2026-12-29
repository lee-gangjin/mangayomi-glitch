// ignore_for_file: depend_on_referenced_packages
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yaml/yaml.dart';

void main() {
  test('release builds and publication cannot bypass required checks', () {
    final ci = loadYaml(File('.gitlab-ci.yml').readAsStringSync()) as YamlMap;
    final tag = Platform.environment['CI_COMMIT_TAG'];
    if (tag != null && tag.isNotEmpty) {
      final spec = loadYaml(File('pubspec.yaml').readAsStringSync()) as YamlMap;
      expect(tag, 'v${(spec['version'] as String).split('+').first}');
    }
    expect(ci['default']['tags'], ['docker']);
    expect(
      ci['publish-release']['release']['description'],
      'release-notes-glitch.txt',
    );
    expect(ci['publish-release']['script'], [
      r'sh tool/release_notes_glitch.sh "$CI_COMMIT_TAG"',
    ]);
    expect(
      (ci['publish-release']['needs'] as YamlList).map((job) => job['job']),
      ['pages'],
    );
    expect(ci['testflight'], isNull);
    expect((ci['test']['script'] as YamlList).take(5), [
      r'dart run tool/prepare_test_database_glitch.dart "$CI_PROJECT_DIR/build/test-native/libisar.so"',
      'clang++ -std=c++17 -shared -fPIC -DHAVE_LIBPNG lib/ffi/image_decoder.cpp -ldl -o build/test-native/libsubsampling_scale_image_view.so',
      'clang++ -std=c++17 -pthread -DHAVE_LIBPNG tool/test_linux_image_decoder_glitch.cpp -ldl -o build/test-native/decoder-test && build/test-native/decoder-test test/glitch/modules/manga/reader/fixtures/janai_span_reference_glitch.png',
      r'export LD_LIBRARY_PATH="$CI_PROJECT_DIR/build/test-native${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"',
      r'flutter test --no-pub --concurrency=4 $(dart run tool/test_bundles_glitch.dart)',
    ]);
    expect(ci['build-android']['resource_group'], 'linux-shell-runner');
    expect(
      ci['.android-signing']['script'].single,
      contains(
        r'if [ -n "$CI_COMMIT_TAG" ]; then echo "Release signing: keystore variables not set on a tag pipeline"; exit 1; fi',
      ),
    );
    final macos = (ci['build-macos']['script'] as YamlList).toList();
    final sign = macos.indexOf(
      'sh tool/sign_macos_glitch.sh "build/macos/Build/Products/Release/Mangayomi Glitch.app"',
    );
    expect(sign, greaterThan(0));
    expect(
      macos[sign - 1],
      startsWith('python3 rust_builder/exported_symbols_glitch.py '),
    );
    expect(
      macos[sign - 2],
      'sh tool/strip_apple_glitch.sh "build/macos/Build/Products/Release/Mangayomi Glitch.app"',
    );
    expect(macos[sign - 3], contains('flutter build macos --release'));
    expect(macos[sign + 1], startsWith('ditto -c -k'));
    final signScript = File('tool/sign_macos_glitch.sh').readAsStringSync();
    expect(
      signScript,
      contains(
        r'if [ -n "${CI_COMMIT_TAG:-}" ]; then echo "macOS signing: certificate variables not set on a tag pipeline"; exit 1; fi',
      ),
    );
    expect(
      signScript,
      contains('leaf=ca2f40aaf6c1da068a753f8ebedbbe7ff2734830\n'),
    );
    expect(ci['build-linux']['extends'], '.release-rules');
    expect(ci['build-linux']['image']['name'], 'ubuntu:24.04');
    final android = ci['build-android']['variables'];
    expect(android['CARGO_BUILD_JOBS'], isNull);
    expect(android['CMAKE_BUILD_PARALLEL_LEVEL'], isNull);
    expect(android['GRADLE_OPTS'], contains('-Dorg.gradle.workers.max=4'));
    for (final name in [
      'build-android',
      'build-macos',
      'build-ios',
      'build-windows',
    ]) {
      expect(ci[name]['cache'], isNull, reason: name);
      expect(
        ci[name]['variables'].toString(),
        contains(
          name == 'build-windows'
              ? '-e .cargo -e .rustup -e .dart_tool -e build'
              : r'$CI_BUILDS_DIR/mangayomi-glitch-tools/',
        ),
        reason: name,
      );
    }
    final sync = ci['live-sync-integration'];
    expect((sync['services'] as YamlList).map((service) => service['alias']), [
      'postgres',
      'livesync',
    ]);
    expect(
      sync['services'][1]['name'],
      startsWith('registry.codeflation.com/april/mangayomi-livesync:v'),
    );
    expect(sync['variables']['FF_NETWORK_PER_BUILD'], 'true');
    expect(sync['variables']['LIVE_SYNC_URL'], 'http://livesync:8080');
    expect(sync['stage'], 'test');
    expect(sync['rules'], [
      {'when': 'manual', 'allow_failure': true},
    ]);
    expect(ci['stages'], ['test', 'build', 'deploy']);
    expect(ci['workflow']['rules'], [
      {'if': r'$CI_COMMIT_TAG'},
      {
        'if': r'$CI_PIPELINE_SOURCE == "web" || $CI_PIPELINE_SOURCE == "api" || $CI_PIPELINE_SOURCE == "trigger"',
      },
      {
        'if': r'$CI_COMMIT_BRANCH == "glitch" && $CI_COMMIT_TITLE =~ /^chore\(glitch\): release /',
      },
    ]);
    for (final name in [
      'analyze',
      'test',
      'cast-receiver-check',
      'apple-native-check',
    ]) {
      final job = ci[name] as YamlMap;
      expect(job['stage'], 'test', reason: name);
      expect(job['allow_failure'], isNot(true), reason: name);
      expect(job['rules'], isNull, reason: '$name must run automatically');
    }
    for (final name in [
      'build-android',
      'build-macos',
      'build-ios',
      'build-windows',
      'build-linux',
      'pages',
    ]) {
      final job = ci[name] as YamlMap;
      expect(job['needs'], isNull, reason: '$name must wait for prior stages');
      expect(job['allow_failure'], isNot(true), reason: name);
    }
    expect(
      ci['pages']['dependencies'],
      unorderedEquals([
        'build-android',
        'build-macos',
        'build-ios',
        'build-windows',
        'build-linux',
      ]),
    );
    for (final name in ['build-android', 'build-macos', 'build-ios']) {
      expect(
        ci[name]['script'].toString(),
        contains('.cargo-target-cache'),
        reason: name,
      );
    }
    expect(
      ci['build-windows']['script'].toString(),
      contains('CARGO_TARGET_DIR'),
    );
    expect(ci['.release-rules']['rules'].first['if'], r'$CI_COMMIT_TAG');
    expect(ci['.release-rules']['rules'].first['when'], isNull);
  });

  test(
    'release notes require an annotated tag and preserve its content',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'glitch-release-notes-',
      );
      final script = File('tool/release_notes_glitch.sh').absolute.path;
      Future<ProcessResult> git(List<String> args) =>
          Process.run('git', args, workingDirectory: directory.path);
      try {
        expect((await git(['init'])).exitCode, 0);
        await git(['config', 'user.name', 'Test']);
        await git(['config', 'user.email', 'test@example.invalid']);
        await git(['commit', '--allow-empty', '-m', 'fixture']);
        await git(['tag', 'v0']);
        final rejected = await Process.run('sh', [
          script,
          'v0',
        ], workingDirectory: directory.path);
        expect(rejected.exitCode, isNot(0));
        await git(['tag', '-a', 'empty', '-m', '']);
        expect(
          (await Process.run('sh', [
            script,
            'empty',
          ], workingDirectory: directory.path)).exitCode,
          isNot(0),
        );
        const notes =
            'Release notes\n\n- Preserve `literal` text and Korean: 번역';
        await git(['tag', '-a', 'v1', '-m', notes]);
        final result = await Process.run('sh', [
          script,
          'v1',
        ], workingDirectory: directory.path);
        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(
          File('${directory.path}/release-notes-glitch.txt')
              .readAsStringSync()
              .trim(),
          notes,
        );
      } finally {
        await directory.delete(recursive: true);
      }
    },
  );

  test('the Linux package stops when a library needs a newer glibc', () async {
    final check = File('tool/package_linux_glitch.sh')
        .readAsLinesSync()
        .singleWhere((line) => line.contains('GLIBC_2'));
    final directory = await Directory.systemTemp.createTemp('linux-glibc-');
    try {
      File('${directory.path}/app/a.so').createSync(recursive: true);
      final objdump = File('${directory.path}/bin/objdump')
        ..createSync(recursive: true);
      Process.runSync('chmod', ['+x', objdump.path]);
      Future<int> run(String version) async {
        objdump.writeAsStringSync(
          '#!/bin/sh\necho "0 DF *UND* ($version) x"\n',
        );
        final result = await Process.run(
          'sh',
          ['-euc', 'app=app\n$check\necho packaged'],
          workingDirectory: directory.path,
          environment: {
            'PATH': '${directory.path}/bin:${Platform.environment['PATH']}',
          },
        );
        expect(
          result.stdout,
          result.exitCode == 0
              ? endsWith('packaged\n')
              : isNot(contains('packaged')),
        );
        return result.exitCode;
      }

      expect(await run('GLIBC_2.39'), 0);
      expect(await run('GLIBC_2.40'), 1);
    } finally {
      await directory.delete(recursive: true);
    }
  });

  test('the Linux package brings its own input method modules', () async {
    final script = File('tool/package_linux_glitch.sh').readAsStringSync();
    final start = script.indexOf("<<'EOF'\n") + 8;
    final launcher = script.substring(start, script.indexOf('\nEOF\n', start));
    final directory = await Directory.systemTemp.createTemp('linux-ime-');
    try {
      final root = directory.resolveSymbolicLinksSync();
      final run = File('$root/AppRun')..writeAsStringSync(launcher);
      File('$root/usr/bin/mangayomi-glitch')
        ..createSync(recursive: true)
        ..writeAsStringSync(
          '#!/bin/sh\necho "\${GTK_IM_MODULE:-}|\${GTK_IM_MODULE_FILE:-}"\n',
        );
      Process.runSync('chmod', ['+x', '$root/usr/bin/mangayomi-glitch']);
      Directory('$root/run').createSync();
      Directory('$root/usr/fallback/libgtk-3.so.0').createSync(recursive: true);
      final ldconfig = File('$root/host/ldconfig')
        ..createSync(recursive: true)
        ..writeAsStringSync('#!/bin/sh\n');
      Process.runSync('chmod', ['+x', ldconfig.path]);
      Future<String> launch(Map<String, String> environment) async {
        final result = await Process.run(
          'sh',
          [run.path],
          environment: {
            'PATH': '$root/host:${Platform.environment['PATH']}',
            ...environment,
          },
          includeParentEnvironment: false,
        );
        return (result.stdout as String).trim();
      }

      final cache = '$root/run/mangayomi-glitch-immodules.cache';
      expect(
        await launch({'XDG_RUNTIME_DIR': '$root/run', 'WAYLAND_DISPLAY': 'w'}),
        'wayland|$cache',
      );
      expect(
        File(cache).readAsStringSync(),
        '"$root/usr/lib/gtk-3.0/immodules/im-wayland.so"\n'
        '"wayland" "Wayland" "gtk30" "/usr/share/locale" ""\n\n'
        '"$root/usr/lib/gtk-3.0/immodules/im-xim.so"\n'
        '"xim" "X Input Method" "gtk30" "/usr/share/locale" "ko:ja:th:zh"\n',
      );
      expect(
        await launch({
          'XDG_RUNTIME_DIR': '$root/run',
          'WAYLAND_DISPLAY': 'w',
          'GTK_IM_MODULE': 'fcitx',
        }),
        'fcitx:wayland|$cache',
      );
      expect(
        await launch({
          'XDG_RUNTIME_DIR': '$root/run',
          'WAYLAND_DISPLAY': 'w',
          'GDK_BACKEND': 'x11',
          'GTK_IM_MODULE': 'fcitx',
        }),
        'fcitx:xim|$cache',
      );
      expect(await launch({'XDG_RUNTIME_DIR': '$root/run'}), '|$cache');
      expect(
        await launch({
          'XDG_RUNTIME_DIR': '$root/run',
          'GTK_IM_MODULE_FILE': '/own',
          'GTK_IM_MODULE': 'ibus',
        }),
        'ibus|/own',
      );
      expect(await launch({'GTK_IM_MODULE': 'ibus'}), 'ibus|');
      ldconfig.writeAsStringSync(
        '#!/bin/sh\necho "libgtk-3.so.0 (libc6,x86-64) => /lib64/libgtk-3.so.0"\n',
      );
      expect(
        await launch({
          'XDG_RUNTIME_DIR': '$root/run',
          'WAYLAND_DISPLAY': 'w',
          'GTK_IM_MODULE': 'fcitx',
        }),
        'fcitx|',
      );
    } finally {
      await directory.delete(recursive: true);
    }
  });
}
