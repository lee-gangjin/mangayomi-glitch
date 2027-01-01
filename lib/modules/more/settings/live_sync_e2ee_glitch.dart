part of 'live_sync_glitch.dart';

String _deviceError(bool ko, String code) => switch (code) {
  'revoked' => ko ? '기기 승인이 철회되었습니다.' : 'Device approval was revoked.',
  'expired' => ko ? '승인 요청이 만료되었습니다.' : 'The approval request expired.',
  'reset_expired' =>
    ko
        ? '초기화 시간이 지났습니다. 본인 확인을 다시 해 주세요.'
        : 'The reset request expired. Verify your identity again.',
  'cancelled' =>
    ko ? '승인 요청이 취소되거나 거절되었습니다.' : 'Approval was cancelled or rejected.',
  'unavailable' =>
    ko
        ? 'E2EE 동기화가 중지되었습니다. 기기 승인을 사용하려면 서버를 업데이트하세요.'
        : 'E2EE sync is paused. Update the server to use device approval.',
  'rollback' =>
    ko
        ? '보관함이 이전 상태로 돌아가 E2EE 동기화를 중지했습니다.'
        : 'The vault reverted to an earlier state. E2EE sync has stopped.',
  'conflict' =>
    ko
        ? '두 기기에서 값이 변경되었습니다. E2EE를 다시 연결하세요.'
        : 'Both devices changed these settings. Reconnect E2EE.',
  'storage' => ko ? '보안 저장소를 열 수 없습니다.' : 'Cannot open secure storage.',
  _ => ko ? 'E2EE를 확인할 수 없습니다.' : 'Unable to verify E2EE.',
};

Future<bool?> confirmLocalSecretsGlitch(BuildContext context, bool ko) =>
    showDialog<bool>(
      context: context,
      builder: (ctx) => Dialog(
        constraints: const BoxConstraints(maxWidth: ShioriLayout.contentWidth),
        backgroundColor: ctx.shiori.color.ink1,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ShioriShape.sheet),
        ),
        insetPadding: const EdgeInsets.all(ShioriSpace.s16),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(ShioriSpace.s16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: ShioriSpace.s8,
            children: [
              ShioriButton.secondary(
                expand: true,
                label: ko ? '이 기기에만 저장' : 'Keep on this device only',
                onPressed: () => Navigator.pop(ctx, false),
              ),
              ShioriButton.secondary(
                expand: true,
                label: ko ? '다른 기기와 동기화' : 'Sync with other devices',
                onPressed: () => Navigator.pop(ctx, true),
              ),
              ShioriButton.quiet(
                expand: true,
                label: ko ? '취소' : 'Cancel',
                onPressed: () => Navigator.pop(ctx),
              ),
            ],
          ),
        ),
      ),
    );

enum _PairAction { approve, retry, reset }

extension _DeviceApprovalGlitch on _LiveSyncSettingsScreenGlitchState {
  Future<String?> _chooseDevice(
    bool ko,
    String title,
    Widget body,
    Map<String, String> choices,
  ) {
    if (!mounted) return Future.value();
    return showDialog<String>(
      context: context,
      builder: (ctx) => ShioriDialog(
        title: title,
        content: SingleChildScrollView(child: body),
        actions: [
          ShioriButton.quiet(
            onPressed: () => Navigator.pop(ctx),
            label: ko ? '취소' : 'Cancel',
          ),
          for (final action in choices.entries)
            ShioriButton(
              onPressed: () => Navigator.pop(ctx, action.key),
              label: action.value,
            ),
        ],
      ),
    );
  }

  Future<void> _deviceFlow(
    E2eeVaultGlitch vault,
    bool ko,
    String operation,
  ) async {
    final device = vault.device;
    Future<bool?> confirmLocal(Set<String> _) async {
      if (!mounted) return null;
      final choice = await confirmLocalSecretsGlitch(context, ko);
      return mounted ? choice : null;
    }

    var state = await device.state();
    if (!mounted) return;
    if (operation == 'approve') {
      final requests = state.requests
          .where(
            (r) =>
                r['device_id'] != device.device &&
                r['server'] == device.server &&
                r['challenge'] == null,
          )
          .toList();
      if (requests.isEmpty) {
        botToast(ko ? '승인 요청이 없습니다.' : 'No pending requests.');
        return;
      }
      final id = requests.length == 1
          ? requests.single['id']
          : await _chooseDevice(
              ko,
              ko ? '기기 승인' : 'Approve device',
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final r in requests)
                    Builder(
                      builder: (ctx) => ShioriSettingRow(
                        title: r['device_id'] as String,
                        onTap: () => Navigator.pop(ctx, r['id']),
                      ),
                    ),
                ],
              ),
              {},
            );
      if (id == null || !mounted) return;
      final pair = await vault.challenge(
        state,
        requests.singleWhere((r) => r['id'] == id),
      );
      _PairAction? result;
      try {
        result = await _compare(device, pair, ko);
        if (result == _PairAction.approve) {
          await vault.decide(pair, matches: true);
        }
      } finally {
        if (!pair.finished && result != _PairAction.approve) {
          pair.dispose();
          try {
            await vault.decide(pair, matches: false);
          } catch (_) {}
        }
        pair.dispose();
      }
      return;
    }
    if (operation == 'rotate') {
      final confirmed = await _chooseDevice(
        ko,
        ko ? '다른 기기 승인 철회' : 'Revoke all other devices',
        Text(
          ko ? '암호화 키가 변경되고 다른 모든 기기는 다시 승인해야 합니다.' : 'The encryption key will change. All other devices will need approval again.',
        ),
        {'rotate': ko ? '철회' : 'Revoke'},
      );
      if (confirmed != null && mounted) {
        await vault.sync(snapshot: state, rotate: true);
      }
      return;
    }
    if (state.generation == 0) {
      await vault.sync(snapshot: state, confirmLocal: confirmLocal);
      return;
    }
    final side = await _chooseSettingSideGlitch(
      context,
      ko,
      _e2eeTitleGlitch(ko),
    );
    if (side == null || !mounted) return;
    final server = side == 'server';
    if (vault.hasLocalTrust) {
      try {
        await vault.sync(
          snapshot: state,
          preferServer: server,
          confirmLocal: confirmLocal,
        );
        return;
      } on E2eeFailureGlitch catch (e) {
        if (e.code != 'revoked') rethrow;
      }
    }
    while (mounted) {
      final pair = await device.request(state);
      try {
        final result = await _compare(device, pair, ko);
        if (result == null || !mounted) return;
        if (result == _PairAction.reset) {
          await device.cancel(pair);
          if (!mounted || !vault.current()) return;
          await _resetE2ee(vault, state, ko, confirmLocal);
          return;
        }
        state = await device.state();
        if (result == _PairAction.retry) continue;
        final seed = await device.accept(state, pair);
        await vault.sync(
          snapshot: state,
          joining: seed,
          confirmLocal: confirmLocal,
          preferServer: server,
        );
        return;
      } finally {
        if (!pair.finished) {
          try {
            await device.cancel(pair);
          } catch (_) {}
        }
        pair.dispose();
      }
    }
  }

  Future<void> _resetE2ee(
    E2eeVaultGlitch vault,
    E2eeSnapshotGlitch state,
    bool ko,
    Future<bool?> Function(Set<String>) confirmLocal,
  ) async {
    final session = ref.read(liveSyncAccountProviderGlitch).session;
    if (session == null || session.scope != vault.scope) return;
    final account = ref.read(liveSyncAccountProviderGlitch.notifier);
    bool current() =>
        mounted &&
        vault.current() &&
        identical(ref.read(liveSyncAccountProviderGlitch).session, session);
    var password = '';
    var waiting = false;
    String? error;
    Uri? qr;
    ResetVerificationGlitch? verification;
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, update) {
            final route = ModalRoute.of(ctx)!;
            bool active() => ctx.mounted && route.isCurrent && current();
            Future<void> verify() async {
              update(() {
                password = '';
                waiting = true;
                error = null;
              });
              try {
                final result = await account.verifyResetPasskey(
                  session,
                  state,
                  active: active,
                  openBrowser: (url) async {
                    if (!isTv) return _openPasskeyBrowserGlitch(url);
                    update(() => qr = url);
                    return true;
                  },
                );
                if (!active()) {
                  if (result != null) {
                    unawaited(account.cancelResetPasskey(session, result.flow));
                  }
                  return;
                }
                verification = result;
              } catch (e) {
                error = _settingsErrorTextGlitch(e, ko);
              } finally {
                if (ctx.mounted) {
                  update(() {
                    waiting = false;
                    qr = null;
                  });
                }
                if (!isTv) await _closePasskeyBrowserGlitch();
              }
            }

            return ShioriDialog(
              title: ko ? 'E2EE 초기화' : 'Reset E2EE',
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  spacing: ShioriSpace.s12,
                  children: [
                    Text(session.email),
                    Text(
                      ko
                          ? '서버에 암호화된 기존 API 키와 토큰은 복구할 수 없습니다. 다른 모든 기기는 다시 승인해야 합니다. 보관함과 진행도는 유지됩니다.'
                          : 'Encrypted API keys and tokens on the server cannot be restored. All other devices will need approval again. Your library and progress will be kept.',
                    ),
                    if (waiting) ...[
                      if (qr != null)
                        LiveSyncQrGlitch(uri: qr!, korean: ko, reset: true)
                      else
                        Text(
                          ko
                              ? '브라우저에서 패스키로 확인하세요.'
                              : 'Verify with your passkey in the browser.',
                        ),
                    ] else if (verification != null)
                      Text(ko ? '패스키 확인 완료' : 'Passkey verified')
                    else ...[
                      TextField(
                        obscureText: true,
                        autocorrect: false,
                        enableSuggestions: false,
                        decoration: InputDecoration(
                          labelText: ko ? '계정 비밀번호' : 'Account password',
                        ),
                        onChanged: (value) => update(() => password = value),
                      ),
                      if (account.supportsE2eeResetPasskey)
                        ShioriButton.secondary(
                          label: ko ? '패스키로 확인' : 'Verify with passkey',
                          onPressed: verify,
                        ),
                    ],
                    if (error != null) Text(error!),
                  ],
                ),
              ),
              actions: [
                ShioriButton.quiet(
                  onPressed: () => Navigator.pop(ctx),
                  label: ko ? '취소' : 'Cancel',
                ),
                ShioriButton(
                  destructive: true,
                  onPressed: password.isEmpty && verification == null
                      ? null
                      : () => Navigator.pop(ctx, true),
                  label: ko ? '초기화' : 'Reset',
                ),
              ],
            );
          },
        ),
      );
      if (confirmed != true || !current()) return;
      final proof = verification;
      if (proof != null && proof.expires <= vault.device.now()) {
        throw const LiveSyncErrorGlitch('passkey_expired');
      }
      await vault.sync(
        snapshot: state,
        reset: E2eeResetGlitch(
          password: proof == null ? password : null,
          proof: proof?.proof,
          token: session.accessToken,
          expires: proof?.expires ?? vault.device.now() + 270,
        ),
        confirmLocal: confirmLocal,
      );
    } finally {
      final flow = verification?.flow;
      if (flow != null) unawaited(account.cancelResetPasskey(session, flow));
    }
  }

  Future<_PairAction?> _compare(
    E2eeDeviceGlitch device,
    E2eePairGlitch pair,
    bool ko,
  ) async {
    if (!mounted) return null;
    return showDialog<_PairAction>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _Comparison(
        device,
        pair,
        ko,
        ref.read(liveSyncAccountProviderGlitch.notifier).supportsE2eeReset,
      ),
    );
  }
}

class _Comparison extends StatefulWidget {
  const _Comparison(this.device, this.pair, this.ko, this.canReset);
  final bool canReset;
  final E2eeDeviceGlitch device;
  final E2eePairGlitch pair;
  final bool ko;
  @override
  State<_Comparison> createState() => _ComparisonState();
}

class _ComparisonState extends State<_Comparison> {
  String? _error;
  Timer? _timer;
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_poll());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _close([_PairAction? result]) {
    if (!mounted || _closed || ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    _closed = true;
    Navigator.pop(context, result);
  }

  Future<void> _poll() async {
    final pair = widget.pair, device = widget.device;
    try {
      if (device.now() >= pair.expires) {
        throw const E2eeFailureGlitch('expired');
      }
      final state = await device.state();
      if (!mounted || _closed) return;
      if (pair.joining &&
          pair.digits != null &&
          state.approvals.any((a) => a['id'] == pair.id)) {
        _close(_PairAction.approve);
        return;
      }
      final previous = pair.digits;
      await device.advance(state, pair);
      if (!mounted || _closed) return;
      if (previous != pair.digits) setState(() {});
      _timer = Timer(const Duration(seconds: 1), _poll);
    } catch (e) {
      if (mounted && !_closed) {
        setState(
          () => _error = e is E2eeFailureGlitch
              ? _deviceError(widget.ko, e.code)
              : _settingsErrorTextGlitch(e, widget.ko),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ko = widget.ko, pair = widget.pair, digits = pair.digits;
    final ready = digits != null && _error == null;
    return ShioriDialog(
      title: ko ? '기기 승인' : 'Approve device',
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (ready) ...[
              Semantics(
                label: digits.split('').join(' '),
                excludeSemantics: true,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    digits,
                    style: context.shiori.text.screenTitle.copyWith(
                      color: context.shiori.color.fg,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: ShioriSpace.s12),
              Text(
                pair.joining
                    ? (ko
                          ? '두 기기의 숫자가 같으면 기존 기기에서 승인하세요.'
                          : 'If both numbers match, approve on your trusted device.')
                    : (ko
                          ? '본인이 요청한 새 기기와 숫자 6자리가 모두 같을 때만 승인하세요.'
                          : 'Approve only if all six digits match on your own new device.'),
              ),
            ] else
              Text(
                _error ??
                    (pair.joining
                        ? (ko
                              ? '기존 기기의 설정 동기화에서 기기 승인을 선택하세요.'
                              : 'Select Approve device in Sync settings on your trusted device.')
                        : (ko
                              ? '새 기기의 응답을 기다립니다.'
                              : 'Waiting for the new device.')),
              ),
          ],
        ),
      ),
      actions: [
        ShioriButton.quiet(
          onPressed: () => _close(),
          label: ready && !pair.joining
              ? (ko ? '불일치 거절' : 'Reject mismatch')
              : (ko ? '취소' : 'Cancel'),
        ),
        if (widget.canReset && pair.joining && digits == null && _error == null)
          ShioriButton.quiet(
            destructive: true,
            onPressed: () => _close(_PairAction.reset),
            label: ko ? 'E2EE 초기화' : 'Reset E2EE',
          ),
        if (ready && !pair.joining)
          ShioriButton(
            onPressed: () => _close(_PairAction.approve),
            label: ko ? '일치 승인' : 'Approve match',
          ),
        if (_error != null && pair.joining)
          ShioriButton(
            onPressed: () => _close(_PairAction.retry),
            label: ko ? '다시 시도' : 'Retry',
          ),
      ],
    );
  }
}
