import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/modules/more/data_and_storage/providers/glitch_settings_backup_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';

const _url = 'http://10.0.0.2:8787';
const _token = 'assistant-token-TTTT';
const _legacy = '{"enabled":true,"url":"$_url","token":"$_token","mode":5}';

void main() {
  late Directory dir;
  late File file;
  late Map<String, String> secure;
  var writes = 0;
  var failWrite = false, failRead = false;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('glitch-assistant-token-');
    file = File('${dir.path}/glitch_remote_upscale.json');
    secure = {};
    writes = 0;
    failWrite = failRead = false;
    RemoteUpscaleConfigStoreGlitch.reset();
    RemoteUpscaleConfigStoreGlitch.fileProvider = () async => file;
    RemoteUpscaleConfigStoreGlitch.readToken = () async {
      if (failRead) throw PlatformException(code: 'locked');
      return secure[RemoteUpscaleConfigStoreGlitch.tokenKey];
    };
    RemoteUpscaleConfigStoreGlitch.writeToken = (value) async {
      if (failWrite) throw PlatformException(code: 'locked');
      writes++;
      value == null
          ? secure.remove(RemoteUpscaleConfigStoreGlitch.tokenKey)
          : secure[RemoteUpscaleConfigStoreGlitch.tokenKey] = value;
    };
  });
  tearDown(() {
    RemoteUpscaleConfigStoreGlitch.reset();
    dir.deleteSync(recursive: true);
  });

  Future<Map<String, dynamic>> fileJson() async =>
      jsonDecode(await file.readAsString()) as Map<String, dynamic>;

  test(
    'file write failure cannot pair a new token with a stale address',
    () async {
      await RemoteUpscaleConfigStoreGlitch.write(
        const RemoteUpscaleConfigGlitch(url: _url, token: _token),
      );
      RemoteUpscaleConfigStoreGlitch.fileProvider = () async => File(dir.path);
      await expectLater(
        RemoteUpscaleConfigStoreGlitch.write(
          const RemoteUpscaleConfigGlitch(
            url: 'https://new.example',
            token: 'next',
          ),
        ),
        throwsA(isA<FileSystemException>()),
      );
      RemoteUpscaleConfigStoreGlitch.reset();
      RemoteUpscaleConfigStoreGlitch.fileProvider = () async => file;
      final saved = await RemoteUpscaleConfigStoreGlitch.read();
      expect((saved.url, saved.token), ('https://new.example', 'next'));
    },
  );

  test(
    'a legacy file token moves to secure storage and leaves the file',
    () async {
      await file.writeAsString(_legacy);
      final config = await RemoteUpscaleConfigStoreGlitch.read();
      expect((config.url, config.token, config.mode), (_url, _token, 5));
      expect(secure[RemoteUpscaleConfigStoreGlitch.tokenKey], contains(_token));
      expect(await fileJson(), isNot(contains('token')));
      expect(await file.readAsString(), isNot(contains(_token)));
      expect(await RemoteUpscaleConfigStoreGlitch.token(), _token);
      expect(RemoteUpscaleConfigStoreGlitch.current.token, _token);
    },
  );

  test('when secure storage refuses, the token stays in the file', () async {
    await file.writeAsString(_legacy);
    failWrite = true;
    final config = await RemoteUpscaleConfigStoreGlitch.read();
    expect(config.token, _token);
    expect((await fileJson())['token'], _token);
    expect(await RemoteUpscaleConfigStoreGlitch.token(), _token);
    await expectLater(
      RemoteUpscaleConfigStoreGlitch.write(config.copyWith(format: 'png')),
      throwsA(isA<PlatformException>()),
    );
    expect((await fileJson())['token'], _token, reason: 'file untouched');
    failWrite = false;
    await RemoteUpscaleConfigStoreGlitch.write(config.copyWith(format: 'png'));
    expect(secure[RemoteUpscaleConfigStoreGlitch.tokenKey], contains(_token));
    expect(await fileJson(), isNot(contains('token')));
    RemoteUpscaleConfigStoreGlitch.reset();
    expect((await RemoteUpscaleConfigStoreGlitch.read()).token, _token);
  });

  test('an old backup migrates, a new backup has no token and keeps the stored one', () async {
    Future<Directory> root() async => dir;
    await writeGlitchSettingsBackupGlitch({
      'glitch': {'glitch_remote_upscale.json': _legacy},
    }, root);
    RemoteUpscaleConfigStoreGlitch.reset();
    expect((await RemoteUpscaleConfigStoreGlitch.read()).token, _token);
    expect(secure[RemoteUpscaleConfigStoreGlitch.tokenKey], contains(_token));
    final backup = await backupGlitchSettingsGlitch(root);
    expect(backup['glitch_remote_upscale.json'], isNot(contains(_token)));
    expect(jsonEncode(backup), isNot(contains(_token)));

    await writeGlitchSettingsBackupGlitch({
      'glitch': {
        'glitch_remote_upscale.json': jsonEncode(
          const RemoteUpscaleConfigGlitch(url: 'http://other:8787').toJson(),
        ),
      },
    }, root);
    RemoteUpscaleConfigStoreGlitch.reset();
    final restored = await RemoteUpscaleConfigStoreGlitch.read();
    expect((restored.url, restored.token), (_url, _token));
  });

  test(
    'writes keep the token out of the file and delete it only when cleared',
    () async {
      await RemoteUpscaleConfigStoreGlitch.read();
      await RemoteUpscaleConfigStoreGlitch.write(
        const RemoteUpscaleConfigGlitch(
          enabled: true,
          url: _url,
          token: _token,
        ),
      );
      expect(await file.readAsString(), isNot(contains(_token)));
      RemoteUpscaleConfigStoreGlitch.reset();
      expect((await RemoteUpscaleConfigStoreGlitch.read()).token, _token);

      failWrite = true;
      await expectLater(
        RemoteUpscaleConfigStoreGlitch.write(
          RemoteUpscaleConfigStoreGlitch.current.copyWith(token: 'next'),
        ),
        throwsA(isA<PlatformException>()),
      );
      expect(secure[RemoteUpscaleConfigStoreGlitch.tokenKey], contains(_token));
      expect((await fileJson())['format'], remoteUpscaleDefaultFormatGlitch);
      failWrite = false;

      await RemoteUpscaleConfigStoreGlitch.write(
        RemoteUpscaleConfigStoreGlitch.current.copyWith(token: ''),
      );
      expect(
        secure.containsKey(RemoteUpscaleConfigStoreGlitch.tokenKey),
        isFalse,
      );
      final calls = writes;
      await RemoteUpscaleConfigStoreGlitch.write(
        RemoteUpscaleConfigStoreGlitch.current.copyWith(format: 'png'),
      );
      expect(writes, calls, reason: 'no storage call for a tokenless save');
    },
  );

  test(
    'an unreadable storage fails the read, retries later and never deletes',
    () async {
      secure[RemoteUpscaleConfigStoreGlitch.tokenKey] = _token;
      await file.writeAsString(
        jsonEncode(const RemoteUpscaleConfigGlitch(url: _url).toJson()),
      );
      failRead = true;
      await expectLater(
        RemoteUpscaleConfigStoreGlitch.read(),
        throwsA(isA<PlatformException>()),
      );
      expect(RemoteUpscaleConfigStoreGlitch.current.url, '');
      await expectLater(
        RemoteUpscaleConfigStoreGlitch.token(),
        throwsA(isA<PlatformException>()),
      );
      await RemoteUpscaleConfigStoreGlitch.write(
        const RemoteUpscaleConfigGlitch(url: _url, format: 'png'),
      );
      expect(writes, 0);
      expect(secure[RemoteUpscaleConfigStoreGlitch.tokenKey], contains(_token));
      failRead = false;
      expect(await RemoteUpscaleConfigStoreGlitch.token(), _token);
      RemoteUpscaleConfigStoreGlitch.reset();
      final config = await RemoteUpscaleConfigStoreGlitch.read();
      expect((config.url, config.token, config.format), (_url, _token, 'png'));
    },
  );
}
