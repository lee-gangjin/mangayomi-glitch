import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:package_info_plus/package_info_plus.dart';

class LiveSyncDiagnosticsGlitch {
  static void Function(String) sink = AppLogger.log;
  static DateTime Function() now = DateTime.now;
  static final _recent = <String, (DateTime, int, String)>{};
  static int operation = 0;
  static String? _device;
  static String _version = 'unknown';
  static String get version => _version;
  static Future<void>? _ready;
  static Future<void> get ready => _ready ?? Future.value();
  static set scope(String value) => _device = fingerprint(value);

  static void attach(String scope) {
    LiveSyncDiagnosticsGlitch.scope = scope;
    _ready = PackageInfo.fromPlatform()
        .then((info) {
          final version = '${info.version}+${info.buildNumber}';
          if (RegExp(r'^\d{1,5}\.\d{1,5}\.\d{1,5}\+\d{1,10}$')
              .hasMatch(version)) {
            _version = version;
          }
          event('session.attached');
        })
        .catchError((Object _) {});
  }

  static const reasons = {
    'no_session',
    'initializing',
    'background',
    'conflict_policy_required',
    'initial_sync_required',
    'pumping',
    'retry',
    'ready',
    'changed',
    'other',
    'reading',
    'pending_local',
    'pending_children',
    'missing_work',
    'missing_work_mapping',
    'duplicate',
    'missing_local_source',
    'missing_local_work',
    'missing_local_chapter',
    'missing_local_identity',
    'invalid_identity',
    'identity_changed',
    'local_change_too_large',
    'identity_conflict',
    'stale_deleted',
    'base_revision',
    'stale_sequence',
    'stale_read_generation',
    'protocol_migration_review',
    'unknown',
    'network_error',
    'invalid_response',
    'sync_failed',
    'outbox_changed',
    'cursor_expired',
    'snapshot_required',
    'receipt_snapshot_required',
    'library_replaced',
    'snapshot_expired',
    'invalid_page',
    'invalid_cursor',
    'batch_too_large',
    'invalid_batch',
    'request_too_large',
    'mutation_id_reused',
    'batch_sequence',
    'batch_id_reused',
    'unauthorized',
    'rate_limited',
    'busy',
    'unavailable',
    'request_failed',
    'incompatible_server',
    'reading_active',
    'session_changed',
    'settings_unavailable',
    'repositories_unavailable',
    'events_unavailable',
    'unchanged',
    'empty',
    'invalid_field',
    'invalid_progress',
    'missing_remote_state',
    'replacement_dependency_missing',
    'replacement_local_changed',
    'replacement_local_invalid',
    'secure_storage',
  };

  static String fingerprint(String value) =>
      sha256.convert(utf8.encode(value)).toString().substring(0, 12);

  static void write(String line) {
    try {
      sink(line);
    } catch (_) {}
  }

  static void event(
    String event, {
    String? reason,
    Map<String, int> counts = const {},
    Object? cursor,
    Object? request,
    Object? error,
    bool repeated = false,
  }) {
    try {
      const events = {
        'session.attached',
        'response.decoded',
        'delta.expanded',
        'wake.skipped',
        'wake.deferred',
        'lifecycle',
        'pump.start',
        'pump.complete',
        'pump.released',
        'pump.prepare.failed',
        'pump.push.failed',
        'pump.pull.failed',
        'pump.resolve.failed',
        'pump.apply.failed',
        'events.received',
        'events.ignored',
        'events.failed',
        'pull.start',
        'pull.staged',
        'pull.skipped',
        'cursor.saved',
        'apply.queued',
        'apply.summary',
        'push.idle',
        'push.send',
        'push.failed',
        'push.committed',
        'snapshot.start',
        'snapshot.restart',
        'snapshot.epoch_mismatch',
        'snapshot.promoted',
        'settings.start',
        'settings.complete',
        'settings.deferred',
        'unsynced.summary',
        'write.wait',
        'write.acquired',
      };
      final worker = event.split('.');
      if (!events.contains(event) &&
          !(worker.length == 3 &&
              worker[0] == 'worker' &&
              const {
                'push',
                'backup',
                'seed',
                'apply',
                'replace',
                'repair',
                'repair_ghosts',
                'changes',
                'snapshot',
                'promote',
                'close',
              }.contains(worker[1]) &&
              const {
                'queued',
                'start',
                'complete',
                'failed',
              }.contains(worker[2]))) {
        return;
      }
      const keys = {
        'ms',
        'wait_ms',
        'background',
        'again',
        'retry',
        'page',
        'received',
        'has_more',
        'rows',
        'mutations',
        'queued',
        'consumed',
        'accepted',
        'conflict',
        'stale_deleted',
        'invalid',
        'unchanged',
        'total',
        'command',
      };
      final safeReason = reason == null
          ? null
          : reasons.contains(reason)
          ? reason
          : 'unknown';
      final errorType = error?.runtimeType.toString();
      final safeType =
          const {
            'TypeError',
            '_TypeError',
            'FormatException',
            'StateError',
            'IsarError',
            'FileSystemException',
            'LiveSyncErrorGlitch',
            'TimeoutException',
          }.contains(errorType)
          ? errorType
          : 'other';
      final safeCounts = {
        for (final entry in counts.entries)
          if (keys.contains(entry.key) || reasons.contains(entry.key))
            entry.key: entry.value,
      };
      final stateCounts = Map.of(safeCounts)
        ..remove('ms')
        ..remove('command')
        ..remove('wait_ms');
      final routine =
          (const {
                'cursor.saved',
                'pull.staged',
                'apply.queued',
                'apply.summary',
                'push.idle',
                'settings.deferred',
                'pump.released',
              }.contains(event) &&
              (safeReason == null || safeReason == 'empty') &&
              stateCounts.values.every((n) => n == 0)) ||
          (worker.length == 3 &&
              worker[0] == 'worker' &&
              const {'push', 'changes', 'apply'}.contains(worker[1]) &&
              const {'queued', 'complete'}.contains(worker[2]));
      final key = '$event/$safeReason/$safeType';
      final signature =
          '${event.endsWith('.summary') || routine ? jsonEncode(stateCounts) : ''}'
          '${routine && cursor is String ? fingerprint(cursor) : ''}';
      final time = now();
      final previous = _recent[key];
      if ((repeated || routine) &&
          !event.endsWith('.failed') &&
          previous != null &&
          previous.$3 == signature &&
          time.difference(previous.$1) <
              (routine
                  ? const Duration(minutes: 5)
                  : const Duration(seconds: 30))) {
        _recent[key] = (previous.$1, previous.$2 + 1, signature);
        return;
      }
      if (_recent.length >= 64) _recent.remove(_recent.keys.first);
      _recent[key] = (time, 0, signature);
      write(
        'LiveSync $event op=$operation'
        ' version=$_version'
        '${_device == null ? '' : ' device=$_device'}'
        '${safeReason == null ? '' : ' reason=$safeReason'}'
        '${error == null ? '' : ' error_kind=$safeType'}'
        '${cursor is! String ? '' : ' cursor_hash=${fingerprint(cursor)}'}'
        '${request is! String ? '' : ' request_hash=${fingerprint(request)}'}'
        '${previous == null || previous.$2 == 0 ? '' : ' suppressed=${previous.$2}'}'
        '${safeCounts.entries.map((e) => ' ${e.key}=${e.value}').join()}',
      );
    } catch (_) {}
  }
}
