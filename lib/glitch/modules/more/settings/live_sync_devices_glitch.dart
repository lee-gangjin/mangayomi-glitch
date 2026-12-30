part of 'live_sync_glitch.dart';

class LiveSyncDevicesScreenGlitch extends ConsumerStatefulWidget {
  const LiveSyncDevicesScreenGlitch({super.key});

  @override
  ConsumerState<LiveSyncDevicesScreenGlitch> createState() =>
      _LiveSyncDevicesScreenGlitchState();
}

class _LiveSyncDevicesScreenGlitchState
    extends ConsumerState<LiveSyncDevicesScreenGlitch> {
  bool get ko => context.koGlitch;
  String tr(String korean, String english) => ko ? korean : english;
  LiveSyncAccountGlitch get account =>
      ref.read(liveSyncAccountProviderGlitch.notifier);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) account.refreshDevices();
    });
  }

  Future<void> _revoke(String id) async {
    await account.revokeDevice(id);
    if (mounted && ref.read(liveSyncAccountProviderGlitch).session == null) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(liveSyncAccountProviderGlitch);
    final enabled = state.loaded && !state.busy && state.session != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('기기 목록', 'Devices')),
        actions: [
          IconButton(
            tooltip: tr('새로고침', 'Refresh'),
            icon: const Icon(Symbols.refresh_rounded),
            onPressed: enabled ? account.refreshDevices : null,
          ),
        ],
      ),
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
              if (!state.loaded || state.busy)
                const ShioriProgressBar(height: 2),
              if (state.error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    _liveSyncErrorTextGlitch(state.error!, ko),
                    style: TextStyle(
                      color: context.shiori.color.error.foreground,
                    ),
                  ),
                ),
              if (state.loaded &&
                  !state.busy &&
                  state.error == null &&
                  state.devices.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Text(
                    state.session == null
                        ? tr('로그인이 필요합니다.', 'Sign in required.')
                        : tr('등록된 기기가 없습니다.', 'No registered devices.'),
                  ),
                ),
              for (final device in state.devices)
                ShioriSettingRow(
                  icon: Symbols.devices_rounded,
                  title: device['name'] as String,
                  subtitle: [
                    if (device['current'] == true) tr('현재 기기', 'This device'),
                    if (DateTime.tryParse(device['last_seen'] as String? ?? '')
                        case final seen?)
                      MaterialLocalizations.of(context)
                          .formatMediumDate(seen.toLocal()),
                  ].join(' · '),
                  trailing: IconButton(
                    tooltip: tr('세션 종료', 'Revoke session'),
                    icon: const Icon(Symbols.logout_rounded),
                    onPressed: enabled
                        ? () => _revoke(device['id'] as String)
                        : null,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

String _liveSyncErrorTextGlitch(String code, bool ko) {
  final messages = <String, (String, String)>{
    'device_names_unavailable': (
      '기기 이름을 변경하려면 라이브싱크 서버를 업데이트하세요.',
      'Update the Live Sync server to rename this device.',
    ),
    'invalid_device_name': ('기기 이름을 확인하세요.', 'Check the device name.'),
    'invalid_username': (
      '아이디는 영문·숫자·마침표·밑줄·하이픈 3~64자로 입력하세요.',
      'Use 3–64 letters, numbers, dots, underscores or hyphens.',
    ),
    'username_exists': ('이미 사용 중인 아이디입니다.', 'This username is already in use.'),
    'reauthentication_required': (
      '웹 계정 화면에서 패스키로 다시 인증하세요.',
      'Reauthenticate with a passkey on the account website.',
    ),
    'passkey_unavailable': (
      '패스키 로그인을 사용할 수 없습니다. 서버 지원 여부와 브라우저를 확인하세요.',
      'Passkey sign-in is unavailable. Check server support and your browser.',
    ),
    'passkey_expired': (
      '로그인 요청이 만료되었습니다. 다시 시도하세요.',
      'Sign-in expired. Start again.',
    ),
    'passkey_failed': (
      '패스키 인증에 실패했습니다. 다시 시도하세요.',
      'Passkey authentication failed. Try again.',
    ),
    'https_required': ('HTTPS 필요', 'HTTPS required'),
    'invalid_server': (
      '서버 주소는 https://로 시작하는 호스트 주소여야 합니다.',
      'Enter a server address starting with https://.',
    ),
    'invalid_credentials': (
      '아이디와 비밀번호를 확인하세요.',
      'Check your username and password.',
    ),
    'invalid_password': (
      '새 비밀번호는 15자 이상이어야 합니다.',
      'The new password must be at least 15 characters.',
    ),
    'invalid_credentials_format': (
      '아이디와 15자 이상의 비밀번호를 입력하세요.',
      'Enter a username and a password of at least 15 characters.',
    ),
    'unauthorized': (
      '로그인 세션이 종료되었습니다. 다시 로그인하세요.',
      'Your session ended. Sign in again.',
    ),
    'refresh_reused': (
      '세션을 갱신하지 못했습니다. 다시 로그인하세요.',
      'Session renewal failed. Sign in again.',
    ),
    'library_replaced': (
      '다른 기기에서 서버 데이터를 교체했습니다. 읽기를 마치면 새 데이터를 받습니다.',
      'The server library was replaced. Finish reading to download the new library.',
    ),
    'replacement_local_changed': (
      '업로드 중 기기 데이터가 바뀌어 교체를 중단했습니다. 다시 실행하십시오.',
      'Device data changed during upload. Replacement was stopped; try again.',
    ),
    'replacement_incomplete': (
      '교체 데이터 업로드가 완료되지 않았습니다.',
      'The replacement upload is incomplete.',
    ),
    'replacement_local_invalid': (
      '교체할 기기 데이터 일부를 준비하지 못했습니다. 아래 항목을 확인하십시오. 기존 서버 데이터는 유지됩니다.',
      'Some device data could not be prepared. Review the items below. The existing server library is preserved.',
    ),
    'missing_local_identity': (
      '연결된 작품·회차 또는 확장기능 정보를 찾을 수 없습니다.',
      'The linked work, chapter or extension information is missing.',
    ),
    'missing_local_source': (
      '이 작품에 연결된 확장기능 정보가 없습니다. 확장기능 연결을 확인하십시오.',
      'The linked extension information is missing. Check this work’s extension.',
    ),
    'missing_local_work': (
      '읽기 기록에 연결된 작품 정보가 없습니다.',
      'The work linked to this reading record is missing.',
    ),
    'missing_local_chapter': (
      '읽기 기록에 연결된 회차 정보가 없습니다.',
      'The chapter linked to this reading record is missing.',
    ),
    'missing_local_category': (
      '작품에 연결된 카테고리를 준비하지 못했습니다.',
      'The category linked to this work could not be prepared.',
    ),
    'invalid_identity': (
      '작품 또는 회차 주소가 동기화 가능한 형식이 아닙니다.',
      'The work or chapter address cannot be synced.',
    ),
    'invalid_progress': (
      '읽기 위치 값이 올바르지 않습니다.',
      'The reading position is invalid.',
    ),
    'local_change_too_large': (
      '한 항목의 데이터가 업로드 한도를 초과했습니다.',
      'This item exceeds the upload size limit.',
    ),
    'replacement_dependency_missing': (
      '연결된 항목을 먼저 준비하지 못했습니다.',
      'A linked item could not be prepared first.',
    ),
    'invalid_replacement': (
      '교체 데이터를 확인하지 못해 기존 서버 데이터를 유지했습니다.',
      'Replacement validation failed; the existing server library was preserved.',
    ),
    'replacement_expired': (
      '교체 요청이 만료됐습니다. 다시 실행하십시오.',
      'The replacement request expired. Start again.',
    ),
    'replacement_too_large': (
      '교체 데이터가 서버 업로드 한도를 초과했습니다.',
      'The replacement exceeds the server upload limit.',
    ),
    'repositories_unavailable': (
      '저장소 목록을 동기화할 수 없어 기기에 유지했습니다. 서버 버전과 목록 크기를 확인하세요.',
      'Repositories were kept on this device. Check the server version and list size.',
    ),
    'settings_unavailable': (
      '동기화 설정을 불러오지 못했습니다. 다시 시도하세요.',
      'Sync mode settings are unavailable. Try again.',
    ),
    'secure_storage': (
      '기기의 보안 저장소에 접근할 수 없습니다. 다시 시도하세요.',
      'Secure storage is unavailable. Try again.',
    ),
    'network_error': (
      '서버에 연결할 수 없습니다. 주소와 네트워크를 확인하세요.',
      'Cannot reach the server. Check the address and network.',
    ),
    'incompatible_server': (
      '호환되지 않는 라이브싱크 서버입니다.',
      'This Live Sync server is incompatible.',
    ),
    'sync_running': (
      '진행 중인 동기화가 완료된 후 변경하세요.',
      'Wait for the current synchronization to finish.',
    ),
    'logout_first': (
      '서버나 계정을 변경하려면 먼저 로그아웃하세요.',
      'Sign out before changing the server or account.',
    ),
    'rate_limited': (
      '요청이 너무 많습니다. 잠시 후 다시 시도하세요.',
      'Too many requests. Try again later.',
    ),
    'remote_logout_unconfirmed': (
      '이 기기에서 로그아웃했습니다. 서버 세션 종료를 확인하지 못했습니다. 계정 웹 화면에서 확인하세요.',
      'Signed out locally. Server revocation was not confirmed; check your sessions on the account website.',
    ),
    'initial_sync_required': (
      '초기 동기화를 시작하세요.',
      'Start initial synchronization.',
    ),
    'conflict_policy_required': (
      '충돌할 때 우선할 데이터를 한 번 선택하세요.',
      'Choose once which data takes priority when changes conflict.',
    ),
    'initial_sync_failed': (
      '초기 동기화를 완료하지 못했습니다. 전송 대기 데이터는 유지됩니다.',
      'Initial sync failed. Pending changes are preserved.',
    ),
    'cleanup_changed': (
      '정리 대상이 변경되었습니다. 목록을 다시 확인하세요.',
      'The selection changed. Review it again.',
    ),
    'cleanup_failed': (
      '정리를 완료하지 못했습니다. 다시 시도하세요.',
      'Cleanup failed. Try again.',
    ),
    'cleanup_busy': (
      '동기화가 진행 중입니다. 완료 후 다시 시도하세요.',
      'Synchronization is in progress. Try again when it finishes.',
    ),
    'sync_failed': (
      '동기화를 완료하지 못했습니다. 잠시 후 다시 시도합니다.',
      'Synchronization failed and will retry shortly.',
    ),
    'events_unavailable': (
      '실시간 연결을 다시 시도하고 있습니다. 변경 사항은 주기적으로 확인합니다.',
      'Reconnecting to live events. Changes are still checked periodically.',
    ),
    'stale_deleted': (
      '서버에서 삭제된 항목입니다. 자동 복구하지 않습니다.',
      'This item was deleted on the server and will not be restored automatically.',
    ),
    'missing_remote_state': (
      '서버의 최신 내용을 아직 받지 못했습니다.',
      'The current server state is not available yet.',
    ),
    'identity_changed': (
      '소스 또는 주소가 변경되었습니다. 변경 내용을 확인하세요.',
      'The source or address changed and requires review.',
    ),
    'device_limit': (
      '연결 가능한 기기 수를 초과했습니다. 계정 웹 화면에서 기존 세션을 종료하세요.',
      'Too many devices. Revoke an old session on the account website.',
    ),
  };
  final text = messages[code];
  return text == null
      ? (ko ? '요청을 처리하지 못했습니다. 다시 시도하세요.' : 'The request failed. Try again.')
      : (ko ? text.$1 : text.$2);
}

class LiveSyncSettingsScreenGlitch extends ConsumerStatefulWidget {
  const LiveSyncSettingsScreenGlitch({super.key});
  @override
  ConsumerState<LiveSyncSettingsScreenGlitch> createState() =>
      _LiveSyncSettingsScreenGlitchState();
}

class _LiveSyncSettingsScreenGlitchState
    extends ConsumerState<LiveSyncSettingsScreenGlitch> {
  bool _saving = false;
  @override
  Widget build(BuildContext context) {
    final ko = context.koGlitch;
    final selection = ref.watch(liveSyncSettingsProviderGlitch);
    final runtime = ref.read(liveSyncRuntimeProviderGlitch.notifier);
    ref.watch(liveSyncAccountProviderGlitch);
    final supported = ref
        .read(liveSyncAccountProviderGlitch.notifier)
        .supportsE2eeDevices;
    return Scaffold(
      appBar: AppBar(title: Text(ko ? '설정 동기화' : 'Sync settings')),
      body: selection.when(
        loading: () => const ShioriLoading(),
        error: (_, _) => Center(
          child: Text(ko ? '설정을 불러오지 못했습니다.' : 'Unable to load settings.'),
        ),
        data: (selected) => ListView(
          children: [
            for (final group in liveSyncShareGroupsGlitch)
              ValueListenableBuilder(
                valueListenable: runtime.settingStartsGlitch,
                builder: (context, starts, _) => ShioriSwitchRow(
                  key: ValueKey('live-sync-share-${group.id}'),
                  icon: group.e2ee ? Symbols.lock_rounded : null,
                  title: group.label(ko),
                  value: group.keys.every(
                    (key) => selected.contains(key) || starts.containsKey(key),
                  ),
                  onChanged: _saving
                      ? null
                      : (value) => _toggle(context, ko, group, value),
                ),
              ),
            const Divider(height: 32),
            ValueListenableBuilder(
              valueListenable: E2eeSecretsGlitch.changed,
              builder: (context, _, _) => ValueListenableBuilder(
                valueListenable: E2eeSecretsGlitch.notice,
                builder: (context, notice, _) {
                  final trusted = E2eeVaultGlitch.enabledFor(
                    runtime.journal?.scope,
                  );
                  final enabled = trusted && supported && notice != 'revoked';
                  Widget action(String name, String operation) =>
                      ShioriSettingRow(
                        title: name,
                        enabled: !_saving,
                        onTap: _saving
                            ? null
                            : () => _toggleE2ee(
                                context,
                                ko,
                                true,
                                operation: operation,
                              ),
                      );
                  return Column(
                    children: [
                      ShioriSwitchRow(
                        key: const ValueKey('live-sync-e2ee'),
                        title: _e2eeTitleGlitch(ko),
                        value: enabled,
                        onChanged: _saving
                            ? null
                            : (value) => _toggleE2ee(context, ko, value),
                      ),
                      if (trusted && !enabled)
                        action(
                          ko ? 'E2EE 다시 연결' : 'Reconnect E2EE',
                          'reconnect',
                        )
                      else if (trusted) ...[
                        action(ko ? '기기 승인' : 'Approve device', 'approve'),
                        action(
                          ko ? '다른 기기 승인 철회' : 'Revoke all other devices',
                          'rotate',
                        ),
                        if (notice != null)
                          action(
                            ko ? 'E2EE 다시 연결' : 'Reconnect E2EE',
                            'reconnect',
                          ),
                      ],
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _toggleE2ee(
    BuildContext context,
    bool ko,
    bool value, {
    String operation = 'join',
  }) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      if (!value) {
        final runtime = ref.read(liveSyncRuntimeProviderGlitch.notifier);
        final journal = runtime.journal;
        final session = ref.read(liveSyncAccountProviderGlitch).session;
        if (journal == null || !E2eeVaultGlitch.enabledFor(journal.scope)) {
          return;
        }
        final vault = runtime.e2eeVault(journal);
        bool currentSession() =>
            mounted &&
            session != null &&
            session.scope == journal.scope &&
            identical(
              ref.read(liveSyncRuntimeProviderGlitch.notifier),
              runtime,
            ) &&
            identical(runtime.journal, journal) &&
            identical(
              ref.read(liveSyncAccountProviderGlitch).session,
              session,
            ) &&
            vault.current();
        final side = await _chooseSettingSideGlitch(
          context,
          ko,
          _e2eeTitleGlitch(ko),
        );
        if (side == null || !currentSession()) return;
        if (E2eeSecretsGlitch.notice.value != 'revoked') {
          await vault.sync(preferServer: side == 'server');
        }
        if (currentSession()) await vault.disable(currentSession);
        return;
      }
      final journal = ref.read(liveSyncRuntimeProviderGlitch.notifier).journal;
      if (journal == null || !E2eeSecretsGlitch.synced(journal)) {
        botToast(_liveSyncErrorTextGlitch('initial_sync_required', ko));
        return;
      }
      final account = ref.read(liveSyncAccountProviderGlitch.notifier);
      await account.negotiate(refresh: true);
      if (!account.supportsClientSettings) {
        throw const LiveSyncErrorGlitch('settings_groups_unavailable');
      }
      if (!context.mounted) return;
      if (account.supportsE2eeDevices) {
        await E2eeSecretsGlitch.load();
        if (!mounted) return;
        final vault = ref
            .read(liveSyncRuntimeProviderGlitch.notifier)
            .e2eeVault(journal);
        await _deviceFlow(vault, ko, operation);
        return;
      }
      throw const E2eeFailureGlitch('unavailable');
    } on E2eeFailureGlitch catch (error) {
      botToast(_deviceError(ko, error.code), second: 5);
    } catch (error) {
      botToast(_settingsErrorTextGlitch(error, ko), second: 5);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _toggle(
    BuildContext context,
    bool ko,
    LiveSyncShareGroupGlitch group,
    bool value,
  ) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final settings = ref.read(liveSyncSettingsProviderGlitch.notifier);
      final runtime = ref.read(liveSyncRuntimeProviderGlitch.notifier);
      if (!value) {
        for (final key in group.keys) {
          await runtime.cancelSettingStart(key);
          await settings.select(key, false);
        }
        return;
      }
      final account = ref.read(liveSyncAccountProviderGlitch.notifier);
      await account.negotiate(refresh: true);
      if (!group.keys.every(account.supportsSharedSettingGlitch)) {
        throw const LiveSyncErrorGlitch('settings_groups_unavailable');
      }
      if (!context.mounted) return;
      final side = await _chooseSettingSideGlitch(context, ko, group.label(ko));
      if (side == null) return;
      for (final key in group.keys) {
        if (selectedKeys().contains(key)) continue;
        unawaited(
          runtime.enableSetting(key, preferServer: side == 'server').catchError(
            (Object error) {
              if (context.mounted) {
                botToast(_settingsErrorTextGlitch(error, ko), second: 5);
              }
            },
          ),
        );
      }
    } catch (error) {
      if (context.mounted) {
        botToast(_settingsErrorTextGlitch(error, ko), second: 5);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Set<String> selectedKeys() =>
      ref.read(liveSyncSettingsProviderGlitch).asData?.value ?? const {};
}

String _settingsErrorTextGlitch(Object error, bool ko) {
  final code = error is LiveSyncErrorGlitch ? error.code : null;
  if (code == 'passkey_expired') {
    return ko
        ? '패스키 확인 시간이 지났습니다. 다시 시도하세요.'
        : 'Passkey verification expired. Try again.';
  }
  if (code == 'passkey_unavailable' || code == 'passkey_failed') {
    return _liveSyncErrorTextGlitch('passkey_failed', ko);
  }
  if (code == 'invalid_credentials' || code == 'rate_limited') {
    return _liveSyncErrorTextGlitch(code!, ko);
  }
  if (code == 'e2ee_conflict') {
    return ko
        ? '요청이 만료되었거나 다른 기기에서 변경했습니다. 다시 시도하세요.'
        : 'The request expired or another device changed the settings. Try again.';
  }
  return code == 'settings_groups_unavailable'
      ? (ko
            ? '이 설정을 공유하려면 서버를 업데이트하세요.'
            : 'Update the server to share these settings.')
      : code == 'incompatible_server'
      ? (ko
            ? '이 서버는 설정 동기화를 지원하지 않습니다.'
            : 'This server does not support settings sync.')
      : (ko ? '설정을 저장하지 못했습니다.' : 'Could not save settings.');
}

String _e2eeTitleGlitch(bool ko) => ko ? 'E2EE 동기화' : 'E2EE sync';

Future<String?> _chooseSettingSideGlitch(
  BuildContext context,
  bool ko,
  String title,
) => showDialog<String>(
  context: context,
  builder: (context) => ShioriDialog(
    title: title,
    content: Text(
      ko
          ? '서버 기준은 서버 설정을 이 기기에 적용합니다. 기기 기준은 현재 설정을 서버에 올립니다. 서버에 값이 없는 항목은 현재 설정을 사용합니다.'
          : 'Use server settings on this device, or upload this device’s settings. Settings missing from the server keep their current values.',
    ),
    actions: [
      ShioriButton.quiet(
        onPressed: () => Navigator.pop(context),
        label: ko ? '취소' : 'Cancel',
      ),
      ShioriButton.quiet(
        onPressed: () => Navigator.pop(context, 'server'),
        label: ko ? '서버 기준' : 'Use server',
      ),
      ShioriButton(
        onPressed: () => Navigator.pop(context, 'device'),
        label: ko ? '기기 기준' : 'Use this device',
      ),
    ],
  ),
);

String _phaseTextGlitch(String phase, bool ko) {
  final (name, count) = switch (phase.split(':')) {
    [final name, final count] => (name, count),
    [final name] => (name, ''),
    _ => (phase, ''),
  };
  final label = switch (name) {
    'upload' => ko ? '교체 데이터 업로드' : 'Uploading replacement',
    'replace' => ko ? '서버 데이터 교체' : 'Replacing server library',
    'reset_library' => ko ? '새 서버 데이터 적용' : 'Applying replacement library',
    'backup' => ko ? '백업' : 'Backup',
    'seed' => ko ? '로컬 준비' : 'Preparing local data',
    'snapshot' => ko ? '서버에서 받는 중' : 'Downloading from server',
    'apply' => ko ? '적용' : 'Applying',
    'reconcile' => ko ? '정리' : 'Reconciling',
    _ => name,
  };
  return count.isEmpty || count == '0' ? label : '$label · $count';
}
