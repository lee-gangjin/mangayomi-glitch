import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/modules/reader_common/utils/reader_orientation.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/services/discord_rpc.dart';
import 'package:mangayomi/services/volume_keys.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/utils/system_ui.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

/// What an open reader holds on the device: the wake lock, the volume keys,
/// the orientation, the screen brightness, the reading clock and the Discord
/// status. Both readers take them and give them back the same way.
mixin ReaderSession<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  // A reader that replaces another opens before the old one closes: only
  // the last one gives the device back.
  static int _open = 0;

  final Stopwatch readingStopwatch = Stopwatch();
  bool sessionSuspended = false;
  int? _discordSession;

  Chapter get chapter;
  void turnPage({required bool forward});

  bool get _keepScreenOn => ref.read(keepScreenOnReaderStateProvider);

  /// Volume down turns forward, volume up back, unless inverted.
  void _setVolumeKeys(bool on) {
    if (!on) {
      VolumeKeys.disable();
      return;
    }
    VolumeKeys.enable((up) {
      if (!mounted) return;
      final inverted = ref.read(volumeKeysInvertedStateProvider);
      turnPage(forward: inverted ? up : !up);
    });
  }

  void _applyDevice() {
    _setVolumeKeys(ref.read(volumeKeysPagingStateProvider));
    applyReaderScreenBrightness(ref.read(readerScreenBrightnessStateProvider));
  }

  /// From `initState`, once [chapter] is known.
  void openSession() {
    _open++;
    readingStopwatch.start();
    if (_keepScreenOn) WakelockPlus.enable();
    _discordSession = discordRpc?.beginReaderSession();
    discordRpc?.showChapterDetails(ref, chapter);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _applyDevice();
      applyReaderOrientation(ref.read(readerOrientationStateProvider));
    });
  }

  /// From `build`: the reader's settings sheet changes these while it is open.
  void listenSession() {
    ref.listen(volumeKeysPagingStateProvider, (_, on) => _setVolumeKeys(on));
    ref.listen(
      readerOrientationStateProvider,
      (_, value) => applyReaderOrientation(value),
    );
    ref.listen(
      readerScreenBrightnessStateProvider,
      (_, value) => applyReaderScreenBrightness(value),
    );
    ref.listen(
      keepScreenOnReaderStateProvider,
      (_, on) => on ? WakelockPlus.enable() : WakelockPlus.disable(),
    );
  }

  /// The app left the foreground.
  void suspendSession() {
    sessionSuspended = true;
    readingStopwatch.stop();
    if (_keepScreenOn) WakelockPlus.disable();
    VolumeKeys.disable();
    applyReaderScreenBrightness(-1);
  }

  void resumeSession() {
    sessionSuspended = false;
    readingStopwatch.start();
    if (_keepScreenOn) WakelockPlus.enable();
    _applyDevice();
  }

  /// From `dispose`. [keepFullScreen] when another chapter's reader is about
  /// to take this one's place.
  void closeSession({bool keepFullScreen = false}) {
    readingStopwatch.stop();
    final discordSession = _discordSession;
    if (discordSession != null) {
      unawaited(discordRpc?.endReaderSession(discordSession));
    }
    if (--_open > 0) return;
    VolumeKeys.disable();
    releaseReaderOrientation();
    applyReaderScreenBrightness(-1);
    WakelockPlus.disable();
    if (keepFullScreen) return;
    isDesktop ? setFullScreen(value: false) : restoreSystemUI();
  }
}
