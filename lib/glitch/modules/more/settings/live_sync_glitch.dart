import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/glitch/services/live_sync/share_groups_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/e2ee_secrets_glitch.dart';
import 'package:mangayomi/utils/platform_utils.dart';

import 'live_sync_qr_glitch.dart';

import 'package:mangayomi/glitch/services/live_sync/e2ee_devices_glitch.dart';

import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:mangayomi/glitch/services/live_sync/account_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/runtime_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/settings_glitch.dart';
import 'package:mangayomi/glitch/modules/more/settings/live_sync_works_glitch.dart';
import 'package:mangayomi/glitch/modules/more/settings/live_sync_traffic_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/cleanup_glitch.dart';
import 'package:mangayomi/glitch/services/live_sync/unsynced_glitch.dart';
import 'package:mangayomi/modules/widgets/error_state.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/glitch/services/live_sync/device_name_glitch.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:mangayomi/eval/model/m_bridge.dart';

part 'live_sync_devices_glitch.dart';
part 'live_sync_e2ee_glitch.dart';
part 'live_sync_unsynced_glitch.dart';

Future<bool> _openPasskeyBrowserGlitch(Uri url) => launchUrl(
  url,
  mode: Platform.isAndroid || Platform.isIOS
      ? LaunchMode.inAppBrowserView
      : LaunchMode.externalApplication,
);

Future<void> _closePasskeyBrowserGlitch() async {
  try {
    if ((Platform.isAndroid || Platform.isIOS) &&
        await supportsCloseForLaunchMode(LaunchMode.inAppBrowserView)) {
      await closeInAppWebView();
    }
  } catch (_) {}
}

class LiveSyncScreenGlitch extends ConsumerStatefulWidget {
  const LiveSyncScreenGlitch({super.key});
  @override
  ConsumerState<LiveSyncScreenGlitch> createState() =>
      _LiveSyncScreenGlitchState();
}

class _LiveSyncScreenGlitchState extends ConsumerState<LiveSyncScreenGlitch> {
  final _server = TextEditingController(text: defaultLiveSyncServerGlitch);
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  bool _register = false;
  String? _notice;
  bool _passkeyWaiting = false;
  Uri? _passkeyUri;
  final _qrKey = GlobalKey();
  LiveSyncAccountGlitch? _passkeyAccount;
  bool get ko => context.koGlitch;
  String tr(String korean, String english) => ko ? korean : english;
  LiveSyncAccountGlitch get account =>
      ref.read(liveSyncAccountProviderGlitch.notifier);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await account.ready;
      if (!mounted) return;
      final session = ref.read(liveSyncAccountProviderGlitch).session;
      if (session != null) {
        _server.text = session.server;
        _email.text = session.email;
        await account.refreshDevices();
      }
    });
  }

  @override
  void dispose() {
    _passkeyAccount?.cancelPasskey();
    for (final controller in [_server, _email, _password, _confirmation]) {
      controller.dispose();
    }
    super.dispose();
  }

  String errorText(String code) => _liveSyncErrorTextGlitch(code, ko);

  Future<void> _renameAccount() async {
    var username = ref.read(liveSyncAccountProviderGlitch).session!.email;
    var password = '';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => ShioriDialog(
        title: tr('아이디 변경', 'Change username'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                initialValue: username,
                autocorrect: false,
                decoration: InputDecoration(
                  labelText: tr('새 아이디', 'New username'),
                ),
                onChanged: (value) => username = value,
              ),
              TextField(
                obscureText: true,
                autocorrect: false,
                decoration: InputDecoration(
                  labelText: tr('현재 비밀번호', 'Current password'),
                ),
                onChanged: (value) => password = value,
              ),
            ],
          ),
        ),
        actions: [
          ShioriButton.quiet(
            autofocus: isTv,
            onPressed: () => Navigator.pop(context, false),
            label: tr('취소', 'Cancel'),
          ),
          ShioriButton(
            onPressed: () => Navigator.pop(context, true),
            label: tr('변경', 'Change'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await account.renameAccount(username, password);
    if (!mounted) return;
    if (ref.read(liveSyncAccountProviderGlitch).error == null) {
      setState(() => _notice = tr('아이디를 변경했습니다.', 'Username changed.'));
    }
  }

  Future<void> _changePassword() async {
    var current = '', next = '', confirmation = '';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => ShioriDialog(
        title: tr('비밀번호 변경', 'Change password'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final field in [
                (tr('현재 비밀번호', 'Current password'), (v) => current = v),
                (tr('새 비밀번호', 'New password'), (v) => next = v),
                (
                  tr('새 비밀번호 확인', 'Confirm new password'),
                  (v) => confirmation = v,
                ),
              ])
                TextField(
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(labelText: field.$1),
                  onChanged: field.$2,
                ),
              const SizedBox(height: 8),
              Text(
                tr(
                  '15자 이상. 다른 기기 로그인 유지.',
                  'At least 15 characters. Other devices stay signed in.',
                ),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        actions: [
          ShioriButton.quiet(
            autofocus: isTv,
            onPressed: () => Navigator.pop(context, false),
            label: tr('취소', 'Cancel'),
          ),
          ShioriButton(
            onPressed: () => Navigator.pop(context, true),
            label: tr('변경', 'Change'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    if (next.runes.length < 15) {
      setState(() => _notice = errorText('invalid_password'));
      return;
    }
    if (next != confirmation) {
      setState(
        () => _notice = tr('새 비밀번호 불일치.', 'New passwords do not match.'),
      );
      return;
    }
    await account.changePassword(current, next);
    if (!mounted) return;
    if (ref.read(liveSyncAccountProviderGlitch).error == null) {
      setState(() => _notice = tr('비밀번호를 변경했습니다.', 'Password changed.'));
    }
  }

  Widget _overview(String scope) {
    final provider = liveSyncOverviewProviderGlitch(scope);
    final overview = ref.watch(provider);
    final data = overview.value;
    final numbers = NumberFormat.decimalPattern(ko ? 'ko' : 'en');
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${tr('서버 버전', 'Server version')} · ${data?.version ?? '—'}',
                  ),
                ),
                IconButton(
                  tooltip: tr('통계 새로고침', 'Refresh statistics'),
                  onPressed: () {
                    if (!overview.isLoading) ref.invalidate(provider);
                  },
                  icon: const Icon(Symbols.refresh_rounded),
                ),
              ],
            ),
            SizedBox(
              height: 2,
              child: overview.isLoading && data == null
                  ? const ShioriProgressBar(height: 2)
                  : null,
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final item in [
                  (tr('라이브러리 작품', 'Library works'), data?.works),
                  (tr('동기화된 회차', 'Synced chapters'), data?.chapters),
                  (tr('읽은 회차', 'Read chapters'), data?.read),
                ])
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Column(
                        children: [
                          Text(
                            item.$2 == null ? '—' : numbers.format(item.$2),
                            style: Theme.of(context).textTheme.titleLarge,
                            textAlign: TextAlign.center,
                          ),
                          Text(
                            item.$1,
                            style: Theme.of(context).textTheme.bodySmall,
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            if (overview.hasError)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  tr('통계를 불러오지 못했습니다.', 'Could not load statistics.'),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _authenticate(bool register) async {
    setState(() => _notice = null);
    if (_server.text.trim().isEmpty) _server.text = defaultLiveSyncServerGlitch;
    if (register && _password.text != _confirmation.text) {
      setState(
        () => _notice = tr('비밀번호가 일치하지 않습니다.', 'Passwords do not match.'),
      );
      return;
    }
    final device = await ref.read(liveSyncDeviceNameProviderGlitch.future);
    if (!mounted) return;
    if (register) {
      await account.register(
        _server.text,
        _email.text,
        _password.text,
        device: device,
      );
    } else {
      await account.login(_server.text, _email.text, _password.text, device);
    }
    if (!mounted) return;
    if (ref.read(liveSyncAccountProviderGlitch).session != null) {
      _password.clear();
      _confirmation.clear();
    }
  }

  Future<void> _authenticatePasskey() async {
    final device = await ref.read(liveSyncDeviceNameProviderGlitch.future);
    if (!mounted) return;
    if (_server.text.trim().isEmpty) _server.text = defaultLiveSyncServerGlitch;
    final server = _server.text;
    final qr = isTv;
    final auth = account;
    _passkeyAccount = auth;
    setState(() {
      _notice = null;
      _passkeyWaiting = true;
    });
    try {
      await auth.loginWithPasskey(
        server,
        device,
        openBrowser: (url) async {
          if (!mounted) return false;
          if (!qr) {
            return _openPasskeyBrowserGlitch(url);
          }
          setState(() => _passkeyUri = url);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            final qrContext = _qrKey.currentContext;
            if (mounted && qrContext != null) {
              Scrollable.ensureVisible(qrContext, alignment: 1);
            }
          });
          return true;
        },
      );
    } on LiveSyncErrorGlitch catch (error) {
      if (mounted) setState(() => _notice = errorText(error.code));
    } catch (_) {
      if (mounted) setState(() => _notice = errorText('passkey_failed'));
    } finally {
      if (!qr) await _closePasskeyBrowserGlitch();
      if (mounted) {
        setState(() {
          _passkeyWaiting = false;
          _passkeyUri = null;
        });
      }
    }
  }

  Future<void> _editDeviceName() async {
    final auth = account;
    final model = await ref.read(liveSyncDeviceModelProviderGlitch.future);
    if (!mounted) return;
    final current = await ref.read(liveSyncDeviceNameProviderGlitch.future);
    if (!mounted) return;
    final controller = TextEditingController(text: current);
    String? error;
    final name = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => ShioriDialog(
          title: tr('이 기기 이름', 'This device name'),
          content: TextField(
            controller: controller,
            autofocus: true,
            maxLength: 100,
            decoration: InputDecoration(errorText: error),
          ),
          actions: [
            ShioriButton.quiet(
              autofocus: isTv,
              onPressed: () {
                controller.text = model;
                setLocal(() => error = null);
              },
              label: tr('모델명 사용', 'Use model name'),
            ),
            ShioriButton.quiet(
              onPressed: () => Navigator.pop(context),
              label: tr('취소', 'Cancel'),
            ),
            ShioriButton(
              onPressed: () {
                try {
                  Navigator.pop(
                    context,
                    validateDeviceNameGlitch(controller.text),
                  );
                } on FormatException {
                  setLocal(() => error = tr('이름이 너무 깁니다.', 'Name too long.'));
                }
              },
              label: tr('저장', 'Save'),
            ),
          ],
        ),
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 300));
    controller.dispose();
    if (name != null && mounted) await auth.renameDevice(name);
  }

  Future<void> _openAccount() async {
    try {
      final server =
          ref.read(liveSyncAccountProviderGlitch).session?.server ??
          _server.text;
      if (!await launchUrl(
        Uri.parse(liveSyncTransportServerGlitch(server)),
        mode: LaunchMode.externalApplication,
      )) {
        throw const LiveSyncErrorGlitch('request_failed');
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _notice = tr(
            '서버 주소 또는 브라우저 오류.',
            'Server address or browser error.',
          ),
        );
      }
    }
  }

  LiveSyncRuntimeGlitch get runtime =>
      ref.read(liveSyncRuntimeProviderGlitch.notifier);

  Future<void> _selectLive(bool live) async {
    final savedPolicy = runtime.conflictPolicy;
    if (!live || (runtime.initialized && savedPolicy != null)) {
      await account.selectLive(live);
      return;
    }
    final counts = await runtime.preview();
    if (!mounted || counts == null) return;
    final mode = await showDialog<String>(
      context: context,
      builder: (context) => ShioriDialog(
        title: tr('동기화 시작', 'Start synchronization'),
        content: Text(
          tr(
                '이 기기: 라이브러리 ${counts['local_works']}개 · 읽은 회차 ${counts['local_read']}개\n서버: 라이브러리 ${counts['remote_works']}개 · 읽은 회차 ${counts['remote_read']}개\n\n',
                'This device: ${counts['local_works']} library entries · ${counts['local_read']} read chapters\nServer: ${counts['remote_works']} library entries · ${counts['remote_read']} read chapters\n\n',
              ) +
              tr(
                '서버 기준은 양쪽 데이터를 병합하며 서버 값을 우선합니다. 기기 기준은 서버 보관함과 읽기 기록을 이 기기 데이터로 교체합니다.',
                'Server priority merges both libraries and prefers server values. Device priority replaces the server library and reading records with this device’s data.',
              ),
        ),
        actions: [
          ShioriButton.quiet(
            autofocus: isTv,
            onPressed: () => Navigator.pop(context),
            label: tr('취소', 'Cancel'),
          ),
          if (savedPolicy == null) ...[
            ShioriButton.quiet(
              onPressed: () => Navigator.pop(context, 'server'),
              label: tr('서버 우선', 'Prefer server'),
            ),
            ShioriButton.quiet(
              onPressed: () => Navigator.pop(context, 'local'),
              label: tr('이 기기 우선', 'Prefer this device'),
            ),
          ] else
            ShioriButton(
              onPressed: () => Navigator.pop(context, savedPolicy),
              label: tr('시작', 'Start'),
            ),
        ],
      ),
    );
    if (mode == null) return;
    if (runtime.initialized) {
      await runtime.chooseConflictPolicy(mode == 'local');
    } else {
      if (mode == 'local') {
        await _adopt(server: false);
      } else {
        await runtime.start(replace: false, preferLocal: false);
      }
    }
  }

  Future<void> _adopt({required bool server}) async {
    final counts = await runtime.preview();
    if (!mounted || counts == null) return;
    var agreed = false;
    final title = server
        ? tr('서버 기준으로 맞추기', 'Match the server')
        : tr('이 기기 기준으로 맞추기', 'Match this device');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => ShioriDialog(
          title: title,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr(
                  '이 기기: 라이브러리 ${counts['local_works']}개 · 읽은 회차 ${counts['local_read']}개\n서버: 라이브러리 ${counts['remote_works']}개 · 읽은 회차 ${counts['remote_read']}개',
                  'This device: ${counts['local_works']} library entries · ${counts['local_read']} read chapters\nServer: ${counts['remote_works']} library entries · ${counts['remote_read']} read chapters',
                ),
              ),
              const SizedBox(height: 12),
              Text(
                server
                    ? tr(
                        '이 기기의 라이브러리·읽음·읽기 기록을 서버와 같게 만든다. 서버에 없는 항목은 라이브러리에서 제외. 전송 대기 변경은 보존. 실행 전 백업.',
                        'This device\'s library, read states and reading records become equal to the server. Entries absent on the server leave the library. Pending changes are kept. Backup first.',
                      )
                    : tr(
                        '서버 보관함·분류·읽음·읽기 위치·방문 기록을 이 기기 데이터로 교체합니다. 다른 기기는 로그인 상태를 유지하고 다음 접속 때 백업 후 이전 대기 변경을 버리고 새 데이터를 받습니다. 다른 기기에만 있는 미동기화 기록은 사라집니다. 공유 설정과 다운로드 파일은 유지합니다. 실행 전 백업하며, 완료 전에는 보관함이나 읽기 상태를 변경하지 마십시오.',
                        'Replace the server library, categories, read status, reading positions and history with this device’s data. Other devices stay signed in, back up and discard pending changes before downloading the replacement. Unsynced records unique to those devices are lost. Shared settings and downloaded files are preserved. A backup is created first. Do not change the library or reading state until completion.',
                      ),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: agreed,
                title: Text(tr('실행 확인', 'Confirm')),
                onChanged: (value) =>
                    setDialogState(() => agreed = value == true),
              ),
            ],
          ),
          actions: [
            ShioriButton.quiet(
              autofocus: isTv,
              onPressed: () => Navigator.pop(context, false),
              label: tr('취소', 'Cancel'),
            ),
            ShioriButton(
              onPressed: agreed ? () => Navigator.pop(context, true) : null,
              label: tr('실행', 'Run'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) return;
    if (server) {
      await runtime.adoptServer();
    } else {
      await runtime.adoptLocal();
    }
  }

  Future<void> _cleanup() async {
    final j = runtime.journal;
    if (j == null) return;
    final plan = LiveSyncCleanupGlitch(j).preview();
    var agreed = false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => ShioriDialog(
          title: tr('동기화 불가 회차 정리', 'Remove unsyncable chapters'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr(
                    '삭제 대상: 회차 ${plan.chapters.length}개 · 읽기 기록 ${plan.histories.length}개\n이미 없어진 데이터의 전송 기록: ${plan.staleRecords.length}개\n다운로드 보호: ${plan.protectedDownloads}개',
                    'Remove: ${plan.chapters.length} chapters and ${plan.histories.length} reading records.\nFailed changes for missing local data: ${plan.staleRecords.length}\nProtected downloads: ${plan.protectedDownloads}',
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  tr(
                    '원본 작품·확장 정보가 없거나 주소를 확인할 수 없는 회차와, 회차가 없어진 읽기 기록을 삭제. 확장 재설치로 복구될 수 있음. 서버 연결 회차·전송 대기·다운로드는 보호. 서버 데이터 유지.',
                    'Deletes chapters without source information or with invalid addresses, and reading records whose chapters are gone. Reinstalling an extension may recover them. Server-linked chapters, pending changes and downloads are protected. Server data is kept.',
                  ),
                ),
                if (plan.chapters.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  for (final c in plan.chapters)
                    Text('• ${c.name ?? c.url ?? c.id}'),
                ],
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: agreed,
                  title: Text(
                    tr('이 기기의 대상 데이터 삭제.', 'Delete the listed local data.'),
                  ),
                  onChanged: (value) =>
                      setDialogState(() => agreed = value == true),
                ),
              ],
            ),
          ),
          actions: [
            ShioriButton.quiet(
              autofocus: isTv,
              onPressed: () => Navigator.pop(context, false),
              label: tr('취소', 'Cancel'),
            ),
            ShioriButton(
              destructive: true,
              onPressed:
                  agreed &&
                      (plan.chapters.isNotEmpty ||
                          plan.histories.isNotEmpty ||
                          plan.staleRecords.isNotEmpty)
                  ? () => Navigator.pop(context, true)
                  : null,
              label: tr('삭제', 'Delete'),
            ),
          ],
        ),
      ),
    );
    if (confirmed == true && await runtime.cleanup(plan) && mounted) {
      setState(() => _notice = tr('정리를 완료했습니다.', 'Cleanup completed.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(
      liveSyncRuntimeProviderGlitch.select((state) => state.lastSync),
      (previous, next) {
        final scope = ref.read(liveSyncAccountProviderGlitch).session?.scope;
        if (scope != null && next != null && next != previous) {
          ref.invalidate(liveSyncOverviewProviderGlitch(scope));
        }
      },
    );
    final state = ref.watch(liveSyncAccountProviderGlitch);
    final session = state.session;
    final sync = ref.watch(liveSyncRuntimeProviderGlitch);
    final deviceName = ref.watch(liveSyncDeviceNameProviderGlitch);
    final enabled =
        state.loaded &&
        !state.busy &&
        !runtime.initializing &&
        !_passkeyWaiting;
    return Scaffold(
      appBar: AppBar(title: Text(tr('라이브싱크', 'Live Sync'))),
      body: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: ShioriLayout.contentWidth),
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              8,
              16,
              MediaQuery.paddingOf(context).bottom + 24,
            ),
            children: [
              ShioriSwitchRow(
                title: tr('라이브싱크 사용', 'Use Live Sync'),
                subtitle: state.liveSelected
                    ? (sync.connected
                          ? tr('연결됨', 'Connected')
                          : tr('연결 대기', 'Waiting for connection'))
                    : null,
                value: state.liveSelected,
                onChanged: enabled && (session != null || state.liveSelected)
                    ? _selectLive
                    : null,
              ),
              ShioriSettingRow(
                icon: Symbols.edit_rounded,
                title: tr('이 기기 이름', 'This device name'),
                subtitle: deviceName.value ?? '—',
                onTap: enabled && deviceName.hasValue ? _editDeviceName : null,
              ),
              SizedBox(
                height: 2,
                child: !state.loaded || state.busy
                    ? const ShioriProgressBar(height: 2)
                    : null,
              ),
              if (sync.busy && sync.phase != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(_phaseTextGlitch(sync.phase!, ko)),
                )
              else
                const SizedBox.shrink(),
              if (sync.error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(errorText(sync.error!)),
                )
              else
                const SizedBox.shrink(),
              if (runtime.replacementFailure case final failure?)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: SelectableText(
                    [
                      failure['skipped'] == true
                          ? tr(
                              '연결 누락으로 교체 업로드 제외 ${failure['count']}개 · 원본은 실행 전 백업에 보관',
                              '${failure['count']} replacement items skipped due to missing links · originals kept in the pre-replacement backup',
                            )
                          : tr(
                              '교체 업로드 불가 ${failure['count']}개',
                              '${failure['count']} replacement items could not be uploaded',
                            ),
                    ].join('\n'),
                  ),
                ),
              if (state.liveSelected) ...[
                ShioriSettingRow(
                  title: tr('전송 대기 ${sync.pending}', 'Pending ${sync.pending}'),
                  subtitle: sync.lastSync == null
                      ? null
                      : '${tr('최근 동기화', 'Last synchronized')}: ${sync.lastSync!.toLocal().toString().split('.').first}',
                  trailing: IconButton(
                    tooltip: tr('동기화', 'Synchronize'),
                    icon: const Icon(Symbols.sync_rounded),
                    onPressed: sync.busy
                        ? null
                        : () => runtime.wake(immediate: true),
                  ),
                ),
                if ((!runtime.initialized || runtime.conflictPolicy == null) &&
                    !runtime.initializing)
                  OutlinedButton(
                    onPressed: enabled && !sync.busy
                        ? () => _selectLive(true)
                        : null,
                    child: Text(tr('동기화 시작', 'Start synchronization')),
                  ),
                if (runtime.excludedCount > 0)
                  ShioriSettingRow(
                    icon: Symbols.delete_outline_rounded,
                    destructive: true,
                    title: tr('동기화 불가 회차 정리', 'Remove unsyncable chapters'),
                    onTap: enabled && !sync.busy ? _cleanup : null,
                  ),
                if (runtime.initialized && !runtime.initializing) ...[
                  ShioriSettingRow(
                    icon: Symbols.cloud_download_rounded,
                    title: tr('서버 기준으로 맞추기', 'Match the server'),
                    onTap: enabled && !sync.busy
                        ? () => _adopt(server: true)
                        : null,
                  ),
                  ShioriSettingRow(
                    icon: Symbols.phone_android_rounded,
                    title: tr('이 기기 기준으로 맞추기', 'Match this device'),
                    onTap: enabled && !sync.busy
                        ? () => _adopt(server: false)
                        : null,
                  ),
                ],
              ],
              const Divider(height: 32),
              if (state.error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    session != null && state.error == 'https_required'
                        ? tr(
                            'HTTP 연결이 차단되었습니다. 로그아웃 후 HTTPS 주소로 다시 로그인하세요.',
                            'HTTP is blocked. Sign out and sign in again using HTTPS.',
                          )
                        : errorText(state.error!),
                    style: TextStyle(
                      color: context.shiori.color.error.foreground,
                    ),
                  ),
                ),
              if (_notice != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(_notice!),
                ),
              if (session == null) ...[
                TextField(
                  controller: _server,
                  enabled: enabled,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: tr('서버 주소', 'Server address'),
                    hintText: defaultLiveSyncServerGlitch,
                    errorText:
                        Uri.tryParse(_server.text.trim())?.scheme == 'http'
                        ? errorText('https_required')
                        : null,
                  ),
                ),
                const SizedBox(height: 16),
                SegmentedButton<bool>(
                  segments: [
                    ButtonSegment(
                      value: false,
                      label: Text(tr('로그인', 'Sign in')),
                    ),
                    ButtonSegment(
                      value: true,
                      label: Text(tr('회원가입', 'Sign up')),
                    ),
                  ],
                  selected: {_register},
                  onSelectionChanged: enabled
                      ? (value) => setState(() {
                          _register = value.single;
                          _notice = null;
                          _confirmation.clear();
                        })
                      : null,
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _email,
                  enabled: enabled,
                  keyboardType: TextInputType.text,
                  autocorrect: false,
                  autofillHints: const [AutofillHints.username],
                  decoration: InputDecoration(labelText: tr('아이디', 'Username')),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _password,
                  enabled: enabled,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  autofillHints: const [AutofillHints.password],
                  decoration: InputDecoration(
                    labelText: tr('비밀번호', 'Password'),
                  ),
                ),
                const SizedBox(height: 16),
                if (_register) ...[
                  TextField(
                    controller: _confirmation,
                    enabled: enabled,
                    obscureText: true,
                    autocorrect: false,
                    enableSuggestions: false,
                    autofillHints: const [AutofillHints.newPassword],
                    decoration: InputDecoration(
                      labelText: tr('비밀번호 확인', 'Confirm password'),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                FilledButton(
                  onPressed: enabled ? () => _authenticate(_register) : null,
                  child: Text(
                    _register
                        ? tr('가입하고 로그인', 'Sign up and sign in')
                        : tr('로그인', 'Sign in'),
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: enabled ? _authenticatePasskey : null,
                  icon: Icon(
                    isTv ? Icons.qr_code : Symbols.fingerprint_rounded,
                  ),
                  label: Text(
                    isTv
                        ? tr('휴대폰으로 QR 로그인', 'Sign in with phone QR')
                        : tr('패스키로 로그인', 'Sign in with a passkey'),
                  ),
                ),
                if (_passkeyWaiting)
                  Column(
                    key: _qrKey,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_passkeyUri != null)
                        LiveSyncQrGlitch(uri: _passkeyUri!, korean: ko),
                      ShioriButton.quiet(
                        autofocus: isTv,
                        onPressed: () {
                          account.cancelPasskey();
                          setState(() => _passkeyUri = null);
                        },
                        label: tr('로그인 취소', 'Cancel sign-in'),
                      ),
                    ],
                  ),
              ] else ...[
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 12,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            session.email,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          if (session.isAdmin)
                            Text(
                              tr('관리자', 'Administrator'),
                              style: Theme.of(context).textTheme.labelMedium
                                  ?.copyWith(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .primary,
                                  ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(session.server),
                    ],
                  ),
                ),
                ShioriSettingRow(
                  title: tr('아이디 변경', 'Change username'),
                  trailing: const Icon(Symbols.chevron_right_rounded),
                  onTap: enabled ? _renameAccount : null,
                ),
                ShioriSettingRow(
                  title: tr('비밀번호 변경', 'Change password'),
                  trailing: const Icon(Symbols.chevron_right_rounded),
                  onTap: enabled ? _changePassword : null,
                ),
                _overview(session.scope),
                ShioriSettingRow(
                  icon: Symbols.tune_rounded,
                  title: tr('설정 동기화', 'Sync settings'),
                  trailing: const Icon(Symbols.chevron_right_rounded),
                  onTap: enabled
                      ? () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                const LiveSyncSettingsScreenGlitch(),
                          ),
                        )
                      : null,
                ),
                ShioriSettingRow(
                  icon: Symbols.cloud_rounded,
                  title: tr('동기화된 작품', 'Synced works'),
                  trailing: const Icon(Symbols.chevron_right_rounded),
                  onTap: enabled
                      ? () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                LiveSyncWorksScreenGlitch(scope: session.scope),
                          ),
                        )
                      : null,
                ),
                ShioriSettingRow(
                  icon: Symbols.devices_rounded,
                  title: tr('기기 목록', 'Devices'),
                  trailing: const Icon(Symbols.chevron_right_rounded),
                  onTap: enabled
                      ? () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const LiveSyncDevicesScreenGlitch(),
                          ),
                        )
                      : null,
                ),
                ShioriSettingRow(
                  key: const ValueKey('live-sync-unsynced'),
                  icon: Symbols.sync_problem_rounded,
                  title:
                      '${liveSyncUnsyncedTitleGlitch(ko)} ${ref.watch(liveSyncUnsyncedProviderGlitch).asData?.value.length ?? 0}',
                  trailing: const Icon(Symbols.chevron_right_rounded),
                  onTap: enabled
                      ? () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                const LiveSyncUnsyncedScreenGlitch(),
                          ),
                        )
                      : null,
                ),
                ShioriSettingRow(
                  key: const ValueKey('live-sync-traffic'),
                  icon: Symbols.data_usage_rounded,
                  title: liveSyncTrafficTitleGlitch(ko),
                  trailing: const Icon(Symbols.chevron_right_rounded),
                  onTap: enabled
                      ? () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const LiveSyncTrafficScreenGlitch(),
                          ),
                        )
                      : null,
                ),
              ],
              if (session == null) const Divider(height: 32),
              ShioriSettingRow(
                icon: Symbols.open_in_browser_rounded,
                title: tr('계정 웹 화면', 'Account website'),
                onTap: enabled ? _openAccount : null,
              ),
              if (session != null)
                ShioriSettingRow(
                  icon: Symbols.logout_rounded,
                  title: tr('로그아웃', 'Sign out'),
                  onTap: enabled ? account.logout : null,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
