import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/live_sync/diagnostics_glitch.dart';

void main() {
  late void Function(String) original;
  late List<String> lines;
  late DateTime Function() clock;
  setUp(() {
    clock = LiveSyncDiagnosticsGlitch.now;
    original = LiveSyncDiagnosticsGlitch.sink;
    lines = [];
    LiveSyncDiagnosticsGlitch.sink = lines.add;
  });
  tearDown(() {
    LiveSyncDiagnosticsGlitch.sink = original;
    LiveSyncDiagnosticsGlitch.now = clock;
  });

  test(
    'only diagnostic codes, counts and opaque fingerprints reach the sink',
    () {
      const secret = 'private@example.com Bearer secret https://private/title';
      LiveSyncDiagnosticsGlitch.scope = secret;
      LiveSyncDiagnosticsGlitch.event(
        'pump.apply.failed',
        reason: secret,
        cursor: secret,
        request: secret,
        error: FormatException(secret),
        counts: {'queued': 288, secret: 1},
      );
      expect(lines.single, contains('reason=unknown'));
      expect(lines.single, contains('error_kind=FormatException'));
      expect(lines.single, contains('queued=288'));
      expect(lines.single, contains('cursor_hash='));
      expect(lines.single, contains('request_hash='));
      expect(lines.single, isNot(contains(secret)));
      for (final value in ['private', 'Bearer', 'https://', '@', 'secret']) {
        expect(lines.single, isNot(contains(value)));
      }
      LiveSyncDiagnosticsGlitch.event(secret);
      expect(lines, hasLength(1));
      LiveSyncDiagnosticsGlitch.event(
        'cursor.saved',
        cursor: {secret: secret},
        request: 42,
      );
      expect(lines.last, isNot(contains('cursor_hash')));
      expect(lines.last, isNot(contains(secret)));
    },
  );

  test(
    'repeated wakes are bounded, with a suppression count on the next record',
    () {
      for (var i = 0; i < 1000; i++) {
        LiveSyncDiagnosticsGlitch.event(
          'wake.deferred',
          reason: 'pumping',
          repeated: true,
        );
      }
      expect(lines, hasLength(1));
      LiveSyncDiagnosticsGlitch.event('wake.deferred', reason: 'pumping');
      expect(lines.last, contains('suppressed=999'));
    },
  );

  test('a failed diagnostic sink does not throw into synchronization', () {
    LiveSyncDiagnosticsGlitch.sink = (_) => throw StateError('disk failed');
    expect(
      () => LiveSyncDiagnosticsGlitch.event('pump.start'),
      returnsNormally,
    );
    expect(
      () => LiveSyncDiagnosticsGlitch.write('worker record'),
      returnsNormally,
    );
  });

  test(
    'a changed backlog is reported immediately despite repeat suppression',
    () {
      LiveSyncDiagnosticsGlitch.event(
        'apply.summary',
        counts: {'queued': 288, 'reading': 288},
        repeated: true,
      );
      LiveSyncDiagnosticsGlitch.event(
        'apply.summary',
        counts: {'queued': 288, 'consumed': 288},
        repeated: true,
      );
      expect(lines, hasLength(2));
      expect(lines.last, contains('consumed=288'));
      LiveSyncDiagnosticsGlitch.event(
        'apply.summary',
        counts: {'queued': 288, 'reading': 288},
        repeated: true,
      );
      expect(lines, hasLength(3));
    },
  );

  test('idle receipts are sampled but cursor transitions, starts and failures survive', () {
    var time = DateTime(2040);
    LiveSyncDiagnosticsGlitch.now = () => time;
    for (var i = 0; i < 20; i++) {
      LiveSyncDiagnosticsGlitch.event(
        'cursor.saved',
        cursor: 'same',
        counts: {'received': 0},
      );
      LiveSyncDiagnosticsGlitch.event('pump.start');
      LiveSyncDiagnosticsGlitch.event('worker.apply.start');
      LiveSyncDiagnosticsGlitch.event('pump.complete');
      LiveSyncDiagnosticsGlitch.event(
        'pump.apply.failed',
        reason: 'sync_failed',
        repeated: true,
      );
      time = time.add(const Duration(seconds: 15));
    }
    expect(lines.where((s) => s.contains('cursor.saved')), hasLength(1));
    for (final event in [
      'pump.start',
      'worker.apply.start',
      'pump.complete',
      'pump.apply.failed',
    ]) {
      expect(lines.where((s) => s.contains('$event ')), hasLength(20));
    }
    LiveSyncDiagnosticsGlitch.event(
      'cursor.saved',
      cursor: 'same',
      counts: {'received': 0},
    );
    expect(lines.last, contains('suppressed=19'));
    LiveSyncDiagnosticsGlitch.event(
      'cursor.saved',
      cursor: 'changed',
      counts: {'received': 0},
    );
    LiveSyncDiagnosticsGlitch.event(
      'cursor.saved',
      cursor: 'same',
      counts: {'received': 0},
    );
    expect(lines.where((s) => s.contains('cursor.saved')), hasLength(4));
  });
}
