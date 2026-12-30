import 'dart:async';
import 'dart:io';

import 'package:mangayomi/glitch/services/http/media_request_glitch.dart';
import 'package:mangayomi/glitch/services/isolate_service_glitch.dart';
import 'package:mangayomi/glitch/services/wireguard/exit_route_glitch.dart';

import 'package:mangayomi/models/video.dart' as vid;
import 'package:mangayomi/modules/anime/utils/track_list_builder.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:mangayomi/glitch/modules/anime/utils/subtitle_tracks_glitch.dart';

class _Player extends Fake implements Player {
  @override
  PlayerState state = const PlayerState();
}

void main() {
  test(
    'shared subtitle policy follows the selected quality after reset',
    () async {
      const file = 'https://sub.example/shared.ass';
      final registry = SubtitleTracksGlitch();
      final videos = [
        for (final (quality, headers) in [
          ('legacy', null),
          ('explicit', {'Referer': 'subtitle'}),
          ('empty', <String, String>{}),
        ])
          vid.Video(
            quality,
            quality,
            '',
            headers: {'Referer': quality},
            subtitles: [
              vid.Track(file: file, label: 'English', headers: headers),
            ],
          ),
      ];
      final source = SubtitleTrack.uri(file, title: 'English');
      for (final selected in [videos[0], videos[1], videos[2], videos[0]]) {
        registry.reset();
        registry.configure(videos, selected.url);
        registry.alias('3', source);
        final expected =
            selected.subtitles!.single.headers ?? selected.headers!;
        expect(
          registry.headersFor(source, {'Referer': 'wrong fallback'}),
          expected,
        );
        expect(
          registry.headersFor(const SubtitleTrack('3', 'English', null), {}),
          expected,
        );
        if (selected.subtitles!.single.headers == null) {
          expect(await registry.readRemote(source), isNull);
        }
      }
      registry.reset();
    },
  );

  test('explicit subtitle headers share one fetched text; selection fallback follows the video', () async {
    HttpOverrides.global = null;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var hits = 0;
    server.listen((request) async {
      hits++;
      expect(request.headers.value('referer'), 'https://sub-reader.example/');
      expect(request.headers.value('authorization'), isNull);
      request.response.write('[Script Info]\n[Events]\n');
      await request.response.close();
    });
    final registry = SubtitleTracksGlitch();
    addTearDown(registry.reset);
    const file = 'http://sub.example/english.ass';
    final videos = [
      vid.Video(
        'https://video.example/low',
        'low',
        '',
        headers: {'Referer': 'low'},
      ),
      vid.Video(
        'https://video.example/high',
        'high',
        '',
        headers: {'Referer': 'high'},
        subtitles: [
          vid.Track(
            file: file,
            label: 'en',
            headers: {'Referer': 'https://sub-reader.example/'},
          ),
          vid.Track(file: 'https://sub.example/legacy.ass'),
        ],
      ),
    ];
    registry.configure(videos, videos.last.url);
    expect(
      registry.headersFor(
        SubtitleTrack.uri('https://sub.example/legacy.ass'),
        {},
      ),
      {'Referer': 'high'},
    );
    final client = MediaRequestGlitch(
      lookup: (_) async => [InternetAddress('8.8.8.8')],
      connect: (_, _) =>
          Socket.startConnect(InternetAddress.loopbackIPv4, server.port),
    );
    final original = SubtitleTrack.uri(file, title: 'en');
    final text = await registry.readRemote(original, client: client);
    registry.alias('3', original);
    expect(
      await registry.readRemote(const SubtitleTrack('3', 'en', null)),
      text,
    );
    expect(hits, 1);
    registry.reset();
    expect(await registry.readRemote(original), isNull);
  });

  test(
    'a subtitle of a source with an exit node goes through that exit',
    () async {
      HttpOverrides.global = null;
      final exit = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => exit.close(force: true));
      final asked = <String>[];
      exit.listen((request) async {
        asked.add(
          '${request.requestedUri} ${request.headers.value('referer')}',
        );
        expect(request.headers.value(exitHeaderGlitch), isNull);
        expect(request.headers.value('cookie'), isNull);
        request.response.write('text');
        await request.response.close();
      });
      final lookup = ExitRouteGlitch.lookup;
      addTearDown(() => ExitRouteGlitch.lookup = lookup);
      ExitRouteGlitch.lookup = (name) => name == 'node:x' ? exit.port : null;
      var dialled = 0;
      Future<String?> read(String node) {
        const file = 'http://sub.example/english.ass';
        final registry = SubtitleTracksGlitch()
          ..configure([
            vid.Video(
              'video',
              '',
              '',
              headers: ExitRouteGlitch.stamp({'Cookie': 'video'}, node),
              subtitles: [
                vid.Track(file: file, headers: {'Referer': 'synthetic'}),
              ],
            ),
          ], 'video');
        return registry.readRemote(
          SubtitleTrack.uri(file),
          client: MediaRequestGlitch(
            lookup: (_) async => [InternetAddress('8.8.8.8')],
            connect: (_, _) {
              dialled++;
              throw const SocketException.closed();
            },
          ),
        );
      }

      expect(await read('node:x'), 'text');
      expect(asked, ['http://sub.example/english.ass synthetic']);
      await expectLater(read('node:stopped'), throwsFormatException);
      expect(asked.length, 1);
      expect(dialled, 0);
    },
  );

  test('a failed subtitle says why without its address', () async {
    HttpOverrides.global = null;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      switch (request.uri.path) {
        case '/missing.ass':
          request.response.statusCode = 404;
        case '/large.ass':
          request.response.add(List.filled(4 * 1024 * 1024 + 1, 0x20));
        case '/latin.ass':
          request.response.add([0xff, 0xfe, 0xfd]);
      }
      await request.response.close();
    });
    for (final (name, reason) in [
      ('missing', 'HTTP 404'),
      ('large', 'too large'),
      ('latin', 'not UTF-8'),
    ]) {
      final file = 'http://sub.example/$name.ass';
      final registry = SubtitleTracksGlitch()
        ..configure([
          vid.Video(
            'video',
            '',
            '',
            subtitles: [vid.Track(file: file, headers: {})],
          ),
        ], 'video');
      await expectLater(
        registry.readRemote(
          SubtitleTrack.uri(file),
          client: MediaRequestGlitch(
            lookup: (_) async => [InternetAddress('8.8.8.8')],
            connect: (_, _) =>
                Socket.startConnect(InternetAddress.loopbackIPv4, server.port),
          ),
        ),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            'Subtitle request failed: $reason',
          ),
        ),
      );
    }
  });

  test('reset closes a subtitle that is still streaming', () async {
    HttpOverrides.global = null;
    final gate = Completer<void>();
    final started = Completer<void>();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      request.response.contentLength = 2000000;
      request.response.add(List.filled(200000, 0x20));
      await request.response.flush().catchError((_) {});
      started.complete();
      await gate.future;
      await request.response.close().catchError((_) {});
    });
    final registry = SubtitleTracksGlitch();
    const file = 'http://sub.example/english.ass';
    registry.configure([
      vid.Video(
        'video',
        '',
        '',
        subtitles: [vid.Track(file: file, headers: {})],
      ),
    ], 'video');
    final reading = registry.readRemote(
      SubtitleTrack.uri(file),
      client: MediaRequestGlitch(
        lookup: (_) async => [InternetAddress('8.8.8.8')],
        connect: (_, _) =>
            Socket.startConnect(InternetAddress.loopbackIPv4, server.port),
      ),
    );
    final failed = expectLater(reading, throwsFormatException);
    await started.future;
    await Future<void>.delayed(const Duration(milliseconds: 200));
    registry.reset();
    await failed;
    gate.complete();
  });

  test(
    'subtitle loading cancellation closes the request and exposes no address',
    () async {
      final registry = SubtitleTracksGlitch();
      const file = 'https://sub.example/english.ass?secret=synthetic';
      registry.configure([
        vid.Video(
          'video',
          '',
          '',
          subtitles: [vid.Track(file: file, headers: {})],
        ),
      ], 'video');
      final cancellation = GlitchRequestCancellation()..cancel();
      await expectLater(
        registry.readRemote(
          SubtitleTrack.uri(file),
          cancellation: cancellation,
        ),
        throwsA(
          predicate(
            (Object e) =>
                e is FormatException && !e.toString().contains('synthetic'),
          ),
        ),
      );
      registry.reset();
    },
  );

  test(
    'repeated/concurrent source selection loads once and keeps identity',
    () async {
      final player = _Player();
      final registry = subtitleTracksGlitch(player);
      final a = SubtitleTrack.uri('https://example.org/a.vtt', title: '사이트 자막');
      final b = SubtitleTrack.uri('https://example.org/b.vtt', title: '사이트 자막');
      final loaded = Completer<String>();
      var loads = 0;
      final selections = <SubtitleTrack>[];
      Future<void> apply(SubtitleTrack track) async => selections.add(track);
      Future<String> load(SubtitleTrack track) async {
        loads++;
        return track == a ? loaded.future : '2';
      }

      Future<void> select(SubtitleTrack track) =>
          registry.select(track, apply: apply, load: load);
      final first = select(a);
      final repeated = select(a);
      await Future<void>.delayed(Duration.zero);
      expect(loads, 1);
      loaded.complete('1');
      await Future.wait([first, repeated]);
      await select(SubtitleTrack.no());
      await select(a);
      expect(loads, 1);
      expect(selections.map((t) => t.id), ['1', '1', 'no', '1']);
      await select(b);
      final nativeA = const SubtitleTrack('1', '사이트 자막', null);
      final nativeB = const SubtitleTrack('2', '사이트 자막', null);
      expect([nativeA, nativeB, a, b].map(registry.canonical).toSet(), {a, b});
      expect(registry.selected(a, nativeA), isTrue);
      expect(registry.selected(b, nativeA), isFalse);
      expect(registry.selected(nativeB, nativeA), isFalse);
      player.state = PlayerState(tracks: Tracks(subtitle: [nativeA, nativeB]));
      final options = buildUniqueSubtitleOptions(
        player: player,
        videos: [
          vid.Video(
            'video',
            'auto',
            'video',
            subtitles: [
              vid.Track(file: a.id, label: a.title),
              vid.Track(file: b.id, label: b.title),
            ],
          ),
        ],
        isLocal: false,
      );
      expect(options.map((o) => o.subtitle!.id).toSet(), {'no', a.id, b.id});
      expect(options.length, 3);
      expect(
        options.where((o) => registry.selected(o.subtitle, nativeA)).length,
        1,
      );
      registry.reset();
      await select(a);
      expect(loads, 3);
    },
  );

  test(
    'media replacement invalidates queued loads and failures allow retry',
    () async {
      final registry = SubtitleTracksGlitch();
      final source = SubtitleTrack.data('subtitle data');
      final oldLoad = Completer<String>();
      final selected = <SubtitleTrack>[];
      Future<void> apply(SubtitleTrack t) async => selected.add(t);
      final old = registry.select(
        source,
        apply: apply,
        load: (_) => oldLoad.future,
      );
      await Future<void>.delayed(Duration.zero);
      registry.reset();
      oldLoad.complete('1');
      await old;
      expect(selected, isEmpty);
      await expectLater(
        registry.select(source, apply: apply, load: (_) async => 'no'),
        throwsStateError,
      );
      await registry.select(source, apply: apply, load: (_) async => '2');
      expect(selected.single.id, '2');
    },
  );
}
