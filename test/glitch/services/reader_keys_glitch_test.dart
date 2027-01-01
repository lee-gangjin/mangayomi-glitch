import 'package:mangayomi/modules/more/settings/general/widgets/reader_keys_tile_glitch.dart';
import 'package:shiori/shiori.dart';

import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/live_sync/app_settings_glitch.dart';
import 'package:mangayomi/services/live_sync/settings_glitch.dart';
import 'package:mangayomi/services/reader_keys_glitch.dart';

class _MemoryStore extends ReaderKeysConfigStoreGlitch {
  _MemoryStore(this.initial) : super(() async => Directory.systemTemp);
  final ReaderKeysConfigGlitch initial;
  final saved = <ReaderKeysConfigGlitch>[];
  bool fail = false;
  @override
  Future<ReaderKeysConfigGlitch> load() async => initial;
  @override
  Future<void> save(ReaderKeysConfigGlitch config) async {
    if (fail) throw const FileSystemException('disk unavailable');
    saved.add(config);
  }
}

const _channel = MethodChannel('com.kodjodevf.mangayomi.glitch/volume_keys');

void main() {
  testWidgets(
    'scroll prompt validates, selects the current value, submits Enter and cancels',
    (tester) async {
      final memory = _MemoryStore(ReaderKeysConfigGlitch.defaults);
      final container = ProviderContainer(
        overrides: [
          readerKeysConfigGlitchProvider.overrideWith(
            () => ReaderKeysConfigNotifierGlitch(memory),
          ),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(body: ReaderKeysTilesGlitch()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('glitch-reader-keys-scroll')));
      await tester.pumpAndSettle();
      final controller = tester
          .widget<TextField>(find.byType(TextField))
          .controller!;
      expect(controller.selection.baseOffset, 0);
      expect(controller.selection.extentOffset, controller.text.length);
      for (final invalid in ['', ' ', '-1', '0', '9999999', 'abc']) {
        await tester.enterText(find.byType(TextField), invalid);
        await tester.pump();
        expect(
          tester
              .widget<ShioriButton>(find.widgetWithText(ShioriButton, 'OK'))
              .onPressed,
          isNull,
        );
      }
      await tester.enterText(find.byType(TextField), ' 300 ');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(container.read(readerKeysConfigGlitchProvider).scrollPixels, 300);
      await tester.tap(find.byKey(const ValueKey('glitch-reader-keys-scroll')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '400');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(container.read(readerKeysConfigGlitchProvider).scrollPixels, 300);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  test('config round-trips, clamps and validates the live sync shape', () {
    const config = ReaderKeysConfigGlitch(
      volumeKeys: true,
      invertVolumeKeys: true,
      scrollPixels: 600,
    );
    expect(ReaderKeysConfigGlitch.fromJson(config.toJson()), config);
    expect(
      ReaderKeysConfigGlitch.fromJson({'scroll_pixels': 10}).scrollPixels,
      readerKeysScrollPixelsMinGlitch,
    );
    expect(
      ReaderKeysConfigGlitch.fromJson({'scroll_pixels': '9999'}).scrollPixels,
      readerKeysScrollPixelsMaxGlitch,
    );
    expect(
      ReaderKeysConfigGlitch.fromJson({}),
      ReaderKeysConfigGlitch.defaults,
    );
    expect(liveSyncSettingKeysGlitch, contains('reader_keys'));
    expect(liveSyncSettingGroupGlitch('reader_keys'), 'reader_keys');
    expect(validLiveSyncSettingGlitch('reader_keys', config.toJson()), isTrue);
    expect(
      validLiveSyncSettingGlitch(
        'reader_keys',
        ReaderKeysConfigGlitch.defaults.toJson(),
      ),
      isTrue,
    );
    for (final bad in [
      {'volume_keys': true, 'invert_volume_keys': false, 'scroll_pixels': 49},
      {'volume_keys': true, 'invert_volume_keys': false, 'scroll_pixels': 4001},
      {
        'volume_keys': true,
        'invert_volume_keys': false,
        'scroll_pixels': '400',
      },
      {
        'volume_keys': 'true',
        'invert_volume_keys': false,
        'scroll_pixels': 400,
      },
      {'volume_keys': true, 'scroll_pixels': 400},
      {
        'volume_keys': true,
        'invert_volume_keys': false,
        'scroll_pixels': 400,
        'extra': 1,
      },
      400,
    ]) {
      expect(validLiveSyncSettingGlitch('reader_keys', bad), isFalse);
    }
  });

  test('store writes atomically and the notifier serializes updates', () async {
    final directory = Directory.systemTemp.createTempSync('reader-keys');
    addTearDown(() => directory.deleteSync(recursive: true));
    final store = ReaderKeysConfigStoreGlitch(() async => directory);
    expect(await store.load(), ReaderKeysConfigGlitch.defaults);
    await store.save(const ReaderKeysConfigGlitch(volumeKeys: true));
    expect(await store.load(), const ReaderKeysConfigGlitch(volumeKeys: true));
    expect(
      File('${directory.path}/${ReaderKeysConfigStoreGlitch.fileName}.tmp')
          .existsSync(),
      isFalse,
    );
    File('${directory.path}/${ReaderKeysConfigStoreGlitch.fileName}')
        .writeAsStringSync('{broken');
    expect(await store.load(), ReaderKeysConfigGlitch.defaults);

    final memory = _MemoryStore(
      const ReaderKeysConfigGlitch(scrollPixels: 300),
    );
    final container = ProviderContainer(
      overrides: [
        readerKeysConfigGlitchProvider.overrideWith(
          () => ReaderKeysConfigNotifierGlitch(memory),
        ),
      ],
    );
    addTearDown(container.dispose);
    expect(
      container.read(readerKeysConfigGlitchProvider),
      ReaderKeysConfigGlitch.defaults,
    );
    final notifier = container.read(readerKeysConfigGlitchProvider.notifier);
    await notifier.ready;
    expect(container.read(readerKeysConfigGlitchProvider).scrollPixels, 300);
    await Future.wait([
      notifier.updateValues(volumeKeys: true),
      notifier.updateValues(invertVolumeKeys: true),
    ]);
    expect(
      container.read(readerKeysConfigGlitchProvider),
      const ReaderKeysConfigGlitch(
        volumeKeys: true,
        invertVolumeKeys: true,
        scrollPixels: 300,
      ),
    );
    expect(memory.saved, hasLength(2));
    memory.fail = true;
    await expectLater(
      notifier.updateValues(scrollPixels: 500),
      throwsA(isA<FileSystemException>()),
    );
    expect(container.read(readerKeysConfigGlitchProvider).scrollPixels, 300);
  });

  testWidgets(
    'volume keys scroll continuous readers, turn pages otherwise, and follow inversion',
    (tester) async {
      ReaderVolumeKeyChannelGlitch.supportedOverride = true;
      final calls = <MethodCall>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (
        call,
      ) async {
        calls.add(call);
        return null;
      });
      addTearDown(() {
        ReaderVolumeKeyChannelGlitch.supportedOverride = null;
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          _channel,
          null,
        );
      });
      Future<void> press(String direction) =>
          tester.binding.defaultBinaryMessenger.handlePlatformMessage(
            _channel.name,
            _channel.codec.encodeMethodCall(MethodCall('volume', direction)),
            (_) {},
          );
      final memory = _MemoryStore(
        const ReaderKeysConfigGlitch(volumeKeys: true, scrollPixels: 250),
      );
      final container = ProviderContainer(
        overrides: [
          readerKeysConfigGlitchProvider.overrideWith(
            () => ReaderKeysConfigNotifierGlitch(memory),
          ),
        ],
      );
      addTearDown(container.dispose);
      await container.read(readerKeysConfigGlitchProvider.notifier).ready;
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      final pages = <bool>[];
      Widget reader({ScrollController? controller}) =>
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              home: ReaderVolumeKeysGlitch(
                scroll: controller,
                onPage: pages.add,
                child: ListView(
                  controller: scroll,
                  children: [
                    for (var i = 0; i < 40; i++)
                      SizedBox(height: 100, child: Text('$i')),
                  ],
                ),
              ),
            ),
          );
      await tester.pumpWidget(reader(controller: scroll));
      expect(calls.map((c) => '${c.method}:${c.arguments}'), [
        'setEnabled:true',
      ]);
      await press('down');
      await tester.pumpAndSettle();
      expect(scroll.offset, 250);
      await press('down');
      await tester.pumpAndSettle();
      expect(scroll.offset, 500);
      await press('up');
      await tester.pumpAndSettle();
      expect(scroll.offset, 250);
      expect(pages, isEmpty);

      await container
          .read(readerKeysConfigGlitchProvider.notifier)
          .updateValues(invertVolumeKeys: true);
      await tester.pump();
      await press('up');
      await tester.pumpAndSettle();
      expect(scroll.offset, 500);
      await press('down');
      await tester.pumpAndSettle();
      expect(scroll.offset, 250);

      await tester.pumpWidget(reader());
      await press('up');
      await press('down');
      await tester.pumpAndSettle();
      expect(pages, [true, false]);
      expect(scroll.offset, 250);

      await container
          .read(readerKeysConfigGlitchProvider.notifier)
          .updateValues(volumeKeys: false);
      await tester.pump();
      expect(calls.last.method, 'setEnabled');
      expect(calls.last.arguments, false);
      await press('down');
      await tester.pumpAndSettle();
      expect(pages, [true, false]);

      await container
          .read(readerKeysConfigGlitchProvider.notifier)
          .updateValues(volumeKeys: true);
      await tester.pump();
      expect(calls.last.arguments, true);
      await tester.pumpWidget(const SizedBox());
      expect(calls.last.arguments, false);
      expect(calls.map((c) => c.arguments).toList(), [
        true,
        false,
        true,
        false,
      ]);
    },
  );
}
