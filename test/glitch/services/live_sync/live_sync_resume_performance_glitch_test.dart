import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/services/live_sync/apply_glitch.dart';
import 'package:mangayomi/services/live_sync/diagnostics_glitch.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'live_sync_traffic_reduction_glitch_test.dart'
    show LiveSyncTrafficHarnessGlitch;

void main() {
  const enabled = bool.fromEnvironment('LIVE_SYNC_RESUME_BENCH');
  if (!enabled) return;
  final binding = LiveTestWidgetsFlutterBinding.ensureInitialized()
    ..framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  PackageInfo.setMockInitialValues(
    appName: 'Glitch',
    packageName: 'test',
    version: '1.2.3',
    buildNumber: '45',
    buildSignature: '',
  );
  const count = int.fromEnvironment(
    'LIVE_SYNC_RESUME_COUNT',
    defaultValue: 2500,
  );
  const repeats = int.fromEnvironment(
    'LIVE_SYNC_RESUME_REPEATS',
    defaultValue: 3,
  );
  for (final snapshot in [false, true]) {
    for (var repeat = 0; repeat < repeats; repeat++) {
      testWidgets(
        'resume ${snapshot ? 'expired_snapshot' : 'incremental'} $repeat',
        (tester) async {
          final h = LiveSyncTrafficHarnessGlitch()..liveData = true;
          await h.start('resume_${snapshot}_$repeat');
          final apply = LiveSyncApplyGlitch(h.journal);
          final source = jsonEncode([
            'dart',
            'https://example.com/repo',
            '1',
            'ko',
          ]);
          final states = <Map<String, dynamic>>[];
          h.db.writeTxnSync(() {
            apply.map({
              'kind': 'work',
              'source_key': source,
              'url': '/work',
            }, 'work/${h.work.id}');
            apply.remember(h.work);
            for (var i = 0; i < count; i++) {
              final chapter = i == 0
                  ? h.chapter
                  : Chapter(
                      mangaId: h.work.id,
                      name: 'Chapter $i',
                      url: '/chapter/$i',
                      lastPageRead: '1',
                    );
              h.db.chapters.putSync(chapter);
              final entity = {
                'kind': 'chapter',
                'source_key': source,
                'work_url': '/work',
                'url': chapter.url,
              };
              final state = <String, dynamic>{
                'id': 'chapter-$i',
                'entity': entity,
                'generation': '1',
                'work_generation': '1',
                'read_generation': '1',
                'lifecycle_revision': '1',
                'revision': '1',
                'deleted': false,
                'fields': {
                  'metadata': {
                    'revision': '1',
                    'value': {
                      'name': 'Chapter $i',
                      'description': List.filled(128, 'synthetic').join(' '),
                    },
                  },
                  'bookmark': {'revision': '1', 'value': false},
                  'progress': {
                    'revision': '1',
                    'value': {'kind': 'page', 'position': 1, 'total': 40},
                  },
                },
              };
              final local = 'chapter/${chapter.id}';
              apply.map(entity, local);
              apply.remember(chapter);
              h.journal.records.putAllSync([
                h.journal.row('server', local, state),
                h.journal.row('remote', local, state),
              ]);
              states.add({
                ...state,
                'revision': '${i + 2}',
                'fields': {
                  ...state['fields'] as Map,
                  'progress': {
                    'revision': '${i + 2}',
                    'value': {'kind': 'page', 'position': 17, 'total': 40},
                  },
                },
              });
            }
            h.journal.records.putSync(h.journal.row('control', 'cursor', '1'));
          });
          h.revision = count + 1;
          for (var start = 0; start < states.length; start += 1000) {
            final page = states.skip(start).take(1000).toList();
            final more = start + page.length < states.length;
            if (snapshot) {
              h.snapshotWirePages.add(
                jsonEncode({
                  'items': page,
                  'cursor': '${count + 1}',
                  'sequence': '0',
                  'library_epoch': 'epoch',
                  'next_page': more ? '${start + page.length}' : '',
                }),
              );
            } else {
              h.pullWirePages.add(
                jsonEncode({
                  'changes': [
                    for (final state in page)
                      start == 0
                          ? {
                              ...state,
                              'delta': true,
                              'fields': {
                                'progress':
                                    (state['fields'] as Map)['progress'],
                              },
                            }
                          : state,
                  ],
                  'next_cursor': '${start + page.length + 1}',
                  'has_more': more,
                }),
              );
            }
          }
          final bytes = [
            ...h.pullWirePages,
            ...h.snapshotWirePages,
          ].fold<int>(0, (n, page) => n + utf8.encode(page).length);
          h.cursorExpired = snapshot;
          h.responseDelay = const Duration(milliseconds: 20);
          final scroll = ScrollController(), input = TextEditingController();
          var builds = 0, notifications = 0;
          final stream = h.db.chapters
              .where()
              .mangaIdEqualToAnyIsRead(h.work.id)
              .watch(fireImmediately: true)
              .map((rows) {
                notifications++;
                return rows;
              });
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: Column(
                  children: [
                    TextField(controller: input),
                    Expanded(
                      child: StreamBuilder<List<Chapter>>(
                        stream: stream,
                        builder: (context, data) {
                          builds++;
                          final rows = data.data ?? [];
                          return ListView.builder(
                            controller: scroll,
                            itemCount: rows.length,
                            itemExtent: 48,
                            itemBuilder: (context, i) =>
                                Text('${rows[i].name} ${rows[i].lastPageRead}'),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 200));
          final frames = <FrameTiming>[], gaps = <int>[], inputDelays = <int>[];
          final diagnostics = <String>[];
          final sink = LiveSyncDiagnosticsGlitch.sink;
          final watch = Stopwatch()..start();
          LiveSyncDiagnosticsGlitch.sink = (line) =>
              diagnostics.add('${watch.elapsedMicroseconds}: $line');
          var last = 0, inputs = 0;
          void timing(List<FrameTiming> batch) => frames.addAll(batch);
          binding.addTimingsCallback(timing);
          final heartbeat = Timer.periodic(const Duration(milliseconds: 8), (
            _,
          ) {
            final now = watch.elapsedMicroseconds;
            gaps.add(now - last);
            last = now;
          });
          final interaction = Timer.periodic(const Duration(milliseconds: 32), (
            _,
          ) {
            inputs++;
            input.text = 'synthetic $inputs';
            if (scroll.hasClients && scroll.position.maxScrollExtent > 0) {
              scroll.jumpTo((inputs * 37) % scroll.position.maxScrollExtent);
            }
            final submitted = watch.elapsedMicroseconds;
            SchedulerBinding.instance.addPostFrameCallback(
              (_) => inputDelays.add(watch.elapsedMicroseconds - submitted),
            );
            SchedulerBinding.instance.scheduleFrame();
          });
          final beforePulls = h.pulls;
          h.runtime.wake(immediate: true);
          await h.waitFor(
            () =>
                h.pulls > beforePulls &&
                h.pullWirePages.isEmpty &&
                h.snapshotWirePages.isEmpty &&
                !h.status.busy,
            timeout: const Duration(minutes: 3),
          );
          final elapsed = watch.elapsedMilliseconds;
          heartbeat.cancel();
          interaction.cancel();
          binding.removeTimingsCallback(timing);
          LiveSyncDiagnosticsGlitch.sink = sink;
          expect(h.cursor, '${count + 1}');
          expect(
            h.db.chapters.where().findAllSync().every(
              (c) => c.lastPageRead == '17',
            ),
            true,
          );
          expect(input.text, startsWith('synthetic '));
          Map<String, dynamic> stats(List<int> values) {
            values.sort();
            return {
              'samples': values.length,
              'p99_ms': values.isEmpty
                  ? 0
                  : values[(values.length * .99).floor()] / 1000,
              'max_ms': values.isEmpty ? 0 : values.last / 1000,
              'over16_ratio': values.isEmpty
                  ? 0
                  : values.where((v) => v > 16667).length / values.length,
              'over50': values.where((v) => v > 50000).length,
            };
          }

          debugPrintSynchronously(
            'RESUME_METRIC ${jsonEncode({'scenario': snapshot ? 'expired_snapshot' : 'incremental', 'repeat': repeat, 'chapters': count, 'elapsed_ms': elapsed, 'response_bytes': bytes, 'requests': h.pulls - beforePulls, 'notifications': notifications, 'builds': builds, 'input_events': inputs, 'heartbeat': stats(gaps), 'input_to_frame': stats(inputDelays), 'frame_total': stats(frames.map((f) => f.totalSpan.inMicroseconds).toList()), 'frame_build': stats(frames.map((f) => f.buildDuration.inMicroseconds).toList()), 'worker': diagnostics.where((s) => s.contains('worker.') || s.contains('apply.summary') || s.contains('pull.staged') || s.contains('decoded') || s.contains('expanded') || s.contains('pump.complete')).toList()})}',
          );
          await tester.pumpWidget(const SizedBox.shrink());
          scroll.dispose();
          input.dispose();
        },
        timeout: const Timeout(Duration(minutes: 5)),
      );
    }
  }
}
