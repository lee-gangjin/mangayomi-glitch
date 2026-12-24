import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/glitch/services/library_update_concurrency_glitch.dart';

Manga manga(int id, int sourceId) => Manga(
  id: id,
  source: 'source$sourceId',
  author: '',
  artist: '',
  genre: const [],
  imageUrl: '',
  lang: 'ko',
  link: '/work/$id',
  name: 'work $id',
  status: Status.unknown,
  description: '',
  sourceId: sourceId,
);

void main() {
  test('runs up to the limit at once and at most two per source', () async {
    final list = [for (var i = 1; i <= 9; i++) manga(i, (i - 1) ~/ 3 + 1)];
    final gates = <int, Completer<void>>{};
    final activePerSource = <int, int>{};
    var active = 0, peak = 0, peakPerSource = 0;
    final order = <int>[];
    final progress = <(int, int, int)>[];
    final run = runLibraryUpdateGlitch(
      mangaList: list,
      concurrency: 4,
      cancelled: () => false,
      onProgress: (d, f, t) => progress.add((d, f, t)),
      update: (m) {
        order.add(m.id!);
        active++;
        activePerSource[m.sourceId!] = (activePerSource[m.sourceId!] ?? 0) + 1;
        peak = peak < active ? active : peak;
        for (final v in activePerSource.values) {
          peakPerSource = peakPerSource < v ? v : peakPerSource;
        }
        final gate = gates[m.id!] = Completer<void>();
        return gate.future.whenComplete(() {
          active--;
          activePerSource[m.sourceId!] = activePerSource[m.sourceId!]! - 1;
        });
      },
    );
    await Future<void>.delayed(Duration.zero);
    expect(order, [1, 2, 4, 5]);
    for (final id in [1, 2, 4, 5, 3, 6, 7, 8, 9]) {
      gates[id]?.complete();
      await Future<void>.delayed(Duration.zero);
    }
    final failures = await run;
    expect(failures, isEmpty);
    expect(peak, 4);
    expect(peakPerSource, 2);
    expect(order.toSet(), {1, 2, 3, 4, 5, 6, 7, 8, 9});
    expect(progress.last, (9, 0, 9));
  });

  test('failures are collected and cancel stops starting new work', () async {
    final list = [for (var i = 1; i <= 6; i++) manga(i, i)];
    var cancelled = false;
    final started = <int>[];
    final failures = await runLibraryUpdateGlitch(
      mangaList: list,
      concurrency: 2,
      cancelled: () => cancelled,
      update: (m) async {
        started.add(m.id!);
        await Future<void>.delayed(const Duration(milliseconds: 5));
        if (m.id == 2) {
          cancelled = true;
          throw StateError('boom');
        }
      },
    );
    expect(failures.map((f) => f.mangaId), [2]);
    expect(failures.single.error, contains('boom'));
    expect(started.length, lessThanOrEqualTo(3));
    expect(started, isNot(contains(6)));
  });

  test('single source drains in order without exceeding its cap', () async {
    var next = 0, running = 0, peak = 0;
    final failures = await runLibraryUpdateGlitch(
      mangaList: [for (var i = 0; i < 5000; i++) manga(i, 1)],
      concurrency: 3,
      cancelled: () => false,
      update: (m) async {
        expect(m.id, next++);
        if (++running > peak) peak = running;
        await Future<void>.value();
        running--;
      },
    );
    expect(failures, isEmpty);
    expect((peak, next), (2, 5000));
  });

  test('a concurrency of one keeps the list order', () async {
    final list = [for (var i = 1; i <= 5; i++) manga(i, 1)];
    final order = <int>[];
    await runLibraryUpdateGlitch(
      mangaList: list,
      concurrency: 1,
      cancelled: () => false,
      update: (m) async {
        order.add(m.id!);
        await Future<void>.delayed(Duration.zero);
      },
    );
    expect(order, [1, 2, 3, 4, 5]);
  });

  test('the config store round-trips and clamps bad values', () async {
    final dir = Directory.systemTemp.createTempSync('library_update');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = LibraryUpdateConfigStoreGlitch(() async => dir);
    expect(await store.load(), LibraryUpdateConfigGlitch.defaults);
    await store.save(
      const LibraryUpdateConfigGlitch(concurrency: 4, perSource: 1),
    );
    final loaded = await store.load();
    expect((loaded.concurrency, loaded.perSource), (4, 1));
    final clamped = LibraryUpdateConfigGlitch.fromJson({
      'concurrency': 99,
      'per_source': 0,
    });
    expect((clamped.concurrency, clamped.perSource), (5, 1));
    final bad = LibraryUpdateConfigGlitch.fromJson({'concurrency': 'x'});
    expect((bad.concurrency, bad.perSource), (3, 2));
  });
}
