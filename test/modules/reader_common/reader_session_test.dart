import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/modules/reader_common/mixins/reader_session.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';

class _Reader extends ConsumerStatefulWidget {
  const _Reader();

  @override
  ConsumerState<_Reader> createState() => _ReaderState();
}

class _ReaderState extends ConsumerState<_Reader> with ReaderSession {
  @override
  final chapter = Chapter(mangaId: 1, name: 'one');

  @override
  void turnPage({required bool forward}) {}

  @override
  void initState() {
    super.initState();
    openSession();
  }

  @override
  void dispose() {
    closeSession();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}

void main() {
  testWidgets('only the last open reader gives the device back', (
    tester,
  ) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    var wakelock = 0;
    var fullScreen = 0;
    messenger.setMockMessageHandler(
      'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
      (_) async {
        wakelock++;
        return const StandardMessageCodec().encodeMessage([null]);
      },
    );
    for (final name in ['window_manager', 'screen_brightness']) {
      messenger.setMockMethodCallHandler(MethodChannel(name), (call) async {
        if (call.method == 'setFullScreen') fullScreen++;
        return false;
      });
    }
    Widget readers(int count) => ProviderScope(
      overrides: [
        keepScreenOnReaderStateProvider.overrideWithBuild((_, _) => true),
        volumeKeysPagingStateProvider.overrideWithBuild((_, _) => false),
        readerOrientationStateProvider.overrideWithBuild((_, _) => 0),
        readerScreenBrightnessStateProvider.overrideWithBuild((_, _) => -1),
      ],
      child: Column(
        children: [for (var i = 0; i < count; i++) const _Reader()],
      ),
    );

    await tester.pumpWidget(readers(2));
    await tester.pump();
    expect(wakelock, 2);

    await tester.pumpWidget(readers(1));
    await tester.pump();
    expect((wakelock, fullScreen), (2, 0));

    await tester.pumpWidget(readers(0));
    await tester.pump();
    expect((wakelock, fullScreen), (3, 1));
  });
}
