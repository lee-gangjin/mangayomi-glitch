import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/models/download_job_glitch.dart';
import 'package:mangayomi/glitch/services/download_manager/offline_subtitles_glitch.dart';
import 'package:mangayomi/models/video.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory root;
  late Directory directory;
  late String episode;

  setUp(() {
    root = Directory.systemTemp.createTempSync('subtitles-glitch-');
    episode = '${root.path}/Episode';
    directory = Directory('${episode}_subtitles');
  });

  tearDown(() => root.delete(recursive: true));

  List<Track> read() => offlineSubtitlesGlitch('${root.path}/chapter', episode);

  test(
    '19 tracks reopen in source order with distinct names and no secrets',
    () async {
      final labels = [
        'English',
        'Korean',
        'Deutsch',
        'Japanese',
        'Spanish',
        'Portuguese',
        'Chinese',
        'English',
        'Thai',
        'French',
        'Polish',
        'Italian',
        'Greek',
        'Russian',
        'Dutch',
        'Vietnamese',
        'Hindi',
        'Arabic',
        'Malay',
      ];
      final tracks = [
        for (final (i, label) in labels.indexed)
          Track(
            file: 'https://example.org/$i.srt?sig=secret',
            label: label,
            headers: {'Cookie': 'secret'},
          ),
      ];
      await saveOfflineSubtitlesGlitch(
        directory,
        tracks,
        (t, _) async =>
            utf8.encode('[Script Info]\nTitle: ${tracks.indexOf(t)}'),
        () {},
      );
      labels[7] = 'English (2)';
      final offline = read();
      expect(offline.map((t) => t.label), labels);
      for (final (i, t) in offline.indexed) {
        expect(t.headers, isNull);
        final file = File.fromUri(Uri.parse(t.file!));
        expect(p.extension(file.path), '.ass');
        expect(file.readAsStringSync(), '[Script Info]\nTitle: $i');
      }
      for (final file in directory.listSync().whereType<File>()) {
        expect(file.path + file.readAsStringSync(), isNot(contains('secret')));
      }
      var requests = 0;
      await saveOfflineSubtitlesGlitch(directory, tracks.reversed.toList(), (
        _,
        _,
      ) async {
        requests++;
        return [];
      }, () {});
      expect(requests, 0);
      expect(read().first.label, 'Malay');
    },
  );

  test(
    'failures leave gaps, existing files survive and retries restore order',
    () async {
      directory.createSync();
      File('${directory.path}/Second.srt').writeAsStringSync('legacy');
      final tracks = [
        Track(label: 'A/B', file: '1\n00:00 --> 00:01\nhello'),
        Track(label: 'Second', file: '[Script Info]'),
        Track(label: 'A:B', file: '\ufeffWEBVTT\n\n00:00 --> 00:01\ncue'),
        Track(label: 'Broken', file: '<html>error</html>'),
        Track(label: 'Last', file: '[Script Info]\nScriptType: v4.00\n'),
      ];
      var failed = true;
      Future<void> save() => saveOfflineSubtitlesGlitch(directory, tracks, (
        t,
        s,
      ) async {
        if (failed && t == tracks.first) throw const HttpException('missing');
        return utf8.encode(s);
      }, () {});
      await save();
      expect(read().map((t) => t.label), ['Second', 'A B (2)', 'Last']);
      failed = false;
      await save();
      expect(read().map((t) => Uri.parse(t.file!).pathSegments.last), [
        'A B.srt',
        'Second.srt',
        'A B (2).vtt',
        'Last.ssa',
      ]);
      expect(File('${directory.path}/Second.srt').readAsStringSync(), 'legacy');
      File('${directory.path}/Second.srt').deleteSync();
      File('${directory.path}/Manual.srt').writeAsStringSync('user');
      expect(read().map((t) => t.label), ['A B', 'A B (2)', 'Last', 'Manual']);
      File('${directory.path}/.order-glitch.json').writeAsStringSync('broken');
      expect(
        read().map((t) => t.label),
        unorderedEquals(['A B', 'A B (2)', 'Manual', 'Last']),
      );
    },
  );

  test('cancelling a write never publishes the partial file', () async {
    await expectLater(
      saveOfflineSubtitlesGlitch(
        directory,
        [Track(label: 'en', file: '[Script Info]')],
        (_, s) async => utf8.encode(s),
        () {
          if (File('${directory.path}/en.ass.part').existsSync()) {
            throw const DownloadCancelledGlitch();
          }
        },
      ),
      throwsA(isA<DownloadCancelledGlitch>()),
    );
    expect(directory.listSync(), isEmpty);
  });
}
