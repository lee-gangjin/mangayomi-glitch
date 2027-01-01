import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/services/wireguard/exit_assistant_glitch.dart';
import 'package:mangayomi/services/wireguard/exit_route_glitch.dart';
import 'package:mangayomi/services/wireguard/exit_store_glitch.dart';
import 'package:mangayomi/services/wireguard/exit_tunnels_glitch.dart';
import 'package:mangayomi/services/wireguard/wireguard_tunnel_glitch.dart';
import 'package:mangayomi/utils/locale_glitch.dart';
import 'package:mangayomi/utils/toast_glitch.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';

const _maxConfigBytesGlitch = 65536;

class WireguardTileGlitch extends StatelessWidget {
  const WireguardTileGlitch({super.key});

  @override
  Widget build(BuildContext context) => ShioriSettingRow(
    key: const ValueKey('glitch-wireguard'),
    title: 'WireGuard',
    onTap: () => context.push('/glitchWireguard'),
  );
}

String? exitEndpointHostGlitch(String config) {
  final endpoint = RegExp(
    r'^\s*Endpoint\s*=\s*([^#\n]+)',
    multiLine: true,
    caseSensitive: false,
  ).firstMatch(config)?[1]?.trim();
  if (endpoint == null) return null;
  final colon = endpoint.lastIndexOf(':');
  return colon < 0 ? endpoint : endpoint.substring(0, colon);
}

String exitStatusTextGlitch(
  bool ko, {
  WireguardStatusGlitch? status,
  bool starting = false,
  String? failed,
}) {
  if (starting) return ko ? '연결 중' : 'Connecting';
  if (status?.error case final error?) return error;
  final age = status?.handshakeAge;
  if (age != null) {
    final text = age.inSeconds < 60
        ? (ko ? '${age.inSeconds}초' : '${age.inSeconds} s')
        : (ko ? '${age.inMinutes}분' : '${age.inMinutes} min');
    return ko
        ? '연결됨 · 마지막 핸드셰이크 $text 전'
        : 'Connected · last handshake $text ago';
  }
  if (status != null) return ko ? '연결 중' : 'Connecting';
  return failed ?? (ko ? '시작 안 함' : 'Not started');
}

final exitNodeEndpointGlitchProvider = FutureProvider.autoDispose
    .family<String?, String>((ref, id) async {
      ref.watch(exitNodesGlitchProvider);
      final config = await ref
          .read(exitNodesGlitchProvider.notifier)
          .config(id);
      return config == null || config.trim().isEmpty
          ? null
          : exitEndpointHostGlitch(config) ?? '';
    });

class WireguardScreenGlitch extends ConsumerStatefulWidget {
  const WireguardScreenGlitch({
    super.key,
    this.assistantOffered = exitAssistantOfferedGlitch,
  });

  final Future<bool> Function() assistantOffered;

  @override
  ConsumerState<WireguardScreenGlitch> createState() =>
      _WireguardScreenStateGlitch();
}

class _WireguardScreenStateGlitch extends ConsumerState<WireguardScreenGlitch>
    with WidgetsBindingObserver {
  final _failed = <String, String>{};
  late final Future<bool> _offered = widget.assistantOffered();
  Timer? _poll;

  bool get _ko => context.koGlitch;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startPoll();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _poll?.cancel();
    if (state == AppLifecycleState.resumed) _startPoll();
  }

  void _startPoll() {
    _poll = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && (ModalRoute.of(context)?.isCurrent ?? true)) {
        setState(() {});
      }
    });
  }

  ExitNodesNotifierGlitch get _nodes =>
      ref.read(exitNodesGlitchProvider.notifier);

  String _invalid(String message) =>
      '${_ko ? '잘못된 설정' : 'Invalid config'}: $message';

  Future<({String name, String config})?> _pick() async {
    final picked = await FilePicker.pickFiles(type: FileType.any);
    final path = picked.singleOrNull?.path;
    if (path == null) return null;
    String? error;
    var config = '';
    try {
      final file = File(path);
      if (await file.length() > _maxConfigBytesGlitch) {
        error = _ko ? '파일이 너무 큽니다' : 'file is too large';
      } else {
        config = await file.readAsString();
        error = checkWireguardConfigGlitch(config);
      }
    } on FileSystemException catch (failure) {
      error = failure.message;
    } on FormatException {
      error = _ko ? '텍스트 파일이 아닙니다' : 'file is not text';
    }
    if (error != null) {
      if (mounted) botToast(_invalid(error), second: 6);
      return null;
    }
    final file = path.split(RegExp(r'[/\\]')).last;
    final dot = file.lastIndexOf('.');
    return (name: dot > 0 ? file.substring(0, dot) : file, config: config);
  }

  Future<void> _form({
    required String title,
    String name = '',
    String config = '',
    bool askName = true,
    bool askConfig = false,
    required Future<void> Function(String name, String config) save,
  }) {
    String? nameError, configError;
    var busy = false;
    return showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) {
          final ko = context.koGlitch;
          Future<void> submit() async {
            final invalid = askConfig
                ? checkWireguardConfigGlitch(config)
                : null;
            if (invalid != null) {
              setLocal(() => configError = _invalid(invalid));
              return;
            }
            setLocal(() {
              busy = true;
              nameError = configError = null;
            });
            try {
              await save(name, config);
              if (context.mounted) Navigator.pop(context);
            } on FormatException catch (error) {
              if (!context.mounted) return;
              setLocal(() {
                busy = false;
                nameError = error.message.contains('exists')
                    ? (ko
                          ? '같은 이름의 출구 노드가 있습니다.'
                          : 'An exit node with this name exists.')
                    : (ko ? '사용할 수 없는 이름입니다.' : 'This name cannot be used.');
              });
            } catch (_) {
              if (!context.mounted) return;
              setLocal(() => busy = false);
              toastSaveFailedGlitch(context);
            }
          }

          return ShioriDialog(
            title: title,
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (askName)
                    TextFormField(
                      key: const ValueKey('glitch-exit-node-name'),
                      initialValue: name,
                      autofocus: true,
                      maxLength: 100,
                      decoration: InputDecoration(
                        labelText: ko ? '이름' : 'Name',
                        errorText: nameError,
                      ),
                      onChanged: (value) => name = value,
                    ),
                  if (askName && askConfig)
                    const SizedBox(height: ShioriSpace.s8),
                  if (askConfig)
                    TextFormField(
                      key: const ValueKey('glitch-exit-node-config'),
                      autocorrect: false,
                      enableSuggestions: false,
                      minLines: 3,
                      maxLines: 6,
                      decoration: InputDecoration(
                        labelText: ko ? 'WireGuard 설정' : 'WireGuard config',
                        errorText: configError,
                        errorMaxLines: 3,
                      ),
                      onChanged: (value) => config = value,
                    ),
                ],
              ),
            ),
            actions: [
              ShioriButton.quiet(
                onPressed: () => Navigator.pop(context),
                label: ko ? '취소' : 'Cancel',
              ),
              ShioriButton(
                onPressed: busy ? null : submit,
                label: ko ? '저장' : 'Save',
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _add({bool file = false}) async {
    final picked = file ? await _pick() : null;
    if (!mounted || file && picked == null) return;
    await _form(
      title: _ko ? '출구 노드 추가' : 'Add exit node',
      name: picked?.name ?? '',
      config: picked?.config ?? '',
      askConfig: !file,
      save: _nodes.add,
    );
  }

  Future<void> _replace(ExitNodeGlitch node, {bool file = false}) async {
    if (file) {
      final picked = await _pick();
      if (picked == null) return;
      try {
        await _nodes.edit(node.id, config: picked.config);
      } catch (_) {
        if (mounted) toastSaveFailedGlitch(context);
      }
    } else {
      await _form(
        title: _ko ? '설정 교체' : 'Replace config',
        askName: false,
        askConfig: true,
        save: (_, config) => _nodes.edit(node.id, config: config),
      );
    }
    if (mounted) setState(() => _failed.remove(node.id));
  }

  Future<void> _test(ExitNodeGlitch node) async {
    final ko = _ko;
    setState(() => _failed.remove(node.id));
    final started = ExitTunnelsGlitch.instance.portFor(node.exit);
    setState(() {});
    try {
      await started;
      botToast(
        ko ? '${node.name}: 핸드셰이크 성공' : '${node.name}: handshake succeeded',
        second: 4,
      );
    } catch (error) {
      final reason = error is ExitUnavailableGlitch ? error.reason : '$error';
      if (mounted) setState(() => _failed[node.id] = reason);
      botToast(
        '${ko ? '${node.name}: 연결 실패' : '${node.name}: connection failed'}\n$reason',
        second: 6,
      );
    }
    if (mounted) setState(() {});
  }

  Future<void> _delete(ExitNodeGlitch node) async {
    final ko = _ko;
    final used = SourceExitGlitch.current.values
        .where((exit) => exit == node.exit)
        .length;
    final confirmed = await showShioriConfirm(
      context,
      title: ko ? '출구 노드 삭제' : 'Delete exit node',
      message: [
        ko ? '${node.name} 노드가 삭제됩니다.' : '${node.name} is deleted.',
        if (used > 0)
          ko
              ? '이 노드를 쓰는 소스 $used개는 다른 출구를 지정할 때까지 불러오지 못합니다.'
              : used == 1
              ? '1 source using it stops loading until another exit is chosen.'
              : '$used sources using it stop loading until another exit is chosen.',
      ].join(' '),
      confirmLabel: ko ? '삭제' : 'Delete',
      cancelLabel: ko ? '취소' : 'Cancel',
      destructive: true,
    );
    if (!confirmed) return;
    try {
      await _nodes.remove(node.id);
      _failed.remove(node.id);
    } catch (_) {
      if (mounted) toastSaveFailedGlitch(context);
    }
  }

  Future<void> _actions(ExitNodeGlitch node) async {
    final ko = _ko;
    final action = await showShioriChoice<String>(
      context,
      title: node.name,
      options: [
        ShioriChoice('test', ko ? '연결 테스트' : 'Test connection'),
        ShioriChoice('rename', ko ? '이름 변경' : 'Rename'),
        ShioriChoice('file', ko ? '설정 파일로 교체' : 'Replace config from file'),
        ShioriChoice(
          'paste',
          ko ? '붙여넣은 설정으로 교체' : 'Replace config with pasted text',
        ),
        ShioriChoice('delete', ko ? '삭제' : 'Delete'),
      ],
    );
    if (!mounted) return;
    switch (action) {
      case 'test':
        await _test(node);
      case 'rename':
        await _form(
          title: ko ? '이름 변경' : 'Rename',
          name: node.name,
          save: (name, _) => _nodes.edit(node.id, name: name),
        );
      case 'file':
        await _replace(node, file: true);
      case 'paste':
        await _replace(node);
      case 'delete':
        await _delete(node);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ko = _ko;
    final nodes = ref.watch(exitNodesGlitchProvider).asData?.value ?? const [];
    final tunnels = ExitTunnelsGlitch.instance;
    return Scaffold(
      appBar: AppBar(title: const Text('WireGuard')),
      body: SingleChildScrollView(
        padding: pageInsets(context),
        child: Column(
          children: [
            ShioriSettingsGroup(
              title: ko ? '출구 노드' : 'Exit nodes',
              children: [
                ShioriSettingRow(
                  key: const ValueKey('glitch-exit-node-import'),
                  title: ko ? '설정 파일 가져오기' : 'Import config file',
                  icon: Symbols.upload_file_rounded,
                  onTap: () => _add(file: true),
                ),
                ShioriSettingRow(
                  key: const ValueKey('glitch-exit-node-paste'),
                  title: ko ? '설정 붙여넣기' : 'Paste config',
                  icon: Symbols.content_paste_rounded,
                  onTap: _add,
                ),
                if (nodes.isEmpty)
                  ShioriSettingRow(
                    title: ko ? '등록된 출구 노드 없음' : 'No exit nodes',
                    enabled: false,
                  ),
                for (final node in nodes)
                  ShioriSettingRow(
                    key: ValueKey('glitch-exit-node-${node.id}'),
                    title: node.name,
                    subtitle: [
                      switch (ref.watch(
                        exitNodeEndpointGlitchProvider(node.id),
                      )) {
                        AsyncData(:final value) =>
                          value ?? (ko ? '설정 없음' : 'No config'),
                        _ => '',
                      },
                      exitStatusTextGlitch(
                        ko,
                        status: tunnels.status(node.exit),
                        starting: tunnels.starting(node.exit),
                        failed: _failed[node.id],
                      ),
                    ].where((line) => line.isNotEmpty).join('\n'),
                    onTap: () => _actions(node),
                  ),
              ],
            ),
            ShioriSettingsGroup(
              title: ko ? '글리치 어시스턴트' : 'Glitch Assistant',
              children: [
                FutureBuilder(
                  future: _offered,
                  builder: (context, offered) => ShioriSettingRow(
                    key: const ValueKey('glitch-exit-assistant'),
                    title: ko ? '어시스턴트 출구' : 'Assistant exit',
                    subtitle: switch (offered.data) {
                      null => ko ? '확인 중' : 'Checking',
                      true => ko ? '제공함' : 'Offered',
                      false => ko ? '제공 안 함' : 'Not offered',
                    },
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
