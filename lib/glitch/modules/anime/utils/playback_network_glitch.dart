import 'dart:async';
import 'dart:io';

import 'package:mangayomi/services/http/hls_proxy.dart';
import 'package:mangayomi/glitch/services/http/hls_owner_glitch.dart';
import 'package:media_kit/media_kit.dart';
import 'package:mangayomi/glitch/eval/mihon/runtime_glitch.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/utils/error_toast.dart';

export 'package:mangayomi/modules/anime/utils/playback_media.dart'
    show
        stopPlaybackPrefetchGlitch,
        claimPlaybackInputsGlitch,
        playbackUrlGlitch;

File? mihonPlaybackRootsGlitch(int? sourceId, {required bool isLocal}) {
  if (isLocal ||
      sourceId == null ||
      sourceRepository.getById(sourceId)?.sourceCodeLanguage !=
          SourceCodeLanguage.mihon) {
    return null;
  }
  final pem = mihonRootCertificatesGlitch();
  final dir = Directory.systemTemp.createTempSync('mihon-roots-');
  return File.fromUri(dir.uri.resolve('roots.pem'))..writeAsStringSync(pem);
}

Map<String, String> playbackNetworkOptionsGlitch(File? roots) => {
  'tls-verify': roots == null ? 'no' : 'yes',
  if (roots != null) 'tls-ca-file': roots.path,
};

void recordPlaybackErrorGlitch(String error) {
  if (!error.startsWith('Failed to open http') &&
      !error.startsWith('Failed to recognize file format')) {
    return;
  }
  recordError(
    SocketException(withoutAddressGlitch(error)),
    source: 'anime playback',
  );
}

String withoutAddressGlitch(String text) => text.trim().replaceFirstMapped(
  RegExp(r'(https?://)(?:[^\s/?#]*@)?([^\s/?#]*).*', dotAll: true),
  (match) => '${match[1]}${match[2]}',
);

String currentPlaylistGlitch(String url) =>
    HlsProxyService.instance.currentPlaylistGlitch(url);

Future<void> setPlayerAudioGlitch(Player player, AudioTrack track) async {
  if (track.uri && track.id.startsWith('http://127.0.0.1:')) {
    final url = (await HlsProxyService.instance.resolveHlsGlitch(
      Uri.parse(track.id),
    )).toString();
    if (url != track.id) {
      track = AudioTrack.uri(url, title: track.title, language: track.language);
    }
  }
  await player.setAudioTrack(track);
}

typedef HlsRestoreGlitch = ({String url, bool play});

class HlsPlaybackGlitch {
  StreamSubscription<int>? _subscription;
  int _generation = 0;
  Timer? _health;
  StreamSubscription<bool>? _playing;
  bool _recovering = false;
  String? _checking;

  int cancel({bool recovering = false}) {
    _health?.cancel();
    unawaited(_playing?.cancel());
    _playing = null;
    _recovering = recovering;
    _checking = null;
    unawaited(_subscription?.cancel());
    _subscription = null;
    return ++_generation;
  }

  bool current(int generation) => _generation == generation;

  void watch(
    String url,
    Player player,
    void Function(HlsRestoreGlitch) reopen,
  ) {
    final proxy = HlsProxyService.instance;
    if (!proxy.ownsPlaylistGlitch(url)) return;
    var playing = player.state.playing;
    _playing = player.stream.playing.listen((value) {
      if (value) {
        playing = true;
      } else {
        Timer.run(() {
          if (!player.state.completed && !player.state.playing) playing = false;
        });
      }
    });
    _health = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!proxy.ownsPlaylistGlitch(url)) {
        timer.cancel();
      } else if (playing) {
        unawaited(resumeHlsGlitch());
      }
    });
    _subscription = proxy.reboundGlitch.listen((_) {
      if (!proxy.ownsPlaylistGlitch(url)) return;
      reopen((
        url: proxy.currentPlaylistGlitch(url),
        play: player.state.completed ? playing : player.state.playing,
      ));
    });
  }

  Future<bool> allowCompletion() async {
    if (_recovering) return false;
    if (_subscription == null) return true;
    final generation = _generation;
    try {
      await HlsProxyService.instance.resumeGlitch();
      return current(generation);
    } on IOException {
      return false;
    }
  }

  void opened() => _recovering = false;

  void error(String message, [void Function(String)? report]) {
    if (!message.contains('127.0.0.1:') ||
        !(message.contains('Connection refused') ||
            message.startsWith('Failed to open'))) {
      report?.call(message);
      return;
    }
    if (_recovering || _checking == message) return;
    if (_subscription == null || _checking != null) {
      report?.call(message);
      return;
    }
    _checking = message;
    final generation = _generation;
    unawaited(
      resumeHlsGlitch().then((_) {
        if (!current(generation)) return;
        _checking = null;
        report?.call(message);
      }),
    );
  }
}
