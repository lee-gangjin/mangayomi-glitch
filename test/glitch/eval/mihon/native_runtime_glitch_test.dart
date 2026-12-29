import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/glitch/eval/mihon/runtime_glitch.dart';
import 'package:mangayomi/glitch/eval/mihon/source_glitch.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/db.dart';

import 'native_library_glitch.dart';

void main() {
  final library = Platform.environment['MIHON_TEST_LIBRARY'];
  final apk = Platform.environment['MIHON_ANIMEPAHE_APK'];
  final isarLibrary = Platform.environment['MIHON_TEST_ISAR_LIBRARY'];
  test(
    'the app calls an unchanged APK through native request threads',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final bytes = File(apk!).readAsBytesSync();
      expect(
        sha256.convert(bytes).toString(),
        'b6307ea45dbe4a012322848f1749bc3349c66cf9499b2162bb19f13dbfc2a44d',
      );
      loadNativeLibraryGlitch(library!);
      final root = Directory.systemTemp.createTempSync('mihon-native');
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => root.path);
      await Isar.initializeIsarCore(
        libraries: {Abi.current(): ?isarLibrary},
        download: false,
      );
      isar = await Isar.open(
        [
          ChapterSchema,
          MangaSchema,
          SourceSchema,
          SourcePreferenceSchema,
          SourcePreferenceStringValueSchema,
          SettingsSchema,
        ],
        directory: root.path,
        name: 'mangayomiDb',
      );
      addTearDown(() async {
        messenger.setMockMethodCallHandler(channel, null);
        await isar.close(deleteFromDisk: true);
        root.deleteSync(recursive: true);
      });
      final source = Source(
        id: 1,
        name: 'AnimePahe',
        lang: 'en',
        baseUrl: 'https://animepahe.pw',
        version: '16.61',
        sourceCode: base64Encode(bytes),
      )..sourceCodeLanguage = SourceCodeLanguage.mihon;
      preserveMihonIdGlitch(source, '9163675745699695675');
      final runtime = MihonRuntimeGlitch();
      addTearDown(runtime.dispose);
      final first = await runtime.call(source, {'method': 'filtersAnime'});
      expect(first, hasLength(8));
      for (var i = 0; i < 5; i++) {
        expect(await runtime.call(source, {'method': 'filtersAnime'}), first);
      }
      await expectLater(
        runtime.call(source, {'method': 'filtersAnime'}, Future<void>.value()),
        throwsA(predicate((e) => e.toString().contains('cancelled'))),
      );
    },
    skip: !Platform.isMacOS || library == null || apk == null,
  );
}
