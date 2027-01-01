import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/extension_reading_glitch.dart';
import 'package:mangayomi/services/live_sync/app_settings_glitch.dart';
import 'package:mangayomi/services/live_sync/glitch_options_glitch.dart';
import 'package:mangayomi/services/live_sync/settings_glitch.dart';
import 'package:mangayomi/models/settings.dart';

class _MemoryStore extends ExtensionReadingStoreGlitch {
  _MemoryStore() : super(() async => Directory.systemTemp);
  final writes = <Map<int, ReaderMode>>[];
  bool fail = false;
  @override
  Future<void> save(Map<int, ReaderMode> modes) async {
    if (fail) throw const FileSystemException('failed');
    writes.add(Map.of(modes));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => ExtensionReadingGlitch.current = const {});

  test('wire rejects malformed IDs and modes, accepts empty reset', () {
    expect(liveSyncSettingKeysGlitch, contains('extension_reading'));
    expect(
      liveSyncSettingGroupGlitch('extension_reading'),
      'extension_reading',
    );
    expect(liveSyncSettings2KeyGlitch('extension_reading'), isTrue);
    expect(
      liveSyncGlitchOptionProvidersGlitch(),
      contains(extensionReadingGlitchProvider),
    );
    for (final value in [
      {},
      {'42': 'rtl', '-99': 'webtoon'},
      {'9223372036854775807': 'ltr'},
    ]) {
      expect(validLiveSyncSettingGlitch('extension_reading', value), isTrue);
    }
    for (final value in [
      null,
      [],
      {'42': 'unknown'},
      {'42': null},
      {42: 'rtl'},
      {'01': 'ltr'},
      {'x': 'rtl'},
      {'9223372036854775808': 'rtl'},
      {for (var i = 0; i < 1001; i++) '$i': 'rtl'},
    ]) {
      expect(validLiveSyncSettingGlitch('extension_reading', value), isFalse);
    }
  });

  test('capture and remote apply replace defaults, avoid echoes, preserve failed saves', () async {
    final store = _MemoryStore();
    ExtensionReadingGlitch.current = {42: ReaderMode.rtl};
    final container = ProviderContainer(
      overrides: [
        extensionReadingGlitchProvider.overrideWith(
          () => ExtensionReadingNotifierGlitch(store),
        ),
      ],
    );
    addTearDown(container.dispose);
    final captured = container.read(
      Provider((ref) => liveSyncGlitchOptionsGlitch(ref)),
    );
    expect(captured['extension_reading'], {'42': 'rtl'});
    Future<void> apply(dynamic wire) => container.read(
      Provider(
        (ref) => applyLiveSyncGlitchOptionsGlitch(
          ref,
          (key) => key == 'extension_reading' ? wire : null,
        ),
      ),
    );
    await apply({'43': 'webtoon'});
    expect(container.read(extensionReadingGlitchProvider), {
      43: ReaderMode.webtoon,
    });
    expect(ExtensionReadingGlitch.current, {43: ReaderMode.webtoon});
    expect(store.writes, hasLength(1));
    await apply({'43': 'webtoon'});
    expect(store.writes, hasLength(1));
    await apply(null);
    await apply({'43': 'invalid'});
    expect(store.writes, hasLength(1));
    store.fail = true;
    await expectLater(apply({}), throwsA(isA<FileSystemException>()));
    expect(ExtensionReadingGlitch.current, {43: ReaderMode.webtoon});
    store.fail = false;
    await apply({});
    expect(container.read(extensionReadingGlitchProvider), isEmpty);
    expect(store.writes.last, isEmpty);
  });
}
