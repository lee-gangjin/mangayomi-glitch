import 'package:mangayomi/modules/manga/reader/upscale_glitch.dart';

import 'dart:async';
import 'dart:io';

import 'package:bot_toast/bot_toast.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_chrome_cast/flutter_chrome_cast.dart' as cast;
import 'package:mangayomi/services/cast/desktop_glitch.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/widgets/cast_glitch.dart';
import 'package:mangayomi/services/cast/controller_glitch.dart';

class TestCastController extends CastControllerGlitch {
  TestCastController({bool comic = false}) {
    content = comic
        ? CastContentGlitch.comic(
            owner: 'comic',
            title: 'Comic',
            pages: List.generate(
              5,
              (_) =>
                  () async => File('unused'),
            ),
            page: 0,
            onPage: (_) {},
          )
        : CastContentGlitch.video(
            owner: 'video',
            title: 'Anime',
            video: 'https://example.test/video.mp4',
            position: Duration.zero,
            onStarted: () async {},
            onProgress: (_, _) {},
            onStopped: (_) async {},
          );
    duration = const Duration(minutes: 10);
  }
  bool connectedValue = true;
  final connectionGate = Completer<void>();
  bool connecting = false;
  @override
  Future<void> connect(cast.GoogleCastDevice device) async {
    connecting = true;
    await connectionGate.future;
    connectedValue = true;
  }

  int? sentPage;
  Duration? sought;
  bool stopped = false;
  bool ready = true;
  int discoveries = 0;
  int? scrollDirection;
  double? sentWidth;
  int loads = 0;
  Completer<void>? loadGate;
  double dragDistance = 0;
  @override
  Future<void> loadRemotePreferences() async {}
  @override
  Future<void> setTouchpad(bool value) async {
    touchpad = value;
    notifyListeners();
  }

  @override
  void comicDrag(double value) {
    dragDistance += value;
  }

  @override
  Future<void> comicStep(int direction) => touchpadSupported
      ? comicPage(page + direction)
      : super.comicStep(direction);
  @override
  bool get connected => connectedValue;
  @override
  bool get loaded => ready;
  @override
  String get deviceName => 'TV';
  @override
  Future<void> stopDiscovery() async {}
  @override
  Future<void> discover() async {
    discoveries++;
  }

  @override
  Future<void> load(CastContentGlitch value) async {
    loads++;
    content = value;
    ready = false;
    notifyListeners();
    try {
      await loadGate?.future;
    } catch (_) {
      content = null;
      notifyListeners();
      rethrow;
    }
    ready = true;
    notifyListeners();
  }

  @override
  Future<void> disconnect() async {
    stopped = true;
    ready = false;
    content = null;
    notifyListeners();
  }

  @override
  Future<void> comicPage(int value) async {
    sentPage = page = value;
    notifyListeners();
  }

  @override
  Future<void> seek(Duration value) async {
    sought = position = value;
    notifyListeners();
  }

  @override
  Future<void> playPause() async {
    playing = !playing;
    notifyListeners();
  }

  @override
  Future<void> comicFit() async {
    fitWidth = !fitWidth;
    notifyListeners();
  }

  @override
  Future<void> comicScroll(int direction) async {
    scrollDirection = direction;
  }

  @override
  Future<void> sendComicCommand(Map<String, dynamic> message) async {
    if (message['type'] == 'FIT') fitWidth = message['fitWidth'] == true;
  }

  @override
  Future<void> setComicWidth(double value) async {
    sentWidth = comicWidth = value;
    notifyListeners();
  }

  @override
  void setVolume(double value) {
    volume = value;
    notifyListeners();
  }
}

class _UpscaleSelection extends MangaUpscaleSettingGlitch {
  @override
  Future<MangaUpscaleModeGlitch> build() async => MangaUpscaleModeGlitch.off;
  @override
  Future<void> set(MangaUpscaleModeGlitch value) async {
    state = AsyncData(value);
  }
}

void main() {
  testWidgets('video remote does not claim local shaders apply to Cast', (
    tester,
  ) async {
    final controller = TestCastController();
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: CastPanelGlitch(controller: controller, inline: true),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('Upscale'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'comic remote changes global upscale and reloads the current page',
    (tester) async {
      final controller = TestCastController(comic: true)..page = 3;
      final container = ProviderContainer(
        overrides: [
          availableMangaUpscaleModesProviderGlitch.overrideWith(
            (ref) => MangaUpscaleModeGlitch.local,
          ),
          mangaUpscaleProviderGlitch.overrideWith(_UpscaleSelection.new),
        ],
      );
      addTearDown(container.dispose);
      await container.read(mangaUpscaleProviderGlitch.future);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: CastPanelGlitch(controller: controller, inline: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Upscale'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Anime4K'));
      await tester.pumpAndSettle();
      expect(
        container.read(mangaUpscaleProviderGlitch).requireValue,
        MangaUpscaleModeGlitch.anime4k,
      );
      expect(controller.loads, 1);
      expect(controller.content!.page, 3);
      expect(controller.error, isNull);
      expect(controller.sentWidth, 55);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('video preparation completes before connecting to the receiver', (
    tester,
  ) async {
    final c = TestCastController()
      ..connectedValue = false
      ..ready = false;
    final content = c.content!;
    c.content = null;
    c.devices = [
      DesktopCastDeviceGlitch(
        deviceID: 'tv',
        friendlyName: 'Bedroom',
        addresses: [InternetAddress.loopbackIPv4],
        port: 8009,
      ),
    ];
    final paused = Completer<void>();
    var preparations = 0;
    addTearDown(c.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CastPanelGlitch(
            controller: c,
            prepare: () async {
              preparations++;
              await paused.future;
              return content;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bedroom'));
    await tester.pump();
    expect(preparations, 1);
    expect(c.connecting, isFalse);
    expect(c.loads, 0);
    paused.complete();
    await tester.pump();
    expect(c.connecting, isTrue);
    expect(c.loads, 0);
    c.connectionGate.complete();
    await tester.pumpAndSettle();
    expect(c.loads, 1);
    expect(preparations, 1);
    await tester.pumpWidget(const SizedBox());
  });

  for (final size in [const Size(320, 568), const Size(844, 390)]) {
    testWidgets(
      'touchpad supports RTL, precise webtoon drag and bottom options at $size',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final c = TestCastController(comic: true)
          ..touchpadSupported = true
          ..touchpad = true;
        addTearDown(c.dispose);
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: CastPanelGlitch(controller: c, inline: true),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final pad = find.byKey(const ValueKey('cast-touchpad'));
        expect(tester.getSize(pad).height, greaterThanOrEqualTo(120));
        await tester.tap(pad);
        await tester.drag(pad, const Offset(10, 0));
        expect(c.sentPage, null);
        await tester.drag(pad, const Offset(-100, 0));
        await tester.pumpAndSettle();
        expect(c.sentPage, 1);
        c.content!.rightToLeft = true;
        await tester.drag(pad, const Offset(100, 0));
        await tester.pumpAndSettle();
        expect(c.sentPage, 2);
        c.content!.webtoon = true;
        c.fitWidth = true;
        c.notifyListeners();
        await tester.pumpAndSettle();
        await tester.drag(pad, const Offset(-100, 0));
        expect(c.sentPage, 2);
        final height = tester.getSize(pad).height;
        await tester.drag(pad, const Offset(0, -60));
        expect(c.dragDistance, closeTo(60 / height, .001));
        expect(
          tester.getTopLeft(find.byType(Slider).first).dy,
          greaterThan(tester.getBottomLeft(pad).dy),
        );
        await tester.ensureVisible(find.byType(Switch));
        await tester.tap(find.byType(Switch));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('cast-touchpad')), findsNothing);
        expect(find.byTooltip('Scroll down'), findsOneWidget);
        expect(tester.takeException(), null);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets(
    'a connected viewer automatically transfers once and cancels a departed preparation',
    (tester) async {
      final c = TestCastController(comic: true)
        ..content = null
        ..ready = false;
      addTearDown(c.dispose);
      final next = CastContentGlitch.comic(
        owner: 'one',
        title: 'One',
        pages: [() async => File('unused')],
        page: 0,
        onPage: (_) {},
      );
      var prepared = 0;
      var ready = false;
      final navigator = GlobalKey<NavigatorState>();
      Widget app() => ProviderScope(
        overrides: [castControllerProviderGlitch.overrideWithValue(c)],
        child: MaterialApp(
          navigatorKey: navigator,
          home: Scaffold(
            body: CastButtonGlitch(
              owner: 'one',
              canPrepare: () => ready,
              prepare: () async {
                prepared++;
                return next;
              },
            ),
          ),
        ),
      );
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      expect(prepared, 0);
      ready = true;
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      expect(c.loads, 1);
      c.notifyListeners();
      await tester.pumpAndSettle();
      expect(prepared, 1);
      final pending = Completer<CastContentGlitch>();
      unawaited(
        navigator.currentState!.push(
          MaterialPageRoute<void>(
            builder: (_) => Scaffold(
              body: CastButtonGlitch(
                owner: 'two',
                prepare: () => pending.future,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      navigator.currentState!.pop();
      await tester.pumpAndSettle();
      pending.complete(
        CastContentGlitch.comic(
          owner: 'two',
          title: 'Two',
          pages: [],
          page: 0,
          onPage: (_) {},
        ),
      );
      await tester.pumpAndSettle();
      expect(c.loads, 1);
      expect(c.content?.owner, 'one');
      expect(tester.takeException(), null);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'webtoon has large scroll controls and sends width after dragging',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = TestCastController(comic: true);
      controller.content!.webtoon = true;
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: CastPanelGlitch(controller: controller, inline: true),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Reading width 55%'), findsOneWidget);
      expect(find.text('Fit width'), findsNothing);
      final down = find.byTooltip('Scroll down');
      expect(tester.getSize(down).height, greaterThanOrEqualTo(120));
      await tester.tap(down);
      await tester.pumpAndSettle();
      expect(controller.scrollDirection, 1);
      await tester.tap(find.byTooltip('Scroll up'));
      await tester.pumpAndSettle();
      expect(controller.scrollDirection, -1);
      final slider = find.byType(Slider).last;
      final rect = tester.getRect(slider);
      final gesture = await tester.startGesture(rect.center);
      await gesture.moveTo(rect.centerRight - const Offset(24, 0));
      await tester.pump();
      expect(controller.sentWidth, isNull);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(controller.sentWidth, greaterThan(55));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'manga remote updates slider during drag and sends one final page',
    (tester) async {
      final controller = TestCastController(comic: true);
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: CastPanelGlitch(controller: controller, inline: true),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final slider = find.byType(Slider);
      final rect = tester.getRect(slider);
      final gesture = await tester.startGesture(
        rect.centerLeft + const Offset(24, 0),
      );
      await gesture.moveTo(rect.center);
      await tester.pump();
      expect(tester.widget<Slider>(slider).value, greaterThan(0));
      expect(controller.sentPage, isNull);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(controller.sentPage, greaterThan(0));
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'video remote fits a narrow screen and seeks without changing volume',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = TestCastController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: CastPanelGlitch(controller: controller, inline: true),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Forward 10 seconds'));
      await tester.pumpAndSettle();
      expect(controller.sought, const Duration(seconds: 10));
      expect(controller.volume, 1);
      await tester.tap(find.byTooltip('Play'));
      await tester.pumpAndSettle();
      expect(controller.playing, isTrue);
      tester.widget<Slider>(find.byType(Slider).last).onChanged!(0.4);
      await tester.pump();
      expect(controller.volume, 0.4);
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final size in [const Size(320, 568), const Size(844, 390)]) {
    for (final comic in [true, false]) {
      testWidgets('inline remote preserves content at $size, comic=$comic', (
        tester,
      ) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final controller = TestCastController(comic: comic)..ready = false;
        final content = controller.content!;
        controller.content = null;
        final field = TextEditingController(text: 'local position');
        addTearDown(field.dispose);
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              availableMangaUpscaleModesProviderGlitch.overrideWith(
                (ref) => MangaUpscaleModeGlitch.local,
              ),
              castControllerProviderGlitch.overrideWithValue(controller),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: CastSurfaceGlitch(
                  owner: content.owner,
                  child: TextField(controller: field),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final element = tester.element(find.byType(TextField));
        await controller.load(content);
        await tester.pumpAndSettle();
        expect(find.byType(TextField), findsNothing);
        expect(find.byType(Dialog), findsNothing);
        expect(controller.discoveries, 0);
        if (comic) {
          expect(find.text('Comic'), findsNothing);
          final previous = find.byTooltip('Previous page');
          final next = find.byTooltip('Next page');
          final button = find.descendant(
            of: previous,
            matching: find.byType(FilledButton),
          );
          expect(tester.widget<FilledButton>(button).onPressed, isNull);
          expect(tester.getSize(next).height, greaterThanOrEqualTo(120));
          expect(tester.getSize(next).width, greaterThanOrEqualTo(120));
          await tester.tap(next);
          await tester.pumpAndSettle();
          expect(controller.sentPage, 1);
          controller.content!.rightToLeft = true;
          await controller.comicPage(1);
          await tester.pump();
          expect(
            tester.getCenter(next).dx,
            lessThan(tester.getCenter(previous).dx),
          );
          await tester.tap(find.text('Fit width'));
          await tester.pumpAndSettle();
          expect(find.byTooltip('Scroll down'), findsOneWidget);
        }
        await tester.ensureVisible(find.text('Stop casting'));
        await tester.tap(find.text('Stop casting'));
        await tester.pumpAndSettle();
        expect(controller.stopped, isTrue);
        expect(find.byType(TextField), findsOneWidget);
        expect(tester.element(find.byType(TextField)), same(element));
        expect(field.text, 'local position');
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      });
    }
  }

  for (final fails in [false, true]) {
    testWidgets(
      'casting hands off to the same remote while loading; failure=$fails',
      (tester) async {
        final controller = TestCastController(comic: true)..ready = false;
        addTearDown(controller.dispose);
        final content = controller.content!;
        controller.content = null;
        controller.loadGate = Completer<void>();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              availableMangaUpscaleModesProviderGlitch.overrideWith(
                (ref) => MangaUpscaleModeGlitch.local,
              ),
              castControllerProviderGlitch.overrideWithValue(controller),
            ],
            child: MaterialApp(
              builder: BotToastInit(),
              navigatorObservers: [BotToastNavigatorObserver()],
              home: Scaffold(
                body: CastSurfaceGlitch(
                  owner: content.owner,
                  child: Builder(
                    builder: (context) => TextButton(
                      onPressed: () => showDialog<void>(
                        context: context,
                        builder: (_) => CastPanelGlitch(
                          controller: controller,
                          prepare: () async => content,
                        ),
                      ),
                      child: const Text('Connect'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Connect'));
        await tester.pumpAndSettle();
        expect(find.byType(Dialog), findsOneWidget);
        expect(find.byTooltip('Next page'), findsNothing);
        await tester.tap(find.text('Cast current content'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byType(Dialog), findsNothing);
        expect(find.byTooltip('Next page'), findsOneWidget);
        expect(controller.loaded, isFalse);
        expect(find.byType(LinearProgressIndicator), findsOneWidget);
        final remoteElement = tester.element(find.byType(CastPanelGlitch));
        final next = find.descendant(
          of: find.byTooltip('Next page'),
          matching: find.byType(FilledButton),
        );
        expect(tester.widget<FilledButton>(next).onPressed, isNull);
        if (fails) {
          controller.loadGate!.completeError(StateError('cast_failed'));
        } else {
          controller.loadGate!.complete();
        }
        await tester.pumpAndSettle();
        if (fails) {
          expect(find.byType(CastPanelGlitch), findsNothing);
          expect(find.text('Connect'), findsOneWidget);
          expect(find.text('Could not cast. Try again.'), findsOneWidget);
          BotToast.cleanAll();
          await tester.pump(const Duration(milliseconds: 300));
        } else {
          expect(
            tester.element(find.byType(CastPanelGlitch)),
            same(remoteElement),
          );
          expect(tester.widget<FilledButton>(next).onPressed, isNotNull);
        }
        expect(find.byType(LinearProgressIndicator), findsNothing);
        expect(controller.stopped, isFalse);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets(
    'the manga remote turns past the last page into the next chapter and offers both chapters',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final controller = TestCastController(comic: true);
      addTearDown(controller.dispose);
      final moves = <String>[];
      CastContentGlitch chapter({bool rightToLeft = false}) =>
          CastContentGlitch.comic(
            owner: 'comic',
            title: 'Comic',
            pages: List.generate(
              5,
              (_) =>
                  () async => File('unused'),
            ),
            page: 0,
            onPage: (_) {},
            rightToLeft: rightToLeft,
            nextChapter: () async {
              moves.add('next');
              return true;
            },
          );
      controller.content = chapter();
      controller.page = 4;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: CastPanelGlitch(controller: controller, inline: true),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Next page'));
      await tester.pumpAndSettle();
      expect(moves, ['next']);
      expect(controller.sentPage, isNull);

      await tester.tap(find.text('Next chapter'));
      await tester.pumpAndSettle();
      expect(moves, ['next', 'next']);
      final previous = find.widgetWithText(TextButton, 'Previous chapter');
      expect(tester.widget<TextButton>(previous).onPressed, isNull);
      expect(
        tester.getCenter(previous).dx,
        lessThan(tester.getCenter(find.text('Next chapter')).dx),
      );

      controller.content = chapter(rightToLeft: true);
      controller.notifyListeners();
      await tester.pumpAndSettle();
      expect(
        tester.getCenter(previous).dx,
        greaterThan(tester.getCenter(find.text('Next chapter')).dx),
      );
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('the video remote moves to the neighbouring episodes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = TestCastController();
    addTearDown(controller.dispose);
    final moves = <String>[];
    controller.videoRoute = 'assistant';
    controller.content = CastContentGlitch.video(
      owner: 'video',
      title: 'Anime',
      video: 'https://example.test/video.mp4',
      position: Duration.zero,
      onStarted: () async {},
      onProgress: (_, _) {},
      onStopped: (_) async {},
      previousChapter: () async {
        moves.add('previous');
        return true;
      },
      nextChapter: () async {
        moves.add('next');
        return true;
      },
    );
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: CastPanelGlitch(controller: controller, inline: true),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Assistant relay'), findsOneWidget);
    await tester.tap(find.text('Next episode'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Previous episode'));
    await tester.pumpAndSettle();
    expect(moves, ['next', 'previous']);
    await tester.pumpWidget(const SizedBox());
  });
}
