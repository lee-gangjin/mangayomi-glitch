import 'package:mangayomi/services/live_sync/client_settings_glitch.dart';
import 'package:mangayomi/services/live_sync/e2ee_journal_glitch.dart';
import 'package:mangayomi/services/live_sync/local_settings_glitch.dart';
import 'package:mangayomi/services/live_sync/backup_glitch.dart';
import 'package:mangayomi/services/live_sync/request_retry_glitch.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/glitch_settings_backup_glitch.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/providers/chapter_number_notice_glitch.dart';
import 'package:mangayomi/services/novel_defaults_glitch.dart';
import 'package:collection/collection.dart';
import 'package:mangayomi/providers/browse_layout_glitch.dart';
import 'package:mangayomi/services/live_sync/title_settings_glitch.dart';
import 'package:mangayomi/services/translate/ai_api_glitch.dart';
import 'package:mangayomi/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/eval/lib.dart'
    show invalidateExtensionPreferencesGlitch;
import 'package:mangayomi/services/live_sync/extension_preferences_glitch.dart';
import 'package:mangayomi/services/live_sync/glitch_options_glitch.dart';
import 'package:mangayomi/services/live_sync/installed_extensions_glitch.dart';
import 'package:mangayomi/services/extension_repositories_glitch.dart';
import 'package:mangayomi/services/live_sync/remote_progress_glitch.dart';
import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/services/live_sync/setting_start_glitch.dart';
import 'package:mangayomi/services/live_sync/setting_entries_glitch.dart';
import 'package:mangayomi/services/live_sync/e2ee_cookies_glitch.dart';
import 'package:mangayomi/services/live_sync/e2ee_secrets_glitch.dart';
import 'package:mangayomi/services/live_sync/e2ee_devices_glitch.dart';
import 'package:mangayomi/providers/detail_visibility.dart';
import 'package:mangayomi/services/upscale/upscale_glitch.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/repositories/db.dart' as app;
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/live_sync_record_glitch.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/services/live_sync/repositories_glitch.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/live_sync/account_glitch.dart';
import 'package:mangayomi/services/live_sync/settings_glitch.dart';
import 'package:mangayomi/services/live_sync/app_settings_glitch.dart';
import 'package:mangayomi/services/http/sni_fragment_glitch.dart';
import 'package:mangayomi/services/live_sync/apply_glitch.dart';
import 'package:mangayomi/services/live_sync/codec_glitch.dart';
import 'package:mangayomi/services/live_sync/shared_source_glitch.dart';
import 'package:mangayomi/services/live_sync/cleanup_glitch.dart';
import 'package:mangayomi/repositories/live_sync_journal_glitch.dart';
import 'package:mangayomi/services/library_update_concurrency_glitch.dart';
import 'package:mangayomi/services/reader_keys_glitch.dart';
import 'package:mangayomi/services/live_sync/outbox_glitch.dart';
import 'package:mangayomi/services/live_sync/protocol_v3_glitch.dart';
import 'package:mangayomi/services/live_sync/worker_glitch.dart';
import 'package:mangayomi/services/live_sync/unsynced_glitch.dart';
import 'package:mangayomi/services/reader/reading_session_glitch.dart';
import 'package:mangayomi/services/live_sync/diagnostics_glitch.dart';
import 'package:path_provider/path_provider.dart';

part 'library_replace_runtime_glitch.dart';
part 'protocol_v3_runtime_glitch.dart';
part 'settings_runtime_glitch.dart';

class LiveSyncStatusGlitch {
  const LiveSyncStatusGlitch({
    this.connected = false,
    this.busy = false,
    this.pending = 0,
    this.conflicts = 0,
    this.lastSync,
    this.error,
    this.backup,
    this.phase,
  });
  final bool connected, busy;
  final int pending, conflicts;
  final DateTime? lastSync;
  final String? error, backup;

  final String? phase;
}

final liveSyncRuntimeProviderGlitch =
    NotifierProvider<LiveSyncRuntimeGlitch, LiveSyncStatusGlitch>(
      LiveSyncRuntimeGlitch.new,
    );

class LiveSyncRuntimeGlitch extends Notifier<LiveSyncStatusGlitch>
    with WidgetsBindingObserver {
  LiveSyncRuntimeGlitch({
    DateTime Function()? now,
    this.poll = const Duration(seconds: 15),
  }) : _now = now ?? DateTime.now;
  final Duration poll;
  final DateTime Function() _now;
  LiveSyncJournalGlitch? journal;
  LiveSyncOutboxGlitch? _outbox;
  LiveSyncWorkerGlitch? _worker;
  Future<void> _workerStopped = Future.value();
  StreamSubscription<void>? _watch;
  StreamSubscription<void>? _settingsWatch;
  StreamSubscription<void>? _extensionSettingsWatch;
  StreamSubscription<void>? _sourcesWatch;
  StreamSubscription<dynamic>? _events;
  WebSocket? _socket;
  LiveSyncSocketClientGlitch? _socketClient;
  bool _again = false;
  bool _refused = false;
  String? _remoteCursor;
  Map<String, dynamic>? _frame;
  DateTime? _lastPull;
  String? _pushCursor;
  bool _settingsLoaded = false, _applyingSettings = false;
  bool _settingsDirty = true;
  bool _repositoriesBlocked = false;
  bool _invalidRemoteRepos = false;
  Map<String, dynamic> _titleSettings = {};
  Future<void> _settingsReady = Future.value();
  bool _installingExtensions = false;
  (String, String)? _extensionAttempt;
  DateTime? _extensionRetryAt;
  bool _restorePaused = false;
  Timer? _timer, _poll, _socketRetry, _socketGrace;
  Completer<void>? _pumpDone;
  String? _adoptError;
  bool _pumping = false,
      _initializing = false,
      _foreground = true,
      _connecting = false;
  int _attempt = 0, _epoch = 0, _socketAttempt = 0;
  DateTime? _retryAt;
  LiveSyncAccountGlitch get account =>
      ref.read(liveSyncAccountProviderGlitch.notifier);

  @override
  LiveSyncStatusGlitch build() {
    WidgetsBinding.instance.addObserver(this);
    void readingChanged() {
      if (readingSessionActiveGlitch) return;
      _timer?.cancel();
      _timer = null;
      _retryAt = null;
      wake();
    }

    readingSessionGlitch.addListener(readingChanged);
    ref.listen(liveSyncAccountProviderGlitch, (before, after) {
      if (before?.session?.scope != after.session?.scope ||
          before?.liveSelected != after.liveSelected) {
        if (!_initializing) _reconcile();
      }
    });
    _listenSettings();
    ref.onDispose(() {
      WidgetsBinding.instance.removeObserver(this);
      readingSessionGlitch.removeListener(readingChanged);
      _stop();
    });
    Future.microtask(() async {
      await account.ready;
      if (ref.mounted) _reconcile();
    });
    return const LiveSyncStatusGlitch();
  }

  void _status({
    bool? connected,
    bool? busy,
    String? error,
    DateTime? synced,
    String? backup,
    String? phase,
  }) {
    if (!ref.mounted) return;
    final j = journal;
    final nextBusy = busy ?? state.busy;
    state = LiveSyncStatusGlitch(
      connected: connected ?? state.connected,
      busy: nextBusy,
      phase: nextBusy ? phase ?? state.phase : null,
      pending:
          j?.records.where().scopeKindEqualTo(j.scope, 'outbox').countSync() ??
          0,
      conflicts:
          j?.records
              .where()
              .scopeKindEqualTo(j.scope, 'conflict')
              .countSync() ??
          0,
      lastSync: synced ?? state.lastSync,
      error:
          error ??
          _adoptError ??
          (_repositoriesBlocked || _invalidRemoteRepos
              ? 'repositories_unavailable'
              : null),
      backup: backup ?? state.backup,
    );
  }

  void _stop({bool disposing = true}) {
    _repositoriesBlocked = _invalidRemoteRepos = false;
    _epoch++;
    _extensionAttempt = null;
    _adoptError = null;
    _titleSettings = {};
    _timer?.cancel();
    _timer = null;
    unawaited(_watch?.cancel());
    _watch = null;
    unawaited(_settingsWatch?.cancel());
    _settingsWatch = null;
    unawaited(_extensionSettingsWatch?.cancel());
    _extensionSettingsWatch = null;
    unawaited(_sourcesWatch?.cancel());
    _sourcesWatch = null;
    unawaited(_events?.cancel());
    _events = null;
    _closeSocket();
    _remoteCursor = null;
    _frame = null;
    _lastPull = null;
    final j = journal;
    if (j != null && identical(LiveSyncJournalGlitch.active[j.db], j)) {
      LiveSyncJournalGlitch.active.remove(j.db);
    }
    journal = null;
    E2eeVaultGlitch.bind(null);
    E2eeCookiesGlitch.pull = null;
    _cookieTimer?.cancel();
    _cookieTimer = null;
    _outbox = null;
    settingStartsGlitch.value = const {};
    final worker = _worker;
    _worker = null;
    if (worker != null) {
      _workerStopped = Future.wait([
        _workerStopped,
        worker.close().catchError((Object _) {}),
      ]).then((_) {});
    }
    _poll?.cancel();
    _poll = null;
    _socketRetry?.cancel();
    _socketRetry = null;
    _socketAttempt = 0;
    _retryAt = null;
    _attempt = 0;
  }

  void _closeSocket() {
    _socketGrace?.cancel();
    _socketGrace = null;
    unawaited(_socket?.close());
    _socket = null;
    _socketClient?.close(force: true);
    _socketClient = null;
  }

  String _cursor(LiveSyncJournalGlitch j) {
    final saved = j.getSync('control', 'cursor');
    return saved == null ? '' : jsonDecode(saved.data) as String;
  }

  void _reconcile() {
    if (_initializing || _restorePaused) return;
    final auth = ref.read(liveSyncAccountProviderGlitch);
    if (!auth.loaded) return;
    final session = auth.session;
    if (!auth.liveSelected || session == null) {
      _stop(disposing: false);
      _status(connected: false, busy: false);
      return;
    }
    if (journal?.scope == session.scope) return;
    _stop(disposing: false);
    final j = LiveSyncJournalGlitch(app.isar, session.scope);
    if (j.getSync('control', 'initialized') == null) {
      _status(connected: false, error: 'initial_sync_required');
      return;
    }
    _attach(j);
    unawaited(_pruneScopes(j));
    unawaited(_connect(j, _epoch));
    final backup = j.getSync('control', 'backup');
    if (backup != null) _status(backup: jsonDecode(backup.data) as String);
    if (conflictPolicy == null) {
      _status(connected: false, error: 'conflict_policy_required');
      return;
    }
    wake(immediate: true);
  }

  Future<void> _pruneScopes(LiveSyncJournalGlitch j) async {
    List<String> account(String scope) {
      try {
        final parts = jsonDecode(scope);
        if (parts is List && parts.length == 3) {
          return ['${parts[0]}', '${parts[1]}'];
        }
      } catch (_) {}
      return const [];
    }

    final current = account(j.scope);
    if (current.isEmpty) return;
    final dead = [
      for (final scope
          in await j.records
              .where()
              .distinctByScope()
              .scopeProperty()
              .findAll())
        if (scope != j.scope &&
            !scope.startsWith('${j.scope}/replace/') &&
            account(scope).join('\u0000') == current.join('\u0000'))
          scope,
    ];
    if (dead.isEmpty || !identical(journal, j)) return;
    await dbWriteQueue.run(
      () => j.db.writeTxnSync(() {
        for (final scope in dead) {
          if (E2eeJournalGlitch(LiveSyncJournalGlitch(j.db, scope))
              .preserveDetached()) {
            continue;
          }
          j.records.where().scopeEqualToAnyKind(scope).deleteAllSync();
        }
      }),
    );
  }

  void _attach(LiveSyncJournalGlitch j) {
    journal = j;
    E2eeVaultGlitch.bind(j.scope);
    E2eeCookiesGlitch.pull = () => _pullCookies(j);
    _settingsDirty = true;
    LiveSyncDiagnosticsGlitch.attach(j.scope);
    LiveSyncDiagnosticsGlitch.event('session.attached');
    _startPolling();
    LiveSyncJournalGlitch.active[j.db] = j;
    _worker = LiveSyncWorkerGlitch(j);
    _outbox = _sender(j);
    settingStartsGlitch.value = switch (j.getSync(
      'control',
      'setting_starts',
    )) {
      final row? => Map<String, bool>.from(jsonDecode(row.data) as Map),
      null => const {},
    };
    _settingsWatch = settingsRepository.watchLazy(j.db).listen((_) {
      if (!_pumping && identical(journal, j)) {
        _resumeExtensionInstalls(j, _epoch);
      }
      if (!_pumping && !_incognito && _outbox?.pending(1).isNotEmpty == true) {
        wake(immediate: true);
      }
      final selected = ref.read(liveSyncSettingsProviderGlitch).value;
      if (selected?.any(liveSyncSettingGroupsGlitch.contains) == true) {
        _settingsChanged();
      }
      if (_cookiesOn(j)) unawaited(_cookiesChanged(j));
    });
    if (_hasCollection(SourceSchema.name)) {
      _sourcesWatch = j.db.sources.watchLazy().listen((_) {
        liveSyncSharedSourcesChangedGlitch();
        final selected = ref.read(liveSyncSettingsProviderGlitch).value;
        if (_cookiesOn(j)) wake();
        if (j.getSync('control', 'extension_preferences') != null ||
            selected?.contains('installed_extensions') == true ||
            (account.supportsBrowsePins &&
                selected?.contains('browse_settings') == true)) {
          _settingsChanged();
          wake();
        }
      });
    }
    if (_hasCollection(SourcePreferenceSchema.name)) {
      _extensionSettingsWatch = j.db.sourcePreferences.watchLazy().listen((_) {
        if (ref
                .read(liveSyncSettingsProviderGlitch)
                .value
                ?.contains('extension_preferences') ==
            true) {
          _settingsChanged();
        }
      });
    }
    _watch = j.records
        .where()
        .scopeKindEqualTo(j.scope, 'outbox')
        .watchLazy()
        .listen((_) {
          if (!_pumping &&
              !_incognito &&
              _outbox?.pending(1).isNotEmpty == true) {
            wake();
          }
        });
  }

  bool _deltaDrain(LiveSyncJournalGlitch j) =>
      j.getSync('control', 'delta_drain')?.data == 'true' ||
      account.supportsFieldDelta &&
          j.getSync('control', 'field_delta_ready')?.data != 'true';

  Future<void> _checkDeltaSupport(LiveSyncJournalGlitch j) async {
    if (!account.supportsFieldDelta &&
        j.getSync('control', 'field_delta_ready') != null) {
      await dbWriteQueue.run(
        () => j.db.writeTxnSync(() {
          j.records.deleteByKeySync(
            j.recordKey('control', 'field_delta_ready'),
          );
        }),
      );
    }
  }

  LiveSyncOutboxGlitch _sender(LiveSyncJournalGlitch j) {
    final protocol = account.syncProtocol;
    final worker = _worker!;
    Future<Map<String, dynamic>> request(Map<String, dynamic> body) async {
      var compact =
          account.supportsCompactReceipt &&
          !_deltaDrain(j) &&
          body['cursor'] == _cursor(j);
      while (true) {
        final response = await account.request(
          j.scope,
          'push',
          method: 'POST',
          body: body,
          protocol: protocol,
          features: {
            if (compact) 'compact_receipt_v1',
            if (compact && account.supportsFieldDelta) 'field_delta_v1',
          },
        );
        await _checkDeltaSupport(j);
        final cursor = response['next_cursor'];
        final acks = response['acks'];
        final states = response['states'];
        if (acks is List &&
            acks.any((ack) => ack is Map && ack['status'] == 'invalid')) {
          _refused = true;
        }
        final ids = states is List
            ? states.whereType<Map>().map((s) => s['id']).toSet()
            : const <Object?>{};
        final accepted =
            acks is List &&
            acks.isNotEmpty &&
            acks.every(
              (ack) =>
                  ack is Map &&
                  ack['status'] == 'accepted' &&
                  (ack['state_id'] == null || ids.contains(ack['state_id'])),
            );
        final continuous =
            accepted &&
            !_deltaDrain(j) &&
            cursor is String &&
            cursor.isNotEmpty &&
            body['cursor'] == _cursor(j) &&
            response['resnapshot'] != true;
        final full = liveSyncExpandProgressGlitch(
          j,
          response,
          'states',
          allowDelta: compact && continuous,
          allowFields: account.supportsFieldDelta,
          expectedCursor: body['cursor'] as String?,
        );
        if (full != null) {
          _pushCursor = continuous ? cursor : '';
          return full;
        }
        if (!compact) throw const LiveSyncErrorGlitch('invalid_response');
        compact = false;
      }
    }

    return LiveSyncOutboxGlitch(
      j,
      request,
      protocol: protocol,
      backgroundPush: () => worker.push(protocol, request),
    );
  }

  void _startPolling() {
    _poll?.cancel();
    _poll = _foreground && journal != null
        ? Timer.periodic(poll, (_) {
            final stale =
                _lastPull == null ||
                _now().difference(_lastPull!) >= const Duration(minutes: 5);
            if (!state.connected || stale) {
              _requirePull();
              wake(immediate: true);
            }
          })
        : null;
  }

  void wake({bool immediate = false}) {
    if (journal == null ||
        _initializing ||
        !_foreground ||
        conflictPolicy == null ||
        journal!.getSync('control', 'initialized') == null) {
      LiveSyncDiagnosticsGlitch.event(
        'wake.skipped',
        reason: journal == null
            ? 'no_session'
            : _initializing
            ? 'initializing'
            : !_foreground
            ? 'background'
            : conflictPolicy == null
            ? 'conflict_policy_required'
            : 'initial_sync_required',
        repeated: true,
      );
      return;
    }
    if (_pumping) {
      LiveSyncDiagnosticsGlitch.event(
        'wake.deferred',
        reason: 'pumping',
        repeated: true,
      );
      _again = true;
      return;
    }
    _status(error: state.error);
    if (_retryAt != null && _retryAt!.isAfter(_now())) {
      LiveSyncDiagnosticsGlitch.event(
        'wake.deferred',
        reason: 'retry',
        counts: {'wait_ms': _retryAt!.difference(_now()).inMilliseconds},
        repeated: true,
      );
      _timer ??= Timer(_retryAt!.difference(_now()), () {
        _timer = null;
        wake(immediate: true);
      });
      return;
    }
    if (immediate) {
      _timer?.cancel();
      _timer = null;
      unawaited(_pump());
    } else {
      _timer ??= Timer(const Duration(milliseconds: 750), () {
        _timer = null;
        unawaited(_pump());
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    LiveSyncDiagnosticsGlitch.event(
      'lifecycle',
      reason: _foreground ? 'ready' : 'background',
      repeated: true,
    );
    if (_foreground) {
      _socketGrace?.cancel();
      _socketGrace = null;
      unawaited(account.retryStorage());
      _retryAt = null;
      E2eeCookiesGlitch.pulled = 0;
      _startPolling();
      final j = journal;
      if (j != null) unawaited(_connect(j, _epoch));
      wake(immediate: true);
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _timer?.cancel();
      _timer = null;
      _poll?.cancel();
      _poll = null;
      _socketRetry?.cancel();
      _socketRetry = null;
      _socketGrace ??= Timer(const Duration(seconds: 60), () {
        _closeSocket();
        _status(connected: false);
      });
      unawaited(_pump(background: true));
    }
  }

  bool get _incognito =>
      journal?.db.settings.getSync(227)?.incognitoMode == true;

  Future<void> _pump({bool background = false}) async {
    final j = journal;
    final attached = _outbox;
    final epoch = _epoch;
    if (_pumping ||
        _initializing ||
        j == null ||
        attached == null ||
        conflictPolicy == null ||
        j.getSync('control', 'initialized') == null) {
      return;
    }
    var outbox = attached;
    LiveSyncDiagnosticsGlitch.operation++;
    final elapsed = Stopwatch()..start();
    var phase = 'prepare';
    LiveSyncDiagnosticsGlitch.event(
      'pump.start',
      counts: {'background': background ? 1 : 0},
    );
    _pumping = true;
    final done = _pumpDone = Completer<void>();
    _again = false;
    _status(busy: true);
    try {
      await account.negotiate();
      await _checkDeltaSupport(j);
      await _checkE2ee(j, epoch);
      if (epoch != _epoch) return;
      if (j.getSync('control', 'library_replace_commit')
          case final pendingCommit?) {
        final commit = liveSyncMapGlitch(jsonDecode(pendingCommit.data));
        await account.request(
          j.scope,
          'replace-library',
          protocol: 3,
          method: 'POST',
          body: {
            'action': 'commit',
            for (final entry in commit.entries)
              if (entry.key != 'protocol') entry.key: entry.value,
          },
        );
        await _receiveReplacement(j, epoch);
        return;
      }
      if (j.getSync('control', 'library_replacement_pending') != null) {
        await _receiveReplacement(j, epoch);
        return;
      }
      await _configureReaderSettings(j);
      if (epoch != _epoch) return;
      if (liveSyncSharedSourcesDueGlitch()) {
        await dbWriteQueue.run(
          () => j.db.writeTxnSync(() => liveSyncRelinkSharedSourcesGlitch(j)),
        );
        if (epoch != _epoch) return;
      }
      final lenientPending =
          j.getSync('control', 'lenient_identity_pending')?.data == '1';
      if (!background &&
          (lenientPending || j.getSync('control', 'twin_rule') == null)) {
        await _snapshot(j, epoch);
        if (epoch != _epoch) return;
        await dbWriteQueue.run(
          () => j.db.writeTxnSync(
            () => j.records.putAllSync([
              if (lenientPending)
                j.row('control', 'lenient_identity_pending', 2),
              j.row('control', 'twin_rule', 1),
            ]),
          ),
        );
      }
      if (j.getSync('control', 'snapshot') != null) {
        await _snapshot(j, epoch);
        if (epoch != _epoch) return;
      }
      if (outbox.protocol != account.syncProtocol) {
        outbox = _outbox = _sender(j);
      }
      if (!background) await _startSettings(j, epoch);
      if (epoch != _epoch) return;
      if (_settingsDirty) await _captureSettings();
      await _prepareV3(j, epoch);
      if (epoch != _epoch) return;
      var drainedBeforePush = false;
      if (_deltaDrain(j)) {
        await _pull(j, epoch);
        if (epoch != _epoch) return;
        await _apply(j, epoch);
        if (_deltaDrain(j)) {
          _again = true;
          _status(busy: false);
          return;
        }
        drainedBeforePush = true;
      }
      if (!background) unawaited(_connect(j, epoch));
      phase = 'push';
      var pushed = 0, cursors = 0;
      for (
        var round = 0;
        !_incognito && round < (background ? 1 : 4);
        round++
      ) {
        if (epoch != _epoch) return;
        if (_refused) {
          await account.negotiate(refresh: true);
          await _checkDeltaSupport(j);
          _refused = false;
          await _configureReaderSettings(j);
          if (epoch != _epoch) return;
        }
        _pushCursor = null;
        final sent = await outbox.push();
        if (epoch != _epoch) return;
        if (_pushCursor case final cursor?) {
          pushed++;
          if (cursor.isNotEmpty) {
            cursors++;
            await dbWriteQueue.run(
              () => j.db.writeTxnSync(
                () => j.records.putSync(j.row('control', 'cursor', cursor)),
              ),
            );
            LiveSyncDiagnosticsGlitch.event('cursor.saved', cursor: cursor);
          }
        }
        if (!sent) break;
        await Future<void>.delayed(Duration.zero);
      }
      if (!background && epoch == _epoch) {
        final worker = _worker;
        if (worker != null &&
            j.getSync('control', 'ghost_chapters_repaired') == null &&
            !readingSessionActiveGlitch) {
          await worker.repairGhostChapters();
          if (epoch != _epoch) return;
        }
        phase = 'pull';
        _again = false;
        final remote = _remoteCursor;
        final frame = _frame;
        _remoteCursor = null;
        _frame = null;
        if ((drainedBeforePush && pushed == 0 ||
                pushed > 0 && pushed == cursors) &&
            (remote == null || remote.isNotEmpty && remote == _cursor(j))) {
          LiveSyncDiagnosticsGlitch.event('pull.skipped', reason: 'unchanged');
        } else if (frame == null ||
            pushed != cursors ||
            !await _stageFrame(j, frame)) {
          if (epoch != _epoch) return;
          await _pull(j, epoch);
        }
        phase = 'resolve';
        await _resolveAutomatically(j, epoch);
        phase = 'apply';
        await _apply(j, epoch);
        if (epoch == _epoch &&
            account.supportsE2eeDevices &&
            E2eeVaultGlitch.enabledFor(j.scope)) {
          try {
            Future<void> sync() =>
                e2eeVault(j).sync(skip: settingStartsGlitch.value.keys.toSet());
            await sync().onError<LiveSyncErrorGlitch>(
              (_, _) => sync(),
              test: (e) => e.code == 'e2ee_conflict',
            );
            _retryCookies();
          } catch (e) {
            if (epoch == _epoch) {
              E2eeSecretsGlitch.notice.value = e is E2eeFailureGlitch
                  ? e.code
                  : 'unavailable';
            }
          }
        }
      }
      if (epoch != _epoch) return;
      _attempt = 0;
      _retryAt = null;
      _status(busy: false, synced: _now());
      LiveSyncDiagnosticsGlitch.event(
        'pump.complete',
        counts: {'ms': elapsed.elapsedMilliseconds},
      );
    } on LiveSyncErrorGlitch catch (error) {
      LiveSyncDiagnosticsGlitch.event(
        'pump.$phase.failed',
        reason: error.code,
        error: error,
        counts: {'ms': elapsed.elapsedMilliseconds},
        repeated: true,
      );
      var failure = error;
      if (epoch == _epoch && error.code == 'library_replaced') {
        try {
          await _receiveReplacement(j, epoch);
          _retryAt = null;
          _status(busy: false, synced: _now());
          return;
        } on LiveSyncErrorGlitch catch (e) {
          failure = e;
        } catch (_) {
          failure = const LiveSyncErrorGlitch('sync_failed');
        }
      }
      if (epoch == _epoch && error.code == 'receipt_snapshot_required') {
        try {
          final saved = j.getSync('control', 'batch_v3')!;
          final id = jsonDecode(saved.data)['request']['id'];
          await _snapshot(j, epoch);
          if (epoch != _epoch) return;
          await dbWriteQueue.run(
            () => j.db.writeTxnSync(() {
              j.records.putSync(j.row('control', 'receipt_snapshot_v3', id));
            }),
          );
          _again = true;
          _retryAt = null;
          _status(busy: false);
          return;
        } catch (_) {}
      }
      if (epoch == _epoch &&
          ['cursor_expired', 'snapshot_required'].contains(error.code)) {
        try {
          await dbWriteQueue.run(
            () => j.db.writeTxnSync(() {
              j.records.deleteByKeySync(j.recordKey('control', 'batch_v3'));
            }),
          );
          await _snapshot(j, epoch);
          _again = true;
          _retryAt = null;
          _status(busy: false);
          return;
        } catch (_) {}
      }
      if (epoch == _epoch) {
        final wait =
            failure.retryAfter ??
            error.retryAfter ??
            Duration(
              milliseconds:
                  min(60000, 1000 * (1 << min(_attempt++, 6))) +
                  Random().nextInt(500),
            );
        _retryAt = _now().add(wait);
        _status(busy: false, error: failure.code);
      }
    } catch (error) {
      LiveSyncDiagnosticsGlitch.event(
        'pump.$phase.failed',
        reason: 'sync_failed',
        error: error,
        counts: {'ms': elapsed.elapsedMilliseconds},
        repeated: true,
      );
      if (epoch == _epoch) {
        _retryAt = _now().add(const Duration(seconds: 5));
        _status(busy: false, error: 'sync_failed');
      }
    } finally {
      _pumping = false;
      _pumpDone = null;
      done.complete();
      LiveSyncDiagnosticsGlitch.event(
        'pump.released',
        counts: {
          'again': _again ? 1 : 0,
          'retry': _retryAt == null ? 0 : 1,
          'ms': elapsed.elapsedMilliseconds,
        },
      );
      if (_settingsDirty) {
        _settingsDirty = false;
        _settingsChanged();
      }
      if (epoch == _epoch && _foreground) {
        _resumeExtensionInstalls(j, epoch);
        if (_worker?.failed == true) {
          _worker = LiveSyncWorkerGlitch(j);
          _outbox = _sender(j);
        }
        final pending = !_incognito && outbox.pending(1).isNotEmpty;
        if (_remoteCursor?.isNotEmpty == true && _remoteCursor == _cursor(j)) {
          _remoteCursor = null;
          _frame = null;
        }
        if (_remoteCursor != null && _retryAt == null) {
          wake(immediate: true);
        } else if (!pending &&
            _retryAt == null &&
            !readingSessionActiveGlitch &&
            (j.getSync('control', 'lenient_identity_pending') != null ||
                j.getSync('control', 'catalog_repaired')?.data != '2')) {
          unawaited(resolveAll());
        } else if (_again || pending || _retryAt != null) {
          wake(immediate: pending && _retryAt == null);
        }
      }
    }
  }

  void _requirePull() {
    _frame = null;
    _remoteCursor = '';
  }

  Future<bool> _stageFrame(
    LiveSyncJournalGlitch j,
    Map<String, dynamic> frame,
  ) async {
    if (_deltaDrain(j)) return false;
    final epoch = j.getSync('control', 'library_epoch');
    if (epoch == null ||
        frame['library_epoch'] is! String ||
        frame['library_epoch'] != jsonDecode(epoch.data) ||
        frame['from_cursor'] != _cursor(j) ||
        frame['changes'] is! List ||
        (frame['changes'] as List).isEmpty) {
      return false;
    }
    try {
      return await _worker!.stageChanges(
        {...frame, 'next_cursor': frame['cursor']},
        allowDelta: account.supportsProgressDelta || account.supportsFieldDelta,
        allowFields: account.supportsFieldDelta,
        socket: true,
      );
    } on LiveSyncErrorGlitch catch (error) {
      if (error.code != 'invalid_response') rethrow;
      return false;
    }
  }

  Future<void> _pull(LiveSyncJournalGlitch j, int epoch) async {
    for (var page = 0; page < 10; page++) {
      final cursor = _cursor(j);
      LiveSyncDiagnosticsGlitch.event(
        'pull.start',
        cursor: cursor,
        counts: {'page': page},
      );
      Map<String, dynamic>? response;
      var delta =
          (account.supportsProgressDelta || account.supportsFieldDelta) &&
          cursor.isNotEmpty &&
          !_deltaDrain(j);
      try {
        while (response == null) {
          final raw = await account.request(
            j.scope,
            'pull',
            method: 'POST',
            protocol: 3,
            features: {
              if (delta && account.supportsProgressDelta) 'progress_delta_v1',
              if (delta && account.supportsFieldDelta) 'field_delta_v1',
            },
            body: {
              'cursor': cursor,
              if (j.getSync('control', 'library_epoch') case final epoch?)
                'library_epoch': jsonDecode(epoch.data),
            },
          );
          if (epoch != _epoch) return;
          await _checkDeltaSupport(j);
          if (raw['changes'] is! List || raw['next_cursor'] is! String) {
            throw const LiveSyncErrorGlitch('invalid_response');
          }
          final staged = await _worker!.stageChanges(
            {
              ...raw,
              'from_cursor': cursor,
              '_delta_drain': raw['has_more'] == true,
              if (account.supportsFieldDelta && _deltaDrain(j))
                '_field_delta_ready': raw['has_more'] != true,
            },
            allowDelta: delta,
            allowFields: delta && account.supportsFieldDelta,
          );
          if (staged) response = raw;
          if (!delta && response == null) {
            throw const LiveSyncErrorGlitch('invalid_response');
          }
          delta = false;
        }
      } on LiveSyncErrorGlitch catch (error) {
        if (!['cursor_expired', 'snapshot_required'].contains(error.code)) {
          rethrow;
        }
        await _snapshot(j, epoch);
        return;
      }
      if (epoch != _epoch) return;
      _lastPull = _now();
      LiveSyncDiagnosticsGlitch.event(
        'pull.staged',
        cursor: response['next_cursor'],
        counts: {
          'received': (response['changes'] as List).length,
          'has_more': response['has_more'] == true ? 1 : 0,
        },
      );
      if (response['has_more'] != true) return;
      await Future<void>.delayed(Duration.zero);
    }
    wake();
  }

  Future<void> _apply(LiveSyncJournalGlitch j, int epoch) async {
    if (epoch != _epoch) return;
    await _worker!.apply();
    if (epoch != _epoch) return;
    if (_settingsDirty) await _captureSettings(afterPull: true);
    if (epoch == _epoch) await _applySettings(j, epoch);
  }

  bool _hasCollection(String name) =>
      // ignore: invalid_use_of_protected_member
      journal?.db.getCollectionByNameInternal(name) != null;

  Future<void> _checkE2ee(LiveSyncJournalGlitch j, int epoch) async {
    try {
      await E2eeSecretsGlitch.load();
      if (epoch != _epoch) return;
    } catch (_) {
      if (epoch == _epoch) E2eeSecretsGlitch.notice.value = 'storage';
      return;
    }
    if (epoch != _epoch || !account.supportsE2eeDevices) return;
    if (E2eeVaultGlitch.enabledFor(j.scope)) {
      await _markMigrated(j);
      return;
    }
  }

  Future<void> _markMigrated(LiveSyncJournalGlitch j) async {
    final archive = E2eeJournalGlitch(j);
    if (archive.migrated) return;
    await dbWriteQueue.run(() => j.db.writeTxnSync(archive.mark));
    if (identical(j, journal)) {
      E2eeSecretsGlitch.changed.value++;
    }
  }

  Timer? _cookieTimer;
  var _cookiesWoken = DateTime(0);

  bool _cookiesOn(LiveSyncJournalGlitch j) =>
      E2eeVaultGlitch.enabledFor(j.scope) &&
      ref
              .read(liveSyncSettingsProviderGlitch)
              .value
              ?.contains(extensionCookiesGroupGlitch) ==
          true;

  void _retryCookies() {
    _cookieTimer?.cancel();
    final wait = E2eeCookiesGlitch.retry;
    _cookieTimer = wait == null ? null : Timer(wait, wake);
  }

  Future<void> _pullCookies(LiveSyncJournalGlitch j) async {
    if (!_cookiesOn(j) || !account.supportsE2eeDevices) return;
    await e2eeVault(j).sync(only: extensionCookiesGroupGlitch);
    _retryCookies();
  }

  Future<void> _cookiesChanged(LiveSyncJournalGlitch j) async {
    try {
      if (!await e2eeVault(j).stampCookies()) return;
      if (_cookieTimer?.isActive == true) return;
      final wait =
          E2eeCookiesGlitch.loginRotation - _now().difference(_cookiesWoken);
      if (wait > Duration.zero) {
        _cookieTimer = Timer(wait, wake);
      } else {
        _cookiesWoken = _now();
        wake();
      }
    } on E2eeFailureGlitch catch (_) {
    } catch (error) {
      recordError(error.runtimeType, source: 'live_sync e2ee cookies');
    }
  }

  E2eeVaultGlitch e2eeVault(LiveSyncJournalGlitch j) {
    final parts = jsonDecode(j.scope) as List;
    final bound = _epoch;
    LiveSyncSessionGlitch? pairing;
    bool current() =>
        bound == _epoch &&
        identical(journal, j) &&
        account.supportsE2eeDevices &&
        (pairing == null ||
            ref.read(liveSyncAccountProviderGlitch).session?.accessToken ==
                pairing!.accessToken);
    return E2eeVaultGlitch(
      E2eeDeviceGlitch(
        parts[0] as String,
        parts[1] as String,
        parts[2] as String,
        (path, body) {
          if (!current()) throw const E2eeFailureGlitch('session');
          if (path == 'reset' && pairing == null) {
            throw const E2eeFailureGlitch('session');
          }
          if (path == 'request' || path == 'challenge') {
            pairing = ref.read(liveSyncAccountProviderGlitch).session;
            if (pairing?.scope != j.scope) {
              throw const E2eeFailureGlitch('session');
            }
          }
          final response = pairing == null
              ? account.request(
                  j.scope,
                  'e2ee-fresh/$path',
                  method: 'POST',
                  body: body,
                )
              : account.pairingRequest(pairing!, path, body);
          return response.then((response) async {
            if (!current()) throw const E2eeFailureGlitch('session');
            if (path == 'state' && response['unchanged'] == true) {
              return response;
            }
            if (path == 'commit' ||
                path == 'reset' ||
                path == 'state' &&
                    E2eeSnapshotGlitch(response).generation > 0) {
              await _markMigrated(j);
            } else if (path == 'state' && E2eeJournalGlitch(j).migrated) {
              throw const E2eeFailureGlitch('rollback');
            }
            return response;
          });
        },
        supportsStateKnown: account.supportsE2eeStateKnown,
      ),
      j.scope,
      ref,
      current,
      sessionWrite: (action) => account.withSecretSession(j.scope, action),
    );
  }

  final settingStartsGlitch = ValueNotifier<Map<String, bool>>(const {});

  Future<void> _saveSettingStarts(
    LiveSyncJournalGlitch j,
    Map<String, bool> starts,
  ) {
    settingStartsGlitch.value = starts;
    return dbWriteQueue.run(
      () => j.db.writeTxnSync(
        () => j.records.putSync(j.row('control', 'setting_starts', starts)),
      ),
    );
  }

  Future<void> cancelSettingStart(String group) async {
    final j = journal;
    if (j == null || !settingStartsGlitch.value.containsKey(group)) return;
    await _saveSettingStarts(j, {...settingStartsGlitch.value}..remove(group));
  }

  Future<void> _startSettings(LiveSyncJournalGlitch j, int epoch) async {
    if (readingSessionActiveGlitch) return;
    if (j.getSync('control', 'settings_menu_v2') == null &&
        settingStartsGlitch.value.isNotEmpty) {
      await ref.read(liveSyncSettingsProviderGlitch.future);
      if (epoch != _epoch) throw const LiveSyncErrorGlitch('session_changed');
      final starts = {...settingStartsGlitch.value};
      if (ref.read(liveSyncSettingsProviderGlitch.notifier).legacySelection) {
        for (final entry in liveSyncSelectionParentsGlitch.entries) {
          if (starts[entry.value] case final direction?) {
            starts.putIfAbsent(entry.key, () => direction);
          }
        }
      }
      await dbWriteQueue.run(
        () => j.db.writeTxnSync(() {
          j.records.putAllSync([
            j.row('control', 'setting_starts', starts),
            j.row('control', 'settings_menu_v2', true),
          ]);
        }),
      );
      settingStartsGlitch.value = starts;
    }
    Map<String, dynamic>? server;
    while (settingStartsGlitch.value.isNotEmpty) {
      final MapEntry(key: group, value: preferServer) =
          settingStartsGlitch.value.entries.first;
      final encrypted = const {
        'assistant',
        'ai_api',
        'extension_cookies',
      }.contains(group);
      await _settingsReady;
      if (preferServer && !encrypted) {
        server ??= await fetchLiveSyncSettingsGlitch(
          (body) => account.request(
            j.scope,
            'snapshot',
            protocol: account.syncProtocol,
            method: 'POST',
            body: {
              for (final entry in body.entries)
                if (entry.key != 'id') entry.key: entry.value,
            },
          ),
          settingsOnly: account.supportsSnapshotKinds,
          refreshSettingsOnly: () async {
            if (account.supportsSnapshotKinds) {
              await account.negotiate(refresh: true);
            }
            return account.supportsSnapshotKinds;
          },
        );
        if (epoch != _epoch) throw const LiveSyncErrorGlitch('session_changed');
        if (settingStartsGlitch.value[group] != preferServer) continue;
        await _applySettings(j, epoch, only: {group}, server: server);
      }
      if (epoch != _epoch) throw const LiveSyncErrorGlitch('session_changed');
      if (settingStartsGlitch.value[group] != preferServer) continue;
      await dbWriteQueue.run(
        () => j.db.writeTxnSync(() {
          if (!preferServer &&
              (group == 'extension_preferences' ||
                  group == 'installed_extensions')) {
            final pending = j.getSync(
              'control',
              group == 'installed_extensions' ? pendingExtensionsGlitch : group,
            );
            if (pending != null) j.records.deleteSync(pending.id);
          }
          if (group == 'browse_settings') {
            j.records.putSync(j.row('control', 'repositories_migrated', true));
          }
          prepareLiveSyncSettingStartGlitch(j, group);
        }),
      );
      await ref
          .read(liveSyncSettingsProviderGlitch.notifier)
          .select(group, true);
      if (epoch != _epoch) throw const LiveSyncErrorGlitch('session_changed');
      if (E2eeVaultGlitch.enabledFor(j.scope) && encrypted) {
        try {
          if (!account.supportsE2eeDevices) return;
          await e2eeVault(j).sync(only: group, preferServer: preferServer);
        } catch (_) {
          E2eeSecretsGlitch.notice.value = 'unavailable';
          return;
        }
      }
      if (settingStartsGlitch.value[group] == preferServer) {
        await _saveSettingStarts(
          j,
          {...settingStartsGlitch.value}..remove(group),
        );
      }
    }
  }

  Future<void> enableSetting(String group, {required bool preferServer}) async {
    final j = journal;
    if (j == null) throw const LiveSyncErrorGlitch('initial_sync_required');
    await _saveSettingStarts(j, {
      ...settingStartsGlitch.value,
      group: preferServer,
    });
    await _pumpIdle();
    if (_pumping || _initializing || !identical(j, journal)) return;
    final epoch = _epoch;
    _pumping = true;
    final done = _pumpDone = Completer<void>();
    _status(busy: true);
    try {
      await _startSettings(j, epoch);
      await _captureSettings();
    } catch (_) {
    } finally {
      _pumping = false;
      done.complete();
      if (identical(_pumpDone, done)) _pumpDone = null;
      if (_settingsDirty) {
        _settingsDirty = false;
        _settingsChanged();
      }
      if (epoch == _epoch) {
        _status(busy: false);
        wake(immediate: true);
      }
    }
  }

  Future<void> _connect(LiveSyncJournalGlitch j, int epoch) async {
    if (_connecting ||
        _socket != null ||
        _socketRetry != null ||
        !_foreground) {
      return;
    }
    _connecting = true;
    await LiveSyncDiagnosticsGlitch.ready;
    final client = LiveSyncSocketClientGlitch();
    var attached = false;
    var fieldDelta = false, fallback = false;
    try {
      await account.negotiate();
      if (epoch != _epoch) return;
      await _checkDeltaSupport(j);
      if (_deltaDrain(j)) return;
      final session = await account.eventSession(j.scope);
      if (epoch != _epoch) return;
      final uri = liveSyncEventsUriGlitch(session.server);
      await _checkDeltaSupport(j);
      fieldDelta = account.supportsFieldDelta && !_deltaDrain(j);
      final socket = await WebSocket.connect(
        uri.toString(),
        headers: {
          'Authorization': 'Bearer ${session.accessToken}',
          if (account.supportsSocketChanges)
            'X-Live-Sync-Features': [
              'lenient_identity',
              'ws_changes_v1',
              if (account.supportsProgressDelta && !_deltaDrain(j))
                'progress_delta_v1',
              if (fieldDelta) 'field_delta_v1',
            ].join(','),
        },
        compression: CompressionOptions.compressionOff,
        customClient: client,
        maxPayloadLength: account.supportsSocketChanges ? 128 * 1024 : 4096,
      ).timeout(const Duration(seconds: 10));
      if (epoch != _epoch || !_foreground) {
        await socket.close();
        return;
      }
      _socket = socket..pingInterval = const Duration(seconds: 30);
      _socketClient = client;
      attached = true;
      _events = socket.listen(
        (message) {
          if (epoch != _epoch ||
              message is! String ||
              message.length > 128 * 1024) {
            LiveSyncDiagnosticsGlitch.event(
              'events.ignored',
              reason: epoch != _epoch ? 'session_changed' : 'invalid_response',
              repeated: true,
            );
            return;
          }
          try {
            final body = liveSyncMapGlitch(jsonDecode(message));
            if (body['type'] == 'ready' || body['type'] == 'changed') {
              _socketAttempt = 0;
              _status(connected: true);
              final cursor = body['cursor'];
              final current =
                  cursor is String && cursor.isNotEmpty && cursor == _cursor(j);
              if (!current) {
                if (_remoteCursor == null &&
                    body['type'] == 'changed' &&
                    account.supportsSocketChanges &&
                    cursor is String &&
                    cursor.isNotEmpty &&
                    body['changes'] is List) {
                  _frame = body;
                  _remoteCursor = cursor;
                } else if (_remoteCursor == null) {
                  _remoteCursor = cursor is String ? cursor : '';
                } else if (_remoteCursor != cursor) {
                  _requirePull();
                }
                if (_pumping) return;
              }
              if (current && _outbox?.pending(1).isEmpty == true) {
                LiveSyncDiagnosticsGlitch.event(
                  'events.ignored',
                  reason: 'unchanged',
                  repeated: true,
                );
                return;
              }
              LiveSyncDiagnosticsGlitch.event(
                'events.received',
                reason: body['type'] as String,
                repeated: true,
              );
              wake(immediate: true);
            } else {
              LiveSyncDiagnosticsGlitch.event(
                'events.ignored',
                reason: 'other',
                repeated: true,
              );
            }
          } catch (error) {
            LiveSyncDiagnosticsGlitch.event(
              'events.failed',
              reason: 'sync_failed',
              error: error,
              repeated: true,
            );
            unawaited(socket.close());
          }
        },
        onError: (_) {},
        onDone: () {
          client.close(force: true);
          if (epoch == _epoch && identical(_socket, socket)) {
            _socket = null;
            _socketClient = null;
            _status(connected: false);
            _retrySocket(j, epoch);
          }
        },
      );
    } catch (error) {
      LiveSyncDiagnosticsGlitch.event(
        'events.failed',
        reason: 'events_unavailable',
        error: error,
        repeated: true,
      );
      client.close(force: true);
      if (epoch == _epoch && _foreground) {
        if (fieldDelta &&
            error is WebSocketException &&
            const {400, 422}.contains(error.httpStatusCode)) {
          try {
            await account.negotiate(refresh: true);
            await _checkDeltaSupport(j);
            fallback = !account.supportsFieldDelta;
          } catch (_) {}
        }
        if (error is WebSocketException && error.httpStatusCode == 401) {
          try {
            await account.eventSession(j.scope, refresh: true);
          } catch (_) {}
        }
        _status(connected: false, error: 'events_unavailable');
        if (!fallback) _retrySocket(j, epoch);
      }
    } finally {
      if (!attached) client.close(force: true);
      _connecting = false;
      if (fallback && epoch == _epoch && _foreground) {
        unawaited(_connect(j, epoch));
      }
    }
  }

  void _retrySocket(LiveSyncJournalGlitch j, int epoch) {
    if (epoch != _epoch || !_foreground || _socketRetry != null) return;
    _socketRetry = Timer(
      Duration(
        milliseconds:
            min(60000, 1000 * (1 << min(_socketAttempt++, 6))) +
            Random().nextInt(500),
      ),
      () {
        _socketRetry = null;
        if (epoch == _epoch && _foreground) {
          _requirePull();
          unawaited(_connect(j, epoch));
          wake(immediate: true);
        }
      },
    );
  }

  Future<RemoteChapterProgressGlitch?> chapterProgressGlitch(
    int chapterId,
  ) async {
    final j = journal;
    if (j == null) return null;
    wake(immediate: true);
    try {
      await _pumpDone?.future.timeout(const Duration(seconds: 20));
    } catch (_) {}
    return identical(j, journal)
        ? pendingChapterProgressGlitch(j, chapterId)
        : null;
  }

  Future<void> pauseForRestore() async {
    _restorePaused = true;
    final session = ref.read(liveSyncAccountProviderGlitch).session;
    final j =
        journal ??
        (session == null
            ? null
            : LiveSyncJournalGlitch(app.isar, session.scope));
    _stop(disposing: false);
    await _pumpDone?.future;
    await _workerStopped;
    if (j != null) {
      await dbWriteQueue.run(
        () => j.db.writeTxnSync(() {
          for (final row
              in j.records
                  .where()
                  .scopeKindEqualTo(j.scope, 'outbox')
                  .findAllSync()) {
            row.kind = 'parked';
            row.key = j.recordKey('parked', '${row.id}');
            j.records.putSync(row);
          }
          for (final kind in [
            'local',
            'remote',
            'server',
            'mapping',
            'apply',
            'staging',
          ]) {
            j.records.where().scopeKindEqualTo(j.scope, kind).deleteAllSync();
          }
          j.records.deleteByKeySync(j.recordKey('control', 'initialized'));
          j.records.deleteByKeySync(j.recordKey('control', 'snapshot'));
          j.records.deleteByKeySync(j.recordKey('control', 'batch_v3'));
          j.records.deleteByKeySync(
            j.recordKey('control', 'receipt_snapshot_v3'),
          );
        }),
      );
    }
    _status(connected: false, busy: false, error: 'initial_sync_required');
  }

  bool get initializing => _initializing;

  Future<void> _pumpIdle() async {
    while (_pumpDone != null) {
      await _pumpDone!.future;
    }
  }

  Future<Map<String, int>?> preview() async {
    await _pumpIdle();
    final session = ref.read(liveSyncAccountProviderGlitch).session;
    if (session == null || _initializing || _pumping) return null;
    _status(busy: true);
    try {
      final remote = await account.request(session.scope, 'summary');
      if (remote['library_works'] is! int || remote['read_chapters'] is! int) {
        throw const LiveSyncErrorGlitch('invalid_response');
      }
      final localWorks = await app.isar.mangas
          .filter()
          .favoriteEqualTo(true)
          .not()
          .isLocalArchiveEqualTo(true)
          .count();
      final localRead = await app.isar.chapters
          .filter()
          .isReadEqualTo(true)
          .group((q) => q.archivePathIsNull().or().archivePathEqualTo(''))
          .count();
      _status(busy: false);
      return {
        'local_works': localWorks,
        'local_read': localRead,
        'remote_works': remote['library_works'] as int,
        'remote_read': remote['read_chapters'] as int,
      };
    } on LiveSyncErrorGlitch catch (error) {
      _status(busy: false, error: error.code);
      return null;
    }
  }

  bool get initialized {
    final session = ref.read(liveSyncAccountProviderGlitch).session;
    return session != null &&
        LiveSyncJournalGlitch(
              app.isar,
              session.scope,
            ).getSync('control', 'initialized') !=
            null;
  }

  String? get conflictPolicy {
    final session = ref.read(liveSyncAccountProviderGlitch).session;
    if (session == null) return null;
    final row = LiveSyncJournalGlitch(
      app.isar,
      session.scope,
    ).getSync('control', 'conflict_policy');
    final value = row == null ? null : jsonDecode(row.data);
    return value == 'local' || value == 'server' ? value as String : null;
  }

  Future<void> chooseConflictPolicy(bool preferLocal) async {
    final session = ref.read(liveSyncAccountProviderGlitch).session;
    if (session == null || _pumping || _initializing) return;
    final j = LiveSyncJournalGlitch(app.isar, session.scope);
    await dbWriteQueue.run(
      () => j.db.writeTxnSync(() {
        j.records.putSync(
          j.row('control', 'conflict_policy', preferLocal ? 'local' : 'server'),
        );
      }),
    );
    await account.selectLive(true);
    _reconcile();
    _status();
    wake(immediate: true);
  }

  Future<void> _resolveAutomatically(LiveSyncJournalGlitch j, int epoch) async {
    final preferLocal = conflictPolicy == 'local';
    final ids = await j.records
        .where()
        .scopeKindEqualTo(j.scope, 'conflict')
        .idProperty()
        .findAll();
    ids.sort();
    for (var start = 0; start < ids.length; start += 32) {
      if (epoch != _epoch) return;
      await dbWriteQueue.run(
        () => j.db.writeTxnSync(() {
          for (final row
              in j.records
                  .getAllSync(ids.skip(start).take(32).toList())
                  .whereType<LiveSyncRecordGlitch>()) {
            final data = liveSyncMapGlitch(jsonDecode(row.data));
            if (data['reason'] == 'protocol_migration_review') continue;
            if (E2eeJournalGlitch(j).separate(row, data)) continue;
            final rejected = data['conflicts'] as List?;
            final event = liveSyncMapGlitch(data['event']);
            if (rejected == null || rejected.isEmpty) {
              row.kind = 'excluded';
              row.key = j.recordKey('excluded', row.entity);
              j.records.putSync(row);
              continue;
            }
            if (event['missing_work_retry'] != true &&
                rejected.every(
                  (entry) => entry['ack']['reason'] == 'missing_work',
                )) {
              if (event['deleted'] == true) {
                j.records.deleteSync(row.id);
                continue;
              }
              final current = _localObject(j, data['local'] as String);
              if (current != null) j.captureDependenciesSync(current);
              final parent = j.getSync(
                'server',
                'work/${event['after']['mangaId']}',
              );
              if (parent != null &&
                  jsonDecode(parent.data)['deleted'] == false) {
                final key = data['local'] as String;
                final after = current == null
                    ? liveSyncMapGlitch(event['after'])
                    : LiveSyncJournalGlitch.value(current);
                final values = LiveSyncCodecGlitch(j)
                    .fields(key, after, liveSyncMapGlitch(event['basis']));
                final id = liveSyncIDGlitch();
                final retry = j.row('outbox', data['local'] as String, event)
                  ..key = j.recordKey('outbox', id);
                j.records.putSync(retry);
                event['id'] = id;
                event['after'] = after;
                event['missing_work_retry'] = true;
                event['mutations'] = [
                  for (var i = 0; i < (event['mutations'] as List).length; i++)
                    {
                      ...liveSyncMapGlitch(event['mutations'][i]),
                      if (event['mutations'][i]['operation'] == 'set' &&
                          values.containsKey(event['mutations'][i]['field']))
                        'value': values[event['mutations'][i]['field']],
                      'id': '$id-$i',
                      'device_seq': '${retry.id * 1024 + i + 1}',
                    },
                ];
                retry.data = jsonEncode(event);
                retry.sealed = true;
                j.records.putSync(retry);
                j.records.deleteSync(row.id);
              }
              continue;
            }
            if (!rejected.every((entry) {
              final ack = liveSyncMapGlitch(entry['ack']);
              return liveSyncMapGlitch(ack['state']).isNotEmpty &&
                  (ack['status'] == 'stale_deleted' ||
                      (ack['status'] == 'conflict' &&
                          [
                            'base_revision',
                            'stale_sequence',
                            'stale_read_generation',
                          ].contains(ack['reason'])));
            })) {
              continue;
            }
            _resolveChange(
              j,
              row,
              local: preferLocal && event['automatic_rebase'] != true,
              automatic: true,
            );
          }
        }),
      );
      await Future<void>.delayed(Duration.zero);
    }
    if (epoch != _epoch) return;
    await dbWriteQueue.run(
      () => j.db.writeTxnSync(
        () => liveSyncRetryKnownMediaGlitch(j, (key) => _localObject(j, key)),
      ),
    );
  }

  List<LiveSyncRecordGlitch> get conflicts =>
      journal?.records
          .where()
          .scopeKindEqualTo(journal!.scope, 'conflict')
          .limit(100)
          .findAllSync() ??
      [];

  int get excludedCount =>
      journal?.records
          .where()
          .scopeKindEqualTo(journal!.scope, 'excluded')
          .countSync() ??
      0;

  Object? _localObject(LiveSyncJournalGlitch j, String key) {
    if (key == 'settings/glitch') return _settingsValue();
    if (key == 'settings/reader') return j.db.settings.getSync(227);
    final id = int.tryParse(key.split('/').last);
    if (id == null) return null;
    return switch (key.split('/').first) {
      'work' => j.db.mangas.getSync(id),
      'chapter' => j.db.chapters.getSync(id),
      'history' => j.db.historys.getSync(id),
      'category' => j.db.categorys.getSync(id),
      'settings' => j.db.settings.getSync(227),
      _ => null,
    };
  }

  String? get cleanupBackup {
    final saved = journal?.getSync('control', 'cleanup_backup');
    return saved == null ? null : jsonDecode(saved.data) as String;
  }

  Future<bool> cleanup(LiveSyncCleanupPlanGlitch plan) async {
    final j = journal;
    if (j == null ||
        (plan.chapters.isEmpty &&
            plan.histories.isEmpty &&
            plan.staleRecords.isEmpty)) {
      return false;
    }
    if (_pumping || _initializing) {
      _status(error: 'cleanup_busy');
      return false;
    }
    final epoch = _epoch;
    _initializing = true;
    _status(busy: true);
    try {
      final cleaner = LiveSyncCleanupGlitch(j);
      final directory = Directory(
        '${(await getApplicationSupportDirectory()).path}/live_sync_backups',
      );
      await directory.create(recursive: true);
      final path =
          '${directory.path}/before_cleanup_${_now().microsecondsSinceEpoch}.isar';
      await dbWriteQueue.run(() async {
        if (epoch != _epoch ||
            cleaner.signature(plan) != cleaner.signature(cleaner.preview())) {
          throw const LiveSyncErrorGlitch('cleanup_changed');
        }
        await j.db.copyToFile(path);
        if (epoch != _epoch) throw const LiveSyncErrorGlitch('cleanup_changed');
        j.db.writeTxnSync(() {
          cleaner.delete(plan);
          j.records.putSync(j.row('control', 'cleanup_backup', path));
        });
      });
      return true;
    } on LiveSyncErrorGlitch catch (error) {
      if (epoch == _epoch) _status(error: error.code);
      return false;
    } catch (_) {
      if (epoch == _epoch) _status(error: 'cleanup_failed');
      return false;
    } finally {
      _initializing = false;
      if (epoch == _epoch) {
        _status(busy: false, error: state.error);
        wake(immediate: true);
      }
      _reconcile();
    }
  }

  Future<void> adoptServer() => start(replace: true, preferLocal: false);

  Future<void> adoptLocal() => _replaceServerLibrary();

  Future<void> dismissUnsynced(Set<int> rows, bool report) async {
    final j = journal;
    if (j == null) return;
    await dbWriteQueue.run(
      () => j.db.writeTxnSync(() {
        for (final row in j.records.getAllSync(rows.toList()).nonNulls) {
          if (row.scope == j.scope &&
              (row.kind == 'excluded' || row.kind == 'conflict')) {
            j.records.deleteSync(row.id);
          }
        }
        if (report) {
          j.records.deleteByKeySync(
            j.recordKey('control', 'library_replace_failure'),
          );
        }
      }),
    );
  }

  Future<void> resolveAll({Set<int>? only}) async {
    if (only != null) await _pumpIdle();
    final j = journal;
    if (j == null || _pumping || _initializing || conflictPolicy == null) {
      return;
    }
    final epoch = _epoch;
    _initializing = true;
    _status(busy: true);
    try {
      if (j.getSync('control', 'catalog_repaired')?.data != '2' &&
          !readingSessionActiveGlitch) {
        final directory = await getApplicationSupportDirectory();
        if (epoch != _epoch) return;
        await _worker!.repairCatalog(
          '${directory.path}/live_sync_backups/before_catalog_repair_${_now().microsecondsSinceEpoch}.isar',
        );
      }
      if (j.getSync('control', 'ghost_chapters_repaired') == null &&
          !readingSessionActiveGlitch) {
        await _worker!.repairGhostChapters();
        if (epoch != _epoch) return;
      }
      await _pull(j, epoch);
      if (epoch != _epoch) return;
      final ids = [
        ...await j.records
            .where()
            .scopeKindEqualTo(j.scope, 'excluded')
            .idProperty()
            .findAll(),
        ...await j.records
            .where()
            .scopeKindEqualTo(j.scope, 'conflict')
            .idProperty()
            .findAll(),
      ].where((id) => only == null || only.contains(id)).toList();
      final retried = <String>{};
      for (var start = 0; start < ids.length; start += 32) {
        if (epoch != _epoch) return;
        await dbWriteQueue.run(
          () => j.db.writeTxnSync(() {
            for (final row
                in j.records
                    .getAllSync(ids.skip(start).take(32).toList())
                    .nonNulls) {
              liveSyncRetryRowGlitch(
                j,
                row,
                retried,
                (key) => _localObject(j, key),
              );
            }
          }),
        );
        await Future<void>.delayed(Duration.zero);
      }
      if (only == null &&
          j.getSync('control', 'lenient_identity_pending')?.data == '2') {
        await dbWriteQueue.run(
          () => j.db.writeTxnSync(
            () => j.records.deleteByKeySync(
              j.recordKey('control', 'lenient_identity_pending'),
            ),
          ),
        );
      }
      await _resolveAutomatically(j, epoch);
      await _apply(j, epoch);
    } on LiveSyncErrorGlitch catch (error) {
      if (epoch == _epoch) _status(error: error.code);
    } catch (_) {
      if (epoch == _epoch) _status(error: 'sync_failed');
    } finally {
      _initializing = false;
      if (epoch == _epoch) {
        _status(busy: false, error: state.error);
        wake(immediate: true);
      }
      _reconcile();
    }
  }

  Future<void> resolve(
    LiveSyncRecordGlitch conflict, {
    required bool local,
    bool readd = false,
  }) async {
    final j = journal;
    if (j == null || _pumping || _initializing) return;
    try {
      await dbWriteQueue.run(
        () => j.db.writeTxnSync(() {
          _resolveChange(j, conflict, local: local, readd: readd);
        }),
      );
      _status();
      wake(immediate: true);
    } on LiveSyncErrorGlitch catch (error) {
      _status(error: error.code);
    }
  }

  void _resolveChange(
    LiveSyncJournalGlitch j,
    LiveSyncRecordGlitch conflict, {
    required bool local,
    bool readd = false,
    bool automatic = false,
  }) {
    final data = liveSyncMapGlitch(jsonDecode(conflict.data));
    if (E2eeJournalGlitch(j).separate(conflict, data)) return;
    final key = data['local'] as String;
    final original = liveSyncMapGlitch(data['event']);
    final target = key.startsWith('history/')
        ? 'chapter/${liveSyncMapGlitch(original['after'])['chapterId']}'
        : key;
    final saved = j.getSync('server', target);
    if (saved == null) {
      if (!local) {
        j.records.deleteSync(conflict.id);
        return;
      }
      throw const LiveSyncErrorGlitch('missing_remote_state');
    }
    final server = liveSyncMapGlitch(jsonDecode(saved.data));
    if (automatic &&
        (server['deleted'] == true ||
            LiveSyncApplyGlitch(j).hasPending(target))) {
      local = false;
    }
    if (local) {
      if (server['deleted'] == true && !readd) {
        throw const LiveSyncErrorGlitch('stale_deleted');
      }
      final eventID = liveSyncIDGlitch();
      final event = <String, dynamic>{
        ...original,
        'id': eventID,
        'basis': server,
        'predecessor': null,
        if (automatic) 'automatic_rebase': true,
      };
      final row = j.row('outbox', key, event)
        ..key = j.recordKey('outbox', eventID);
      j.records.putSync(row);
      final fields = liveSyncMapGlitch(server['fields']);
      final mutations = <Map<String, dynamic>>[];
      final generation = server['deleted'] == true
          ? '${BigInt.parse(server['generation'] as String) + BigInt.one}'
          : server['generation'];
      if (server['deleted'] == true) {
        mutations.add({
          'entity': server['entity'],
          'generation': server['generation'],
          if (server['work_generation'] != null)
            'work_generation': server['work_generation'],
          'field': 'lifecycle',
          'base_revision': server['lifecycle_revision'],
          'operation': 'readd',
        });
      }
      final rejected = data['conflicts'] as List?;
      final desired = rejected == null || server['deleted'] == true
          ? LiveSyncCodecGlitch(j)
                .fields(key, liveSyncMapGlitch(original['after']), server)
          : <String, dynamic>{
              for (final entry in rejected)
                if (!automatic ||
                    (entry['ack']['status'] == 'conflict' &&
                        entry['ack']['reason'] == 'base_revision' &&
                        entry['mutation']['operation'] == 'set' &&
                        entry['mutation']['generation'] ==
                            server['generation'] &&
                        entry['mutation']['work_generation'] ==
                            server['work_generation'] &&
                        (entry['mutation']['field'] != 'read_state' ||
                            entry['mutation']['value']['generation'] ==
                                server['read_generation'])))
                  entry['mutation']['field'] as String:
                      entry['mutation']['value'],
            };
      for (final entry in desired.entries) {
        if (entry.key == 'lifecycle') continue;
        Object? value = entry.value;
        if (entry.key == 'read_state') {
          value = {
            ...liveSyncMapGlitch(value),
            'generation': server['deleted'] == true
                ? '${BigInt.parse(server['read_generation'] as String) + BigInt.one}'
                : server['read_generation'],
          };
        }
        mutations.add({
          'entity': server['entity'],
          'generation': generation,
          if (server['work_generation'] != null)
            'work_generation': server['work_generation'],
          'field': entry.key,
          'base_revision': server['deleted'] == true
              ? '0'
              : liveSyncMapGlitch(fields[entry.key])['revision'] ?? '0',
          'operation': 'set',
          'value': value,
        });
      }
      for (var i = 0; i < mutations.length; i++) {
        mutations[i]['id'] = '$eventID-$i';
        mutations[i]['device_seq'] = '${row.id * 1024 + i + 1}';
      }
      event['mutations'] = mutations;
      row.data = jsonEncode(event);
      row.sealed = true;
      j.records.putSync(row);
    } else {
      j.records.putSync(j.row('apply', target, server));
    }
    if (automatic) {
      j.records.putSync(j.row('superseded', key, data));
    }
    j.records.deleteSync(conflict.id);
  }

  Future<void> start({required bool replace, required bool preferLocal}) async {
    if (preferLocal && !replace) {
      await adoptLocal();
      return;
    }
    await _pumpIdle();
    final session = ref.read(liveSyncAccountProviderGlitch).session;
    if (_initializing || _pumping || session == null) {
      _status(
        error: _adoptError = session == null ? 'unauthorized' : 'sync_running',
      );
      return;
    }
    _initializing = true;
    _restorePaused = false;
    _stop(disposing: false);
    final j = LiveSyncJournalGlitch(app.isar, session.scope);
    _attach(j);
    final epoch = _epoch;
    _status(busy: true);
    try {
      final info = await retryLiveSyncReadGlitch(
        () => account.request(j.scope, 'info'),
        active: () => epoch == _epoch,
      );
      if (info['protocol'] != liveSyncProtocolGlitch ||
          info['sync_ready'] != true) {
        throw const LiveSyncErrorGlitch('incompatible_server');
      }
      await _settingsReady;
      await _checkE2ee(j, epoch);
      if (_settingsFailed) {
        throw const LiveSyncErrorGlitch('settings_unavailable');
      }
      await account.selectLive(true);
      if (!ref.read(liveSyncAccountProviderGlitch).liveSelected) {
        throw const LiveSyncErrorGlitch('sync_running');
      }
      final directory = Directory(
        '${(await getApplicationSupportDirectory()).path}/live_sync_backups',
      );
      await directory.create(recursive: true);
      _status(phase: 'backup');
      final backup = await _worker!.backup(
        directory.path,
        glitchSettings: await backupGlitchSettingsGlitch(),
      );
      await dbWriteQueue.run(
        () => j.db.writeTxnSync(
          () => j.records.putSync(j.row('control', 'backup', backup)),
        ),
      );
      _status(busy: true, backup: backup);
      j.seeding = true;
      _status(phase: 'seed');
      try {
        await _seed(
          j,
          merge: !replace,
          epoch: epoch,
          preferLocalSettings: preferLocal && !replace,
        );
      } finally {
        j.seeding = false;
      }
      _status(phase: 'snapshot:0');
      await _snapshot(j, epoch);
      _status(phase: 'apply');
      if (replace) {
        await _replaceLocal(j, epoch);
        await dbWriteQueue.run(
          () => j.db.writeTxnSync(() {
            j.records.putSync(j.row('control', 'repositories_migrated', true));
          }),
        );
      }
      await _apply(j, epoch);
      if (epoch != _epoch) {
        throw const LiveSyncErrorGlitch('initial_sync_cancelled');
      }
      await dbWriteQueue.run(
        () => j.db.writeTxnSync(() {
          j.records.putSync(
            j.row(
              'control',
              'conflict_policy',
              preferLocal ? 'local' : 'server',
            ),
          );
          j.records.putSync(j.row('control', 'initialized', true));
          j.records.putSync(j.row('control', 'twin_rule', 1));
          if (!preferLocal) {
            j.captureSync(_settingsValue(), force: true);
          }
        }),
      );
      _status(busy: false);
      try {
        await pruneLiveSyncBackupsGlitch(backup);
      } catch (e, st) {
        recordError(e, stack: st, source: 'live_sync backup cleanup');
      }
    } on LiveSyncErrorGlitch catch (error) {
      if (error.code == 'library_replaced') {
        try {
          await _receiveReplacement(j, epoch);
        } catch (_) {
          _status(busy: false, error: _adoptError = 'sync_failed');
        }
      } else {
        _status(busy: false, error: _adoptError = error.code);
      }
    } catch (e, st) {
      recordError(e, stack: st, source: 'live_sync initial');
      _status(busy: false, error: _adoptError = 'initial_sync_failed');
    } finally {
      _initializing = false;
      if (j.getSync('control', 'initialized') != null) wake(immediate: true);
    }
  }

  Future<void> _configureReaderSettings(LiveSyncJournalGlitch j) async {
    final grouped = account.supportsExtendedSettings;
    final lenient = account.supportsLenientIdentity;
    final clientSettings = account.supportsClientSettings;
    if (j.groupedReaderSettings == grouped &&
        j.lenientIdentities == lenient &&
        j.clientSettings == clientSettings) {
      return;
    }
    final upgraded =
        lenient &&
        !j.lenientIdentities &&
        j.getSync('control', 'cursor') != null;
    await dbWriteQueue.run(
      () => j.db.writeTxnSync(() {
        j.records.putSync(j.row('control', 'grouped_reader_settings', grouped));
        j.records.putSync(j.row('control', 'client_settings', clientSettings));
        j.records.putSync(j.row('control', 'lenient_identity', lenient));
        if (upgraded) {
          j.records.putSync(j.row('control', 'lenient_identity_pending', 1));
        }
      }),
    );
  }

  Future<void> _seed(
    LiveSyncJournalGlitch j, {
    required bool merge,
    required int epoch,
    required bool preferLocalSettings,
  }) async {
    if (epoch != _epoch) return;
    await _configureReaderSettings(j);
    if (account.supportsTitleReaderSettings) {
      _titleSettings = await readTitleSettingsGlitch(
        j,
        groups: ref.read(liveSyncSettingsProviderGlitch).requireValue,
      );
      if (epoch != _epoch) return;
    }
    await _worker!.seed(
      merge: merge,
      settings: _settingsValue(),
      preferLocalSettings: preferLocalSettings,
    );
  }

  Future<void> _snapshot(
    LiveSyncJournalGlitch j,
    int epoch, {
    bool replacement = false,
  }) async {
    LiveSyncDiagnosticsGlitch.event('snapshot.start');
    final protocol = account.syncProtocol;
    var saved = j.getSync('control', 'snapshot');
    if (saved != null &&
        (jsonDecode(saved.data)['protocol'] ?? 2) != protocol) {
      await dbWriteQueue.run(
        () => j.db.writeTxnSync(() {
          j.records
              .where()
              .scopeKindEqualTo(j.scope, 'staging')
              .deleteAllSync();
          j.records.deleteSync(saved!.id);
        }),
      );
      saved = null;
    }
    var progress = saved == null
        ? <String, dynamic>{
            'id': liveSyncIDGlitch(),
            'page': '',
            'protocol': protocol,
          }
        : liveSyncMapGlitch(jsonDecode(saved.data));
    if (progress['downloaded'] == true) {
      await _promoteSnapshot(j, epoch, progress);
      return;
    }
    var pages = 0;
    var restarts = 0;
    while (epoch == _epoch) {
      await dbWriteQueue.run(
        () => j.db.writeTxnSync(
          () => j.records.putSync(j.row('control', 'snapshot', progress)),
        ),
      );
      Map<String, dynamic> response;
      try {
        response = await retryLiveSyncReadGlitch(
          () => account.request(
            j.scope,
            'snapshot',
            protocol: account.syncProtocol,
            method: 'POST',
            body: {if (progress['page'] != '') 'page': progress['page']},
          ),
          active: () => epoch == _epoch,
        );
      } on LiveSyncErrorGlitch catch (error) {
        if (!['snapshot_expired', 'invalid_page'].contains(error.code) ||
            ++restarts > 2) {
          rethrow;
        }
        LiveSyncDiagnosticsGlitch.event('snapshot.restart', reason: error.code);
        await dbWriteQueue.run(
          () => j.db.writeTxnSync(
            () => j.records
                .where()
                .scopeKindEqualTo(j.scope, 'staging')
                .deleteAllSync(),
          ),
        );
        progress = {'id': liveSyncIDGlitch(), 'page': '', 'protocol': protocol};
        continue;
      }
      if (epoch != _epoch) return;
      if (response['items'] is! List ||
          response['cursor'] is! String ||
          response['next_page'] is! String) {
        throw const LiveSyncErrorGlitch('invalid_response');
      }
      final libraryEpoch = response['library_epoch'] as String? ?? '';
      final storedEpoch = j.getSync('control', 'library_epoch');
      if (!replacement &&
          libraryEpoch.isNotEmpty &&
          (storedEpoch != null &&
              jsonDecode(storedEpoch.data) != libraryEpoch)) {
        LiveSyncDiagnosticsGlitch.event(
          'snapshot.epoch_mismatch',
          reason: 'library_replaced',
        );
        throw const LiveSyncErrorGlitch('library_replaced');
      }
      progress = {
        'protocol': protocol,
        'sequence': response['sequence'],
        'library_epoch': libraryEpoch,
        'id': progress['id'],
        'page': response['next_page'],
        'cursor': response['cursor'],
        'downloaded': response['next_page'] == '',
      };
      _status(phase: 'snapshot:${++pages}');
      await _worker!.stageSnapshot(response, progress);
      if (response['next_page'] == '') {
        await _promoteSnapshot(j, epoch, progress);
        return;
      }
      await Future<void>.delayed(Duration.zero);
    }
  }

  Future<void> _promoteSnapshot(
    LiveSyncJournalGlitch j,
    int epoch,
    Map<String, dynamic> progress,
  ) async {
    if (epoch == _epoch) {
      await _worker!.promoteSnapshot(progress);
      LiveSyncDiagnosticsGlitch.event(
        'snapshot.promoted',
        cursor: progress['cursor'],
      );
    }
  }

  Future<void> _replaceLocal(LiveSyncJournalGlitch j, int epoch) async {
    if (epoch == _epoch) await _worker!.replaceLocal();
  }
}

class LiveSyncSocketClientGlitch implements HttpClient {
  final _client = HttpClient();
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    final request = await _client.openUrl(method, url);
    request.followRedirects = false;
    request.headers.set(HttpHeaders.userAgentHeader, liveSyncUserAgentGlitch);
    return request;
  }

  @override
  void close({bool force = false}) => _client.close(force: force);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> pauseLiveSyncForRestoreGlitch(Ref ref) async {
  final account = ref.read(liveSyncAccountProviderGlitch.notifier);
  await account.ready;
  if (ref.read(liveSyncAccountProviderGlitch).liveSelected) {
    await ref.read(liveSyncRuntimeProviderGlitch.notifier).pauseForRestore();
  }
}
