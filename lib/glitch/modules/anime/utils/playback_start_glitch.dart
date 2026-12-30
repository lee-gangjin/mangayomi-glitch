import 'dart:async';
import 'dart:io';

import 'package:mangayomi/glitch/modules/anime/utils/playback_network_glitch.dart';
import 'package:mangayomi/modules/widgets/error_state.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shiori/shiori.dart';

class PlaybackStartGlitch extends ValueNotifier<String?> {
  PlaybackStartGlitch({
    required Stream<PlayerLog> logs,
    required this.property,
    required this.playing,
  }) : super(null) {
    _logs = logs.listen(_heard);
  }

  factory PlaybackStartGlitch.of(Player player) => PlaybackStartGlitch(
    logs: player.stream.log,
    property: (name) => (player.platform as NativePlayer).getProperty(name),
    playing: () => player.state.playing,
  );

  static const patience = 40;
  static final _segment = RegExp(r'segment \d+', caseSensitive: false);
  static final _fallback = RegExp(r'^(Subprocess|youtube-dl) ');
  static final _trouble = RegExp(
    r'error|fail|unable|timed out|refused|denied',
    caseSensitive: false,
  );

  final Future<String> Function(String) property;
  final bool Function() playing;
  late final StreamSubscription<PlayerLog> _logs;
  final _reasons = <String, String>{};
  Timer? _timer;
  bool waiting = false;
  bool _opened = false;
  bool _reading = false;
  int _seconds = 0;
  int _idle = 0;

  void begin() {
    waiting = true;
    _opened = false;
    _seconds = _idle = 0;
    _reasons.clear();
    value = null;
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _check());
  }

  void opened() => _opened = true;

  Future<String?> resolve(Future<String> resource) async {
    final timer = _timer;
    try {
      return await resource;
    } on IOException {
      if (waiting && timer == _timer) {
        _timer?.cancel();
        _fail('HLS listener unavailable');
      }
      return null;
    }
  }

  void _heard(PlayerLog log) {
    if (!waiting ||
        !_trouble.hasMatch(log.text) ||
        _fallback.hasMatch(log.text)) {
      return;
    }
    final reason = withoutAddressGlitch(log.text);
    final kind = reason.replaceAll(_segment, '');
    if (_reasons.length < 6) _reasons.putIfAbsent(kind, () => reason);
  }

  Future<void> _check() async {
    if (_reading) return;
    _reading = true;
    final timer = _timer;
    try {
      final idle = _opened && await property('idle-active') == 'yes';
      final started = _opened && await property('core-idle') == 'no';
      if (timer != _timer || !waiting) return;
      if (started) {
        _timer?.cancel();
        waiting = false;
        value = null;
        return;
      }
      _idle = idle ? _idle + 1 : 0;
      if (!_opened || playing()) _seconds++;
      if (_idle >= 2) {
        _timer?.cancel();
        _fail('stopped');
      } else if (_seconds >= patience && (!_opened || _reasons.isNotEmpty)) {
        _fail(_opened ? 'still loading' : 'not opened');
      }
    } catch (_) {
    } finally {
      _reading = false;
    }
  }

  void _fail(String state) {
    if (value != null) return;
    value = _reasons.values.join('\n');
    recordError(
      SocketException(
        ['No first frame ($state, $_seconds s)', ..._reasons.values].join('; '),
      ),
      source: 'anime playback',
    );
  }

  @override
  void dispose() {
    waiting = false;
    _timer?.cancel();
    unawaited(_logs.cancel());
    super.dispose();
  }
}

class PlaybackStartFailureGlitch extends StatelessWidget {
  const PlaybackStartFailureGlitch(
    this.start, {
    super.key,
    required this.onRetry,
  });

  final PlaybackStartGlitch start;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: start,
    builder: (context, reason, _) => reason == null
        ? const SizedBox.shrink()
        : Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: IntrinsicHeight(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: context.shiori.color.ink0,
                    borderRadius: BorderRadius.circular(ShioriShape.card),
                  ),
                  child: ErrorState(
                    compact: true,
                    detail: reason,
                    onRetry: onRetry,
                  ),
                ),
              ),
            ),
          ),
  );
}
