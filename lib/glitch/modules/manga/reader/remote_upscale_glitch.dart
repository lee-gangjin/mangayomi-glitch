import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:shiori/shiori.dart';

import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/glitch/modules/manga/reader/upscale_glitch.dart';
import 'package:mangayomi/glitch/utils/toast_glitch.dart';

import 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';
export 'package:mangayomi/glitch/services/upscale/remote_upscale_glitch.dart';

String _remoteModelLabel(int mode, bool ko) => mode == 0
    ? (ko ? '리더 설정과 같음' : 'Same as reader')
    : MangaUpscaleModeGlitch.fromNative(mode).title(ko);

Future<void> _save(
  BuildContext context,
  WidgetRef ref,
  RemoteUpscaleConfigGlitch config,
) async {
  try {
    await ref.read(remoteUpscaleConfigProviderGlitch.notifier).set(config);
  } catch (_) {
    if (context.mounted) {
      toastSaveFailedGlitch(context);
    }
  }
}

Future<String?> _prompt(
  BuildContext context, {
  required String title,
  required String initial,
  required String hint,
  bool obscure = false,
  TextInputType? keyboardType,
}) {
  final controller = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (context) {
      final ko = context.koGlitch;
      return ShioriDialog(
        title: title,
        content: TextField(
          controller: controller,
          autofocus: true,
          obscureText: obscure,
          autocorrect: false,
          enableSuggestions: false,
          keyboardType:
              keyboardType ??
              (obscure ? TextInputType.text : TextInputType.url),
          decoration: InputDecoration(hintText: hint),
          onSubmitted: (value) => Navigator.pop(context, value),
        ),
        actions: [
          ShioriButton.quiet(
            onPressed: () => Navigator.pop(context),
            label: ko ? '취소' : 'Cancel',
          ),
          ShioriButton(
            onPressed: () => Navigator.pop(context, controller.text),
            label: ko ? '저장' : 'Save',
          ),
        ],
      );
    },
  );
}

Future<void> _check(
  BuildContext context,
  RemoteUpscaleConfigGlitch config,
) async {
  final ko = context.koGlitch;
  String message;
  try {
    final health = await remoteUpscaleHealthGlitch(config.url, config.token);
    final modes = health.modes.isEmpty ? '-' : health.modes.join(', ');
    final capacity = health.capacity > 0 ? ' · ${health.capacity}' : '';
    message = ko
        ? '연결됨 · ${health.version} · $modes · 동시 처리$capacity'
        : 'Connected · ${health.version} · $modes · concurrency$capacity';
  } catch (error) {
    final reason = error is HttpException
        ? error.message
        : error is SocketException
        ? (error.osError?.message ?? error.message)
        : error.runtimeType.toString();
    message = ko ? '연결 실패 · $reason' : 'Connection failed · $reason';
  }
  botToast(message, second: 6, maxLines: 3);
}

Widget _value(String text) => ConstrainedBox(
  constraints: const BoxConstraints(maxWidth: 160),
  child: Text(
    text,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    textAlign: TextAlign.end,
  ),
);

class RemoteUpscaleServerTilesGlitch extends ConsumerWidget {
  const RemoteUpscaleServerTilesGlitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ko = context.koGlitch;
    final setting = ref.watch(remoteUpscaleConfigProviderGlitch);
    final config = setting.asData?.value ?? const RemoteUpscaleConfigGlitch();
    final ready = setting.hasValue;
    return Column(
      children: [
        ShioriSettingRow(
          title: ko ? '서버 주소' : 'Server address',
          trailing: _value(config.url.isEmpty ? '-' : config.url),
          onTap: !ready
              ? null
              : () async {
                  final url = await _prompt(
                    context,
                    title: ko ? '서버 주소' : 'Server address',
                    initial: config.url,
                    hint: 'http://192.168.0.10:8787',
                  );
                  if (url == null || !context.mounted) return;
                  await _save(context, ref, config.copyWith(url: url.trim()));
                },
        ),
        ShioriSettingRow(
          title: ko ? '서버 토큰' : 'Server token',
          trailing: _value(config.token.isEmpty ? '-' : '••••••'),
          onTap: !ready
              ? null
              : () async {
                  final token = await _prompt(
                    context,
                    title: ko ? '서버 토큰' : 'Server token',
                    initial: config.token,
                    hint: '',
                    obscure: true,
                  );
                  if (token == null || !context.mounted) return;
                  await _save(
                    context,
                    ref,
                    config.copyWith(token: token.trim()),
                  );
                },
        ),
        ShioriSettingRow(
          title: ko ? '연결 확인' : 'Check connection',
          enabled: ready && config.url.isNotEmpty,
          onTap: !ready || config.url.isEmpty
              ? null
              : () => _check(context, config),
        ),
      ],
    );
  }
}

class RemoteUpscaleModelTilesGlitch extends ConsumerWidget {
  const RemoteUpscaleModelTilesGlitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ko = context.koGlitch;
    final setting = ref.watch(remoteUpscaleConfigProviderGlitch);
    final config = setting.asData?.value ?? const RemoteUpscaleConfigGlitch();
    final ready = setting.hasValue;
    return Column(
      children: [
        ShioriSettingRow(
          title: ko ? '업스케일 모델' : 'Upscale model',
          trailing: _value(_remoteModelLabel(config.mode, ko)),
          onTap: !ready
              ? null
              : () async {
                  final mode = await showShioriChoice<int>(
                    context,
                    title: ko ? '업스케일 모델' : 'Upscale model',
                    selected: config.mode,
                    options: [
                      for (final option in [
                        0,
                        for (final mode in MangaUpscaleModeGlitch.values)
                          if (mode.nativeMode > 0 && !mode.localOnly)
                            mode.nativeMode,
                      ])
                        ShioriChoice(option, _remoteModelLabel(option, ko)),
                    ],
                  );
                  if (mode == null || !context.mounted) return;
                  await _save(context, ref, config.copyWith(mode: mode));
                },
        ),
        ShioriSettingRow(
          title: ko ? '결과 형식' : 'Result format',
          trailing: _value(config.format.toUpperCase()),
          onTap: !ready
              ? null
              : () async {
                  final options = await remoteUpscaleFormatsForDeviceGlitch();
                  if (!context.mounted) return;
                  final format = await showShioriChoice<String>(
                    context,
                    title: ko ? '결과 형식' : 'Result format',
                    selected: config.format,
                    options: [
                      for (final option in options)
                        ShioriChoice(option, option.toUpperCase()),
                    ],
                  );
                  if (format == null || !context.mounted) return;
                  await _save(context, ref, config.copyWith(format: format));
                },
        ),
        ShioriSettingRow(
          title: ko ? '동시 업스케일 수' : 'Concurrent upscales',
          trailing: _value('${config.concurrency}'),
          onTap: !ready
              ? null
              : () async {
                  final text = await _prompt(
                    context,
                    title: ko ? '동시 업스케일 수' : 'Concurrent upscales',
                    initial: '${config.concurrency}',
                    hint: '1-$remoteUpscaleMaxConcurrencyGlitch',
                    keyboardType: TextInputType.number,
                  );
                  final count = int.tryParse(text?.trim() ?? '');
                  if (count == null || !context.mounted) return;
                  await _save(
                    context,
                    ref,
                    config.copyWith(concurrency: count),
                  );
                },
        ),
      ],
    );
  }
}

class RemoteUpscaleTilesGlitch extends StatelessWidget {
  const RemoteUpscaleTilesGlitch({super.key});

  @override
  Widget build(BuildContext context) => const Column(
    children: [
      RemoteUpscaleServerTilesGlitch(),
      RemoteUpscaleModelTilesGlitch(),
    ],
  );
}
