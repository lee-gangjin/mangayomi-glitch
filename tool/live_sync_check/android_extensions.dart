import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:mangayomi/eval/lib.dart';
import 'package:mangayomi/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/services/live_sync/account_glitch.dart';
import 'package:mangayomi/services/live_sync/extension_preferences_glitch.dart';
import 'package:mangayomi/services/live_sync/installed_extensions_glitch.dart';
import 'package:mangayomi/services/live_sync/outbox_glitch.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/services/isolate_service.dart';
import 'package:path_provider/path_provider.dart';

class _LocalServer extends http.BaseClient {
  final http.Client client = http.Client();
  @override
  Future<http.StreamedResponse> send(http.BaseRequest original) async {
    final request = http.Request(
      original.method,
      original.url.replace(scheme: 'http', host: '127.0.0.1', port: 18766),
    );
    request.headers.addAll(original.headers);
    request.bodyBytes = await original.finalize().toBytes();
    return client.send(request);
  }
}

void check(bool condition, String stage) {
  if (!condition) throw StateError(stage);
  debugPrint('LIVESYNC_ANDROID_CHECK $stage');
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SizedBox.shrink());
  try {
    await exercise();
  } catch (error, stack) {
    debugPrint('LIVESYNC_ANDROID_FAILURE $error\n$stack');
  }
}

Future<void> exercise() async {
  isar = await StorageProvider().initDB(null);
  final directory = await getApplicationSupportDirectory();
  final marker = File('${directory.path}/extension-check-phase');
  final phase = await marker.exists()
      ? int.parse(await marker.readAsString())
      : 0;
  const server = 'https://synthetic.invalid';
  const password = 'synthetic-local-test-only-f643b10e';
  const email = 'android-f643b10e@example.com';
  const storage = FlutterSecureStorage();
  final api = LiveSyncApiGlitch(_LocalServer());
  Future<Map<String, dynamic>> call(
    String path,
    LiveSyncSessionGlitch? session,
    Map<String, dynamic> body,
  ) => api.request(
    server,
    path,
    protocol: 3,
    token: session?.accessToken,
    body: body,
  );
  if (phase == 0 && await storage.read(key: 'sender') == null) {
    await call('register', null, {'email': email, 'password': password});
    for (final device in ['sender', 'receiver']) {
      final data = await call('login', null, {
        'email': email,
        'password': password,
        'device_name': device,
      });
      await storage.write(key: device, value: jsonEncode(data));
    }
  }
  final a = LiveSyncSessionGlitch(
    server,
    jsonDecode((await storage.read(key: 'sender'))!),
  );
  final b = LiveSyncSessionGlitch(
    server,
    jsonDecode((await storage.read(key: 'receiver'))!),
  );
  final sender = LiveSyncJournalGlitch(isar, a.scope);
  final receiver = LiveSyncJournalGlitch(isar, b.scope);
  final repo = Repo(jsonUrl: 'http://127.0.0.1:18767/index.json');
  final source = Source(
    id: 189693,
    name: 'Synthetic',
    lang: 'ko',
    isAdded: true,
    repo: repo,
  )..sourceCodeLanguage = SourceCodeLanguage.javascript;
  final identity = extensionPreferenceSourceGlitch(source);
  final pref = extensionPreferenceKeyGlitch(identity, 'quality');
  var version = phase >= 2 ? '2.0' : '1.0';
  final catalog = await HttpServer.bind(InternetAddress.loopbackIPv4, 18767);
  var downloads = 0;
  catalog.listen((request) async {
    if (request.uri.path == '/source.js') {
      downloads++;
      request.response.write('''class DefaultExtension extends MProvider {
        getSourcePreferences() { return [{key:"quality",listPreference:{title:"Quality",entries:["Low","High"],entryValues:["low","high"],valueIndex:0}}]; }
        getHeaders() { return {"x-version":"$version", "x-choice":new SharedPreferences().get("quality")}; }
      }''');
    } else if (request.uri.path == '/repo.json') {
      request.response.statusCode = 404;
    } else {
      request.response.write(
        jsonEncode([
          {
            'id': source.id,
            'name': 'Synthetic',
            'lang': 'ko',
            'baseUrl': 'https://synthetic.invalid',
            'version': version,
            'sourceCodeLanguage': 1,
            'itemType': 0,
            'isManga': true,
            'sourceCodeUrl': 'http://127.0.0.1:18767/source.js',
          },
        ]),
      );
    }
    await request.response.close();
  });
  Future<void> publish(Map<String, dynamic> values) async {
    if (sender.getSync('control', 'cursor') == null) {
      final initial = await call('snapshot', a, {});
      isar.writeTxnSync(
        () => sender.records.putAllSync([
          for (final key in ['cursor', 'library_epoch'])
            sender.row('control', key, initial[key]),
          sender.row('control', 'batch_sequence_v3', initial['sequence']),
        ]),
      );
    }
    isar.writeTxnSync(() => sender.captureSync(LiveSyncSettingsGlitch(values)));
    final outbox = LiveSyncOutboxGlitch(
      sender,
      (body) => call('push', a, body),
    );
    for (var count = 0; count < 10 && await outbox.push(); count++) {}
    check(outbox.pending().isEmpty, 'sender drained');
  }

  Future<void> receive() async {
    final response = await call('snapshot', b, {});
    final state = (response['items'] as List).singleWhere(
      (s) => s['entity']['kind'] == 'settings',
    );
    final values = <String, dynamic>{
      for (final e in (state['fields'] as Map).entries)
        (e.key as String).substring('preference.'.length):
            e.value['value']['value'],
    };
    final changed = isar.writeTxnSync(() {
      stageExtensionInstallsGlitch(
        receiver,
        (values['installed_extensions'] as List?)?.cast<String>() ?? [],
        (values['installed_extension_versions'] as Map?)
            ?.cast<String, String>(),
      );
      return applyDeferredExtensionPreferencesGlitch(receiver, values);
    });
    invalidateExtensionPreferencesGlitch(changed);
  }

  final values = <String, dynamic>{
    pref: {
      'source': identity,
      'key': 'quality',
      'type': 'list',
      'value': 'high',
    },
    'installed_extensions': [identity],
    'installed_extension_versions': {identity: version},
  };
  if (phase == 0) {
    await publish(values);
    await receive();
    check(
      receiver.getSync('control', 'extension_preferences') != null,
      'preferences queued before installation',
    );
    await installLiveSyncExtensionsGlitch(
      isar,
      pendingInstallsGlitch(receiver).keys,
      () => true,
    );
    check(
      downloads == 0 && isar.sources.getSync(source.id!) == null,
      'unregistered repository blocks installation',
    );
    await marker.writeAsString('1');
    check(true, 'PHASE_0_RESTART');
  } else if (phase == 1) {
    check(
      receiver.getSync('control', 'extension_preferences') != null,
      'queued preferences survive process restart',
    );
    isar.writeTxnSync(
      () => isar.settings.putSync(
        isar.settings.getSync(227)!..mangaExtensionsRepo = [repo],
      ),
    );
    await installLiveSyncExtensionsGlitch(
      isar,
      pendingInstallsGlitch(receiver).keys,
      () => true,
    );
    check(
      isar.sources.getSync(source.id!)?.isAdded == true,
      'worker installed source',
    );
    await receive();
    final headers = await getIsolateService.get<Map<String, String>>(
      source: isar.sources.getSync(source.id!)!,
      serviceType: 'getHeaders',
    );
    check(
      headers['x-choice'] == 'high' && headers['x-version'] == '1.0',
      'worker reads synced preferences',
    );
    version = '2.0';
    values['installed_extension_versions'] = {identity: version};
    await publish(values);
    await receive();
    await installLiveSyncExtensionsGlitch(
      isar,
      pendingInstallsGlitch(receiver).keys,
      () => true,
    );
    final upgraded = isar.sources.getSync(source.id!)!;
    check(upgraded.version == '2.0', 'worker upgraded source');
    final updated = await getIsolateService.get<Map<String, String>>(
      source: upgraded,
      serviceType: 'getHeaders',
    );
    check(
      updated['x-choice'] == 'high' && updated['x-version'] == '2.0',
      'upgrade preserves preference',
    );
    await marker.writeAsString('2');
    check(true, 'PHASE_1_RESTART');
  } else {
    final saved = isar.sources.getSync(source.id!)!;
    final headers = await getIsolateService.get<Map<String, String>>(
      source: saved,
      serviceType: 'getHeaders',
    );
    check(
      saved.version == '2.0' &&
          headers['x-choice'] == 'high' &&
          headers['x-version'] == '2.0',
      'installed upgrade and settings survive process restart',
    );
    check(downloads == 0, 'restart does not redownload');
    check(true, 'ALL_PHASES_PASSED');
  }
  await getIsolateService.stop();
  await catalog.close(force: true);
}
