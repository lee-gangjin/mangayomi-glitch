import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/glitch/services/translate/ai_api_glitch.dart';
import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:mangayomi/glitch/utils/toast_glitch.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class AiApiScreenGlitch extends ConsumerStatefulWidget {
  const AiApiScreenGlitch({super.key});

  @override
  ConsumerState<AiApiScreenGlitch> createState() => _AiApiScreenGlitchState();
}

class _AiApiScreenGlitchState extends ConsumerState<AiApiScreenGlitch> {
  final _keys = <String, String>{};
  final _busy = <String>{};

  @override
  void initState() {
    super.initState();
    for (final provider in aiApiProvidersGlitch) {
      AiApiKeysGlitch.read(provider).then((key) {
        if (mounted) setState(() => _keys[provider] = key);
      });
    }
  }

  String _name(String provider) => switch (provider) {
    'openai' => 'OpenAI',
    'claude' => 'Claude',
    _ => context.koGlitch ? 'OpenAI 호환' : 'OpenAI compatible',
  };

  Future<String?> _edit(
    String title,
    String current, {
    bool secret = false,
    bool multiline = false,
    bool number = false,
    String? reset,
  }) async {
    final controller = TextEditingController(text: secret ? '' : current);
    final value = await showDialog<String>(
      context: context,
      builder: (context) => ShioriDialog(
        title: title,
        content: TextField(
          controller: controller,
          autofocus: true,
          obscureText: secret,
          maxLines: multiline ? 12 : 1,
          minLines: multiline ? 4 : 1,
          keyboardType: multiline
              ? TextInputType.multiline
              : number
              ? TextInputType.number
              : null,
          decoration: InputDecoration(
            hintText: secret && current.isNotEmpty ? '••••••' : null,
          ),
        ),
        actions: [
          if (reset != null)
            TextButton(
              onPressed: () => Navigator.of(context).pop(reset),
              child: Text(context.koGlitch ? '기본값' : 'Default'),
            ),
          if (secret && current.isNotEmpty)
            TextButton(
              onPressed: () => Navigator.of(context).pop(''),
              child: Text(context.koGlitch ? '지우기' : 'Clear'),
            ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(context.l10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: Text(context.l10n.ok),
          ),
        ],
      ),
    );
    controller.dispose();
    return value;
  }

  Future<void> _save(AiApiSettingGlitch value, {String? previousUrl}) async {
    try {
      await ref
          .read(aiApiProviderGlitch.notifier)
          .set(value, expectedUrl: previousUrl ?? value.compatibleUrl);
    } catch (_) {
      if (mounted) toastSaveFailedGlitch(context);
    }
  }

  Future<void> _pickModel(String provider, AiApiSettingGlitch setting) async {
    final ko = context.koGlitch;
    final compatible = provider == aiApiCompatibleGlitch;
    final key = await AiApiKeysGlitch.read(provider);
    if (!mounted ||
        compatible &&
            ref.read(aiApiProviderGlitch).value?.compatibleUrl !=
                setting.compatibleUrl) {
      return;
    }
    var models = [
      for (final id in aiApiDefaultModelsGlitch[provider]!) (id: id, title: id),
    ];
    if (compatible ? setting.endpoint(provider) != null : key.isNotEmpty) {
      setState(() => _busy.add(provider));
      try {
        final listed = await aiApiModelsGlitch(
          provider,
          key,
          base: setting.endpoint(provider),
        );
        if (listed.isNotEmpty) models = listed;
        botToast(
          compatible
              ? (ko ? '서버 확인됨' : 'Server verified')
              : (ko ? '키 확인됨' : 'Key verified'),
        );
      } catch (error, stack) {
        if (!mounted) return;
        toastError(
          error,
          stack: stack,
          source: 'ai-api',
          message: switch (error) {
            HttpException(message: 'ai_api_http_401') ||
            HttpException(
              message: 'ai_api_http_403',
            ) => ko ? 'API 키가 거부되었습니다.' : 'The API key was rejected.',
            _ when compatible =>
              ko ? '모델 목록을 받지 못했습니다.' : 'Could not fetch the model list.',
            _ =>
              ko
                  ? '모델 목록을 받지 못했습니다. 기본 목록을 표시합니다.'
                  : 'Could not fetch the model list. Showing defaults.',
          },
        );
      } finally {
        if (mounted) setState(() => _busy.remove(provider));
      }
    }
    if (!mounted) return;
    const custom = '\u0000custom';
    final picked = models.isEmpty
        ? custom
        : await showShioriChoice<String>(
            context,
            title: ko ? '${_name(provider)} 모델' : '${_name(provider)} model',
            selected: setting.model(provider),
            options: [
              for (final model in models) ShioriChoice(model.id, model.title),
              ShioriChoice(custom, ko ? '직접 입력' : 'Enter manually'),
            ],
          );
    if (picked == null || !mounted) return;
    final model = picked == custom
        ? await _edit(ko ? '모델 이름' : 'Model name', setting.model(provider))
        : picked;
    if (model == null || model.trim().isEmpty || !mounted) return;
    await _save(
      setting.copyWith(models: {...setting.models, provider: model.trim()}),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ko = context.koGlitch;
    final state = ref.watch(aiApiProviderGlitch);
    final setting = state.asData?.value ?? const AiApiSettingGlitch();
    return Scaffold(
      appBar: AppBar(title: const Text('AI API')),
      body: ListView(
        padding: pageInsets(context),
        children: [
          for (final provider in aiApiProvidersGlitch)
            ShioriSettingsGroup(
              title: _name(provider),
              children: [
                if (provider == aiApiCompatibleGlitch)
                  ShioriSettingRow(
                    title: ko ? '서버 주소' : 'Server address',
                    icon: Symbols.dns_rounded,
                    subtitle: setting.compatibleUrl.isEmpty
                        ? '—'
                        : setting.compatibleUrl,
                    enabled: state.hasValue,
                    onTap: () async {
                      final value = await _edit(
                        ko ? '서버 주소' : 'Server address',
                        setting.compatibleUrl,
                      );
                      if (value == null || !mounted) return;
                      final url = aiApiCompatibleUrlGlitch(value);
                      if (url == null && value.trim().isNotEmpty) {
                        botToast(
                          ko
                              ? '서버 주소가 올바르지 않습니다.'
                              : 'The server address is not valid.',
                        );
                        return;
                      }
                      await _save(
                        setting.copyWith(compatibleUrl: url?.toString() ?? ''),
                        previousUrl: setting.compatibleUrl,
                      );
                    },
                  ),
                ShioriSettingRow(
                  title: ko ? 'API 키' : 'API key',
                  icon: Symbols.key_rounded,
                  subtitle: (_keys[provider] ?? '').isEmpty ? '—' : '••••••',
                  enabled: _keys.containsKey(provider),
                  onTap: () async {
                    final currentKey = await AiApiKeysGlitch.read(provider);
                    if (!mounted) return;
                    final value = await _edit(
                      ko
                          ? '${_name(provider)} API 키'
                          : '${_name(provider)} API key',
                      currentKey,
                      secret: true,
                    );
                    if (value == null || !mounted) return;
                    try {
                      if (await AiApiKeysGlitch.read(provider) != currentKey ||
                          !mounted ||
                          provider == aiApiCompatibleGlitch &&
                              ref
                                      .read(aiApiProviderGlitch)
                                      .value
                                      ?.compatibleUrl !=
                                  setting.compatibleUrl) {
                        if (context.mounted) toastSaveFailedGlitch(context);
                        return;
                      }
                      await AiApiKeysGlitch.write(provider, value.trim());
                      if (mounted) {
                        setState(() => _keys[provider] = value.trim());
                      }
                    } catch (_) {
                      if (context.mounted) toastSaveFailedGlitch(context);
                    }
                  },
                ),
                ShioriSettingRow(
                  title: ko ? '모델' : 'Model',
                  icon: Symbols.model_training_rounded,
                  subtitle: setting.model(provider).isEmpty
                      ? '—'
                      : setting.model(provider),
                  enabled: state.hasValue && !_busy.contains(provider),
                  onTap: () => _pickModel(provider, setting),
                ),
              ],
            ),
          ShioriSettingsGroup(
            title: ko ? '번역' : 'Translation',
            children: [
              ShioriSettingRow(
                title: ko ? '출력 한도' : 'Output limit',
                icon: Symbols.straighten_rounded,
                subtitle: ko
                    ? '${setting.outputTokens} 토큰'
                    : '${setting.outputTokens} tokens',
                enabled: state.hasValue,
                onTap: () async {
                  final value = await _edit(
                    ko ? '출력 한도 (토큰)' : 'Output limit (tokens)',
                    '${setting.outputTokens}',
                    number: true,
                    reset: '$aiApiDefaultOutputTokensGlitch',
                  );
                  if (value == null || !mounted) return;
                  final tokens = int.tryParse(value.trim());
                  if (!validAiApiOutputTokensGlitch(tokens)) {
                    botToast(
                      ko
                          ? '출력 한도는 $aiApiMinOutputTokensGlitch~$aiApiMaxOutputTokensGlitch 사이의 정수입니다.'
                          : 'The output limit is a whole number from $aiApiMinOutputTokensGlitch to $aiApiMaxOutputTokensGlitch.',
                    );
                    return;
                  }
                  await _save(setting.copyWith(outputTokens: tokens));
                },
              ),
              for (final (title, current, reset, apply) in [
                (
                  ko ? '만화 지침' : 'Manga instructions',
                  setting.mangaInstructions,
                  aiApiDefaultMangaInstructionsGlitch,
                  (String v) => setting.copyWith(mangaInstructions: v),
                ),
                (
                  ko ? '소설 지침' : 'Novel instructions',
                  setting.novelInstructions,
                  aiApiDefaultNovelInstructionsGlitch,
                  (String v) => setting.copyWith(novelInstructions: v),
                ),
              ])
                ShioriSettingRow(
                  title: title,
                  subtitle: current.trim().isEmpty
                      ? (ko ? '추가 지침 없음' : 'No extra instructions')
                      : current,
                  enabled: state.hasValue,
                  onTap: () async {
                    final value = await _edit(
                      title,
                      current,
                      multiline: true,
                      reset: reset,
                    );
                    if (value == null || !mounted) return;
                    await _save(apply(value));
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }
}
