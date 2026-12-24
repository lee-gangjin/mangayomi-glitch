import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:shiori/shiori.dart';

import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/glitch/services/translate/assistant_admin_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';
import 'package:mangayomi/glitch/utils/toast_glitch.dart';
import 'package:mangayomi/utils/platform_utils.dart';

class AssistantAdminScreenGlitch extends ConsumerStatefulWidget {
  const AssistantAdminScreenGlitch({super.key});

  @override
  ConsumerState<AssistantAdminScreenGlitch> createState() => _State();
}

class _State extends ConsumerState<AssistantAdminScreenGlitch> {
  Map<String, dynamic>? _state;
  List<dynamic> _cache = const [];
  String? _error;
  bool _busy = false;
  Timer? _timer;
  int _reconnecting = 0;
  bool get ko => context.koGlitch;
  String label(String korean, String english) => ko ? korean : english;

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<RemoteUpscaleConfigGlitch> _config() =>
      ref.read(remoteUpscaleConfigProviderGlitch.future);

  String _reason(Object e) {
    final code = e is HttpException ? e.message : e.runtimeType.toString();
    return switch (code) {
      'assistant_update_required' => label(
        '어시스턴트를 먼저 업데이트하세요.',
        'Update Assistant first.',
      ),
      'token_required' => label(
        '서버에 토큰을 먼저 설정하세요.',
        'Set a server token locally first.',
      ),
      'unauthorized' => label('서버 토큰을 확인하세요.', 'Check the server token.'),
      'reconnect_required' => label(
        '서버 주소와 토큰을 확인한 뒤 다시 연결하세요.',
        'Check the server address and token, then reconnect.',
      ),
      _ => code,
    };
  }

  Future<void> _load() async {
    if (_busy || !mounted) return;
    try {
      final state = await assistantAdminGlitch(await _config(), '/api/state');
      if (!mounted) return;
      final cache = await assistantAdminGlitch(
        await _config(),
        '/api/translation/cache',
      );
      if (!mounted) return;
      setState(() {
        _state = state;
        _cache = cache['series'] is List ? cache['series'] as List : const [];
        _error = null;
        _reconnecting = 0;
      });
      _timer?.cancel();
      if (state['install']?['busy'] == true ||
          (state['update']?['stage'] ?? '') != '' ||
          state['remote']?['busy'] == true) {
        _timer = Timer(const Duration(seconds: 2), _load);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = _reason(e));
        if ((_state?['update']?['stage'] ?? '') != '' && _reconnecting++ < 60) {
          _timer = Timer(const Duration(seconds: 2), _load);
        }
      }
    }
  }

  Future<void> _run(String path, Map<String, Object?> body) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final connection = ref.read(remoteUpscaleConfigProviderGlitch.notifier);
    try {
      final old = await _config();
      var next = old;
      if (path == '/api/settings') {
        if (body['Token'] case final String token) {
          next = next.copyWith(token: token);
        }
        if (body['Listen'] case final String listen) {
          final address = Uri.tryParse(
            'http://${listen.startsWith(':') ? 'localhost$listen' : listen}',
          );
          if (address != null && address.hasPort) {
            next = next.copyWith(
              url: Uri.parse(old.url).replace(port: address.port).toString(),
            );
          }
        }
      }
      await assistantAdminGlitch(old, path, body);
      Map<String, dynamic>? state;
      var connectedWithNew = false;
      for (var i = 0; i < 60; i++) {
        await Future<void>.delayed(const Duration(seconds: 1));
        try {
          state = await assistantAdminGlitch(next, '/api/state');
          connectedWithNew = true;
        } catch (_) {
          try {
            state = await assistantAdminGlitch(old, '/api/state');
            connectedWithNew = false;
          } catch (_) {
            continue;
          }
        }
        if (state['remote']?['busy'] != true) break;
      }
      if (state == null || state['remote']?['busy'] == true) {
        throw const HttpException('reconnect_required');
      }
      if ((state['remote']?['error'] ?? '') != '') {
        if (mounted) setState(() => _state = state);
        throw HttpException(state['remote']['error'] as String);
      }
      if (connectedWithNew &&
          (next.token != old.token || next.url != old.url)) {
        await connection.set(next);
      }
      if (mounted) setState(() => _state = state);
    } catch (e) {
      if (mounted) {
        setState(() => _error = _reason(e));
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        if (_error == null) unawaited(_load());
      }
    }
  }

  Future<void> _edit(
    String field,
    String title, {
    bool secret = false,
    bool number = false,
    int? minimum,
    int? maximum,
    int unit = 1,
    bool multiline = false,
    String? reset,
    String? Function(String)? check,
  }) async {
    final form = GlobalKey<FormState>();
    final current = _state!['settings'][field];
    final controller = TextEditingController(
      text: secret
          ? ''
          : current is num && unit > 1
          ? '${current ~/ unit}'
          : '$current',
    );
    final value = await showDialog<String>(
      context: context,
      builder: (context) => ShioriDialog(
        title: title,
        content: Form(
          key: form,
          child: TextFormField(
            validator: number
                ? (text) {
                    final value = int.tryParse(text?.trim() ?? '');
                    if (value == null) {
                      return label('정수를 입력하세요.', 'Enter a whole number.');
                    }
                    if (minimum != null && value < minimum) {
                      return label(
                        '$minimum 이상을 입력하세요.',
                        'Enter $minimum or more.',
                      );
                    }
                    if (maximum != null && value > maximum) {
                      return label(
                        '$maximum 이하를 입력하세요.',
                        'Enter $maximum or less.',
                      );
                    }
                    return null;
                  }
                : check == null
                ? null
                : (text) => check(text?.trim() ?? ''),
            controller: controller,
            autofocus: true,
            obscureText: secret,
            autocorrect: false,
            enableSuggestions: false,
            maxLines: multiline ? 8 : 1,
            keyboardType: number
                ? TextInputType.number
                : multiline
                ? TextInputType.multiline
                : TextInputType.text,
            decoration: InputDecoration(
              hintText: secret && _state!['${field}Configured'] == true
                  ? label('새 값', 'New value')
                  : null,
            ),
          ),
        ),
        actions: [
          if (reset != null)
            ShioriButton.quiet(
              onPressed: () => Navigator.pop(context, reset),
              label: label('기본값 초기화', 'Reset to default'),
            ),
          if (secret && field != 'Token')
            ShioriButton.quiet(
              onPressed: () => Navigator.pop(context, ''),
              label: label('키 삭제', 'Delete key'),
            ),
          ShioriButton.quiet(
            onPressed: () => Navigator.pop(context),
            label: label('취소', 'Cancel'),
          ),
          ShioriButton(
            onPressed: () {
              if (form.currentState!.validate() &&
                  (!secret || controller.text.trim().isNotEmpty)) {
                Navigator.pop(context, controller.text.trim());
              }
            },
            label: label('저장', 'Save'),
          ),
        ],
      ),
    );
    if (value == null || !mounted) return;
    final Object parsed = number ? int.parse(value) * unit : value;
    await _run('/api/settings', {field: parsed});
  }

  Future<void> _model(String field, String title, {String? provider}) async {
    try {
      final List<dynamic> models;
      if (provider == null) {
        models = (_state!['translateModels'] as List)
            .where(
              (model) => field != 'LocalApiModel' || model['cloud'] != true,
            )
            .toList();
      } else {
        final result = await assistantAdminGlitch(
          await _config(),
          '/api/translation/models',
          {'provider': provider},
        );
        models = result['models'] as List;
      }
      if (!mounted) return;
      final selected = await showShioriChoice<String>(
        context,
        title: title,
        selected: '${(_state?['settings'] as Map?)?[field] ?? ''}',
        options: [
          for (final model in models)
            ShioriChoice(
              '${model['name'] ?? model['id']}',
              '${model['title'] ?? model['name'] ?? model['id']}',
            ),
        ],
      );
      if (selected != null && mounted) {
        await _run('/api/settings', {field: selected});
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = _reason(e));
      }
    }
  }

  Future<void> _deleteCache(String? series) async {
    final yes = await showShioriConfirm(
      context,
      title: series == null
          ? label('번역 캐시 전체 삭제', 'Delete all cached translations')
          : label('번역 캐시 삭제', 'Delete cached translations'),
      message: series == null
          ? label(
              '어시스턴트에 저장된 모든 작품의 번역이 삭제됩니다.',
              'Translations stored on the assistant for every series are deleted.',
            )
          : label(
              '$series의 저장된 번역이 삭제됩니다.',
              'Stored translations of $series are deleted.',
            ),
      confirmLabel: label('삭제', 'Delete'),
      cancelLabel: label('취소', 'Cancel'),
      destructive: true,
    );
    if (yes == true && mounted) {
      await _run('/api/translation/cache/delete', {
        if (series == null) 'all': true else 'series': series,
      });
    }
  }

  String _cacheSummary(Map entry) {
    final pages = entry['pages'] ?? 0;
    final novels = entry['novels'] ?? 0;
    final bytes = (entry['bytes'] ?? 0) as num;
    final size = bytes >= 1 << 20
        ? '${(bytes / (1 << 20)).toStringAsFixed(1)} MB'
        : '${(bytes / 1024).round()} KB';
    return label(
      '회차 ${entry['chapters'] ?? 0} · 만화 페이지 $pages · 소설 회차 $novels · $size',
      'Chapters ${entry['chapters'] ?? 0} · manga pages $pages · novel chapters $novels · $size',
    );
  }

  String? _dnsCheck(String value) {
    if (value.isEmpty || InternetAddress.tryParse(value) != null) return null;
    final match = RegExp(r'^(?:\[(.+)\]|([\d.]+)):(\d{1,5})$')
        .firstMatch(value);
    if (match != null &&
        InternetAddress.tryParse(match[1] ?? match[2]!) != null &&
        int.parse(match[3]!) <= 65535) {
      return null;
    }
    return label('IP 주소 또는 IP:포트를 입력하세요.', 'Enter an IP address or IP:port.');
  }

  String? _urlCheck(String value) {
    final url = Uri.tryParse(value);
    if (url != null &&
        url.hasAuthority &&
        (url.isScheme('https') || url.isScheme('http'))) {
      return null;
    }
    return label('https:// 주소를 입력하세요.', 'Enter an https:// address.');
  }

  String? _subnetCheck(String value) {
    final parts = value.split('/');
    final prefix = parts.length == 2 ? int.tryParse(parts[1]) : null;
    if (prefix != null &&
        prefix >= 16 &&
        prefix <= 29 &&
        InternetAddress.tryParse(parts[0])?.type == InternetAddressType.IPv4) {
      return null;
    }
    return label('a.b.c.d/16~29 형식으로 입력하세요.', 'Enter a.b.c.d/16 to /29.');
  }

  String _seen(Object? seconds) {
    if (seconds is! int) return '';
    final age = DateTime.now().difference(
      DateTime.fromMillisecondsSinceEpoch(seconds * 1000),
    );
    if (age.inHours < 1) return label('1시간 이내 접속', 'Seen within 1 hour');
    if (age.inHours < 48) {
      return label('${age.inHours}시간 전 접속', 'Seen ${age.inHours} h ago');
    }
    return label('${age.inDays}일 전 접속', 'Seen ${age.inDays} d ago');
  }

  bool _confirmingDelete = false;

  bool _canRemoveTool(Map tool) =>
      !_busy &&
      tool['removable'] == true &&
      (tool['removeBlocked'] ?? '') == '' &&
      _state?['install']?['busy'] != true &&
      (_state?['update']?['stage'] ?? '') == '' &&
      _state?['remote']?['busy'] != true;

  Future<void> _removeTool(Map tool) async {
    if (_confirmingDelete || !_canRemoveTool(tool)) return;
    _confirmingDelete = true;
    try {
      final yes = await showShioriConfirm(
        context,
        title: label('모델 삭제', 'Delete model'),
        message: label(
          "${tool['name']} 모델이 영구 삭제됩니다. 서버가 재시작되어 진행 중인 업스케일과 번역이 중단됩니다.",
          "${tool['name']} will be permanently deleted. The server will restart and interrupt ongoing upscaling and translation.",
        ),
        confirmLabel: label('삭제', 'Delete'),
        cancelLabel: label('취소', 'Cancel'),
        destructive: true,
      );
      final current = (_state?['tools'] as List? ?? const [])
          .whereType<Map>()
          .where((value) => value['name'] == tool['name'])
          .firstOrNull;
      if (yes == true &&
          mounted &&
          current != null &&
          _canRemoveTool(current)) {
        await _run('/api/tools/delete', {
          'name': tool['name'],
          'confirm': true,
        });
      }
    } finally {
      _confirmingDelete = false;
    }
  }

  Future<void> _removePeer(Map peer) async {
    final name = '${peer['label'] ?? ''}'.isEmpty
        ? '${peer['address']}'
        : '${peer['label']}';
    final yes = await showShioriConfirm(
      context,
      title: label('기기 삭제', 'Remove peer'),
      message: label(
        '$name 기기가 출구 노드에서 삭제됩니다.',
        '$name is removed from the exit node.',
      ),
      confirmLabel: label('삭제', 'Remove'),
      cancelLabel: label('취소', 'Cancel'),
      destructive: true,
    );
    if (yes == true && mounted) {
      await _run('/api/wireguard/peer/delete', {'address': peer['address']});
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = _state?['settings'] as Map?;
    final update = _state?['update'] as Map?;
    final install = _state?['install'] as Map?;
    final wireguard = _state?['wireguard'] as Map?;
    final cast = _state?['cast'] as Map?;
    final instructionDefaults =
        _state?['translationInstructionDefaults'] as Map?;
    final peers = wireguard?['peer_list'] is List
        ? (wireguard!['peer_list'] as List).whereType<Map>().toList()
        : const <Map>[];
    Widget field(
      String key,
      String korean,
      String english, {
      bool secret = false,
      bool number = false,
      int? minimum,
      int? maximum,
      int unit = 1,
      bool multiline = false,
      String? reset,
      bool model = false,
      String? provider,
      String? Function(String)? check,
      String? empty,
    }) {
      final title = label(korean, english);
      final raw = settings?[key];
      final value = raw is num && unit > 1 ? '${raw ~/ unit}' : '${raw ?? ''}';
      return ShioriSettingRow(
        key: ValueKey('assistant-$key'),
        title: title,
        subtitle: secret
            ? (_state?['${key}Configured'] == true ? '••••••' : '—')
            : value.isEmpty
            ? empty
            : value,
        enabled: !_busy,
        onTap: () => model
            ? _model(key, title, provider: provider)
            : _edit(
                key,
                title,
                secret: secret,
                number: number,
                minimum: minimum,
                maximum: maximum,
                unit: unit,
                multiline: multiline,
                reset: reset,
                check: check,
              ),
      );
    }

    Widget toggle(String key, String korean, String english) => ShioriSwitchRow(
      key: ValueKey('assistant-$key'),
      title: label(korean, english),
      value: settings?[key] == true,
      onChanged: _busy ? null : (v) => _run('/api/settings', {key: v}),
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(label('원격 설정', 'Remote settings')),
        actions: [
          IconButton(
            onPressed: _busy ? null : _load,
            icon: const Icon(Icons.refresh),
            tooltip: label('새로고침', 'Refresh'),
          ),
        ],
      ),
      body: ListView(
        padding: pageInsets(context),
        children: [
          if (_busy || (_state == null && _error == null))
            const ShioriProgressBar(height: 2),
          if (_error != null) ShioriSettingRow(title: _error!),
          if (settings != null) ...[
            ShioriSettingsGroup(
              title: label('서버', 'Server'),
              children: [
                ShioriSettingRow(
                  title: label('버전', 'Version'),
                  subtitle: '${_state!['version']}',
                ),
                ShioriSettingRow(
                  key: const ValueKey('assistant-update-check'),
                  title: label('업데이트 확인', 'Check for updates'),
                  subtitle: '${update?['latest'] ?? ''}',
                  onTap: _busy ? null : () => _run('/api/update/check', {}),
                ),
                if ((update?['error'] ?? '') != '')
                  ShioriSettingRow(title: '${update!['error']}'),
                if ((update?['stage'] ?? '') != '')
                  ShioriSettingRow(
                    title: '${update!['stage']}',
                    trailing: toastSpinnerGlitch(context),
                  ),
                if (update?['newer'] == true)
                  ShioriSettingRow(
                    key: const ValueKey('assistant-update-install'),
                    title: label('업데이트', 'Update'),
                    enabled: !_busy && (update?['stage'] ?? '') == '',
                    onTap: () async {
                      final yes = await showShioriConfirm(
                        context,
                        title: label('어시스턴트 업데이트', 'Update Assistant'),
                        message: label(
                          '업데이트 후 서버가 재시작됩니다.',
                          'The server will restart after updating.',
                        ),
                        confirmLabel: label('업데이트', 'Update'),
                        cancelLabel: label('취소', 'Cancel'),
                        destructive: false,
                      );
                      if (yes == true && mounted) {
                        await _run('/api/update/install', {});
                      }
                    },
                  ),
                field('Listen', '수신 주소', 'Listen address'),
                field('Token', '서버 토큰', 'Server token', secret: true),
                if (settings.containsKey('TrayMode'))
                  toggle(
                    'TrayMode',
                    '트레이 모드 (닫으면 트레이로)',
                    'Tray mode (close to tray)',
                  ),
              ],
            ),
            ShioriSettingsGroup(
              title: label('업스케일', 'Upscale'),
              children: [
                field(
                  'Concurrency',
                  '동시 처리 수',
                  'Concurrency',
                  number: true,
                  minimum: 1,
                  maximum: 100,
                ),
                field(
                  'MaxPixels',
                  '최대 픽셀(0=제한 없음)',
                  'Maximum pixels (0 = no limit)',
                  number: true,
                  minimum: 0,
                ),
              ],
            ),
            ShioriSettingsGroup(
              title: label('글자 인식', 'OCR'),
              children: [
                field(
                  'OCRConcurrency',
                  '글자 인식 동시 처리 수',
                  'OCR concurrency',
                  number: true,
                  minimum: 1,
                  maximum: 100,
                ),
                toggle('OCRWarm', '글자 인식 미리 적재', 'Preload OCR'),
              ],
            ),
            ShioriSettingsGroup(
              title: label('번역', 'Translation'),
              children: [
                if (settings.containsKey('TranslateModel'))
                  field(
                    'TranslateModel',
                    '번역 모델 (만화·소설)',
                    'Translation model (manga and novel)',
                    model: true,
                  )
                else ...[
                  field(
                    'TranslateManga',
                    '만화 번역 모델',
                    'Manga model',
                    model: true,
                  ),
                  field(
                    'TranslateNovel',
                    '소설 번역 모델',
                    'Novel model',
                    model: true,
                  ),
                ],
                if (settings.containsKey('LocalApiModel'))
                  field(
                    'LocalApiModel',
                    '로컬 API 모델',
                    'Local API model',
                    model: true,
                  ),
                if (settings.containsKey('LlmContext'))
                  field(
                    'LlmContext',
                    '로컬 모델 컨텍스트(토큰)',
                    'Local model context (tokens)',
                    number: true,
                    minimum: 1024,
                    maximum: 262144,
                  ),
                if (settings.containsKey('TranslateModel'))
                  toggle(
                    'TranslateWarm',
                    '마지막 사용 로컬 모델 미리 적재',
                    'Preload last used local model',
                  )
                else
                  toggle('TranslateWarm', '번역 모델 미리 적재', 'Preload translation'),
                if (settings.containsKey('LocalApi'))
                  toggle(
                    'LocalApi',
                    '로컬 모델 OpenAI 호환 API',
                    'Local model OpenAI-compatible API',
                  ),
                field(
                  'OpenaiApiKey',
                  'OpenAI API 키',
                  'OpenAI API key',
                  secret: true,
                ),
                field(
                  'OpenaiModel',
                  'OpenAI 번역 모델',
                  'OpenAI translation model',
                  model: true,
                  provider: 'openai',
                ),
                field(
                  'ClaudeApiKey',
                  'Claude API 키',
                  'Claude API key',
                  secret: true,
                ),
                field(
                  'ClaudeModel',
                  'Claude 번역 모델',
                  'Claude translation model',
                  model: true,
                  provider: 'claude',
                ),
              ],
            ),
            if (settings.containsKey('DownloadMaxBytes'))
              ShioriSettingsGroup(
                title: label('다운로드 위임', 'Delegated downloads'),
                children: [
                  field(
                    'DownloadMaxBytes',
                    '결과 보관 한도(GiB)',
                    'Result storage limit (GiB)',
                    number: true,
                    minimum: 1,
                    unit: 1 << 30,
                  ),
                ],
              ),
            if (settings.containsKey('Cast'))
              ShioriSettingsGroup(
                title: label('캐스트 중계', 'Cast relay'),
                children: [
                  toggle('Cast', '캐스트 중계', 'Cast relay'),
                  field(
                    'CastListen',
                    '중계 수신 주소',
                    'Relay listen address',
                    empty: ':8788',
                  ),
                  field(
                    'CastPublicUrl',
                    'TV가 접근하는 주소',
                    'Address the TV reaches',
                    empty: '${_state?['castDefaultPublicUrl'] ?? ''}',
                  ),
                  ShioriSettingRow(
                    key: const ValueKey('assistant-cast-status'),
                    title: label('상태', 'Status'),
                    subtitle: cast == null
                        ? label('꺼짐', 'Off')
                        : '${cast['public_url'] ?? ''}'.isEmpty
                        ? label(
                            '실행 중 · ${cast['listen']} · TV가 접근하는 주소 없음',
                            'Running · ${cast['listen']} · no address the TV reaches',
                          )
                        : label(
                            '실행 중 · ${cast['listen']} · ${cast['public_url']}',
                            'Running · ${cast['listen']} · ${cast['public_url']}',
                          ),
                  ),
                ],
              ),
            if (settings.containsKey('SniFragment'))
              ShioriSettingsGroup(
                title: label('네트워크', 'Network'),
                children: [
                  toggle('SniFragment', 'SNI 파편화', 'SNI fragmentation'),
                  field(
                    'SniFragments',
                    '조각 수',
                    'Fragments',
                    number: true,
                    minimum: 2,
                    maximum: 8,
                  ),
                  field(
                    'SniDelayMs',
                    '조각 사이 지연(ms)',
                    'Fragment delay (ms)',
                    number: true,
                    minimum: 0,
                    maximum: 50,
                  ),
                  toggle('Doh', 'DNS over HTTPS', 'DNS over HTTPS'),
                  field('DohUrl', 'DoH 주소', 'DoH address', check: _urlCheck),
                ],
              ),
            if (settings.containsKey('Wireguard'))
              ShioriSettingsGroup(
                title: label('WireGuard 출구 노드', 'WireGuard exit node'),
                children: [
                  toggle('Wireguard', 'WireGuard 출구 노드', 'WireGuard exit node'),
                  field(
                    'WireguardPort',
                    'UDP 포트',
                    'UDP port',
                    number: true,
                    minimum: 1,
                    maximum: 65535,
                  ),
                  field(
                    'WireguardDns',
                    'DNS 서버',
                    'DNS server',
                    check: _dnsCheck,
                    empty: label('시스템 리졸버', 'System resolver'),
                  ),
                  field(
                    'WireguardSubnet',
                    '터널 대역',
                    'Tunnel subnet',
                    check: _subnetCheck,
                  ),
                  toggle(
                    'WireguardAllowPrivate',
                    '사설 대역 접속 허용',
                    'Allow private destinations',
                  ),
                  ShioriSettingRow(
                    key: const ValueKey('assistant-wireguard-status'),
                    title: label('상태', 'Status'),
                    subtitle: wireguard?['enabled'] == true
                        ? label(
                            '실행 중 · UDP ${wireguard!['port']}',
                            'Running · UDP ${wireguard['port']}',
                          )
                        : (wireguard?['error'] ?? '') != ''
                        ? label(
                            '오류 · ${wireguard!['error']}',
                            'Error · ${wireguard['error']}',
                          )
                        : label('꺼짐', 'Off'),
                  ),
                  ShioriSettingRow(
                    key: const ValueKey('assistant-wireguard-peers'),
                    title: label('기기', 'Peers'),
                    subtitle: '${wireguard?['peers'] ?? 0}',
                  ),
                  for (final peer in peers)
                    ShioriSettingRow(
                      title: '${peer['label'] ?? ''}'.isEmpty
                          ? '${peer['address']}'
                          : '${peer['label']}',
                      subtitle: [
                        '${peer['address']}',
                        '${peer['fingerprint'] ?? ''}',
                        _seen(peer['last_seen']),
                      ].where((part) => part.isNotEmpty).join(' · '),
                      trailing: IconButton(
                        icon: const Icon(Icons.delete_outline),
                        tooltip: label('기기 삭제', 'Remove peer'),
                        onPressed: _busy ? null : () => _removePeer(peer),
                      ),
                    ),
                ],
              ),
            ShioriSettingsGroup(
              title: label('로그', 'Logs'),
              children: [
                toggle('Log', '요청 로그', 'Request logs'),
                toggle('Trace', '명령 추적', 'Command tracing'),
              ],
            ),
            ShioriSettingsGroup(
              title: label('모델', 'Models'),
              children: [
                for (final tool in _state!['tools'] as List)
                  ShioriSettingRow(
                    key: ValueKey('assistant-tool-${tool['name']}'),
                    title: '${tool['name']}',
                    subtitle: (tool['removeBlocked'] ?? '') == ''
                        ? null
                        : '${tool['removeBlocked']}',
                    trailing: tool['removable'] == true
                        ? IconButton(
                            tooltip: label('모델 삭제', 'Delete model'),
                            icon: const Icon(Icons.delete_outline),
                            onPressed: _canRemoveTool(tool)
                                ? () => _removeTool(tool)
                                : null,
                          )
                        : Icon(
                            tool['installed'] == true
                                ? Icons.check
                                : Icons.download,
                          ),
                    enabled: !_busy && install?['busy'] != true,
                    onTap: () =>
                        _run('/api/tools/install', {'name': tool['name']}),
                  ),
                if ((install?['error'] ?? '') != '')
                  ShioriSettingRow(title: '${install!['error']}'),
                if (install?['busy'] == true)
                  const ShioriProgressBar(height: 2),
              ],
            ),
            if (settings.containsKey('TranslateMangaInstructions'))
              ShioriSettingsGroup(
                title: label('번역 지침', 'Translation instructions'),
                children: [
                  for (final (key, korean, english) in [
                    (
                      'TranslateMangaInstructions',
                      '만화 지침',
                      'Manga instructions',
                    ),
                    (
                      'TranslateNovelInstructions',
                      '소설 지침',
                      'Novel instructions',
                    ),
                  ])
                    field(
                      key,
                      korean,
                      english,
                      multiline: true,
                      reset: instructionDefaults?[key] as String?,
                      empty: label('추가 지침 없음', 'No extra instructions'),
                    ),
                ],
              ),
            ShioriSettingsGroup(
              title: label('번역 캐시', 'Translation cache'),
              children: [
                ShioriSettingRow(
                  title: label('저장된 번역', 'Stored translations'),
                  subtitle: _cache.isEmpty
                      ? label('없음', 'None')
                      : label(
                          '작품 ${_cache.length}개',
                          '${_cache.length} series',
                        ),
                ),
                for (final entry in _cache.whereType<Map>())
                  ShioriSettingRow(
                    title: '${entry['name']}',
                    subtitle: _cacheSummary(entry),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline),
                      tooltip: label('삭제', 'Delete'),
                      onPressed: _busy
                          ? null
                          : () => _deleteCache('${entry['name']}'),
                    ),
                  ),
                if (_cache.isNotEmpty)
                  ShioriSettingRow(
                    key: const ValueKey('assistant-cache-clear'),
                    title: label(
                      '번역 캐시 전체 삭제',
                      'Delete all cached translations',
                    ),
                    destructive: true,
                    enabled: !_busy,
                    onTap: () => _deleteCache(null),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
