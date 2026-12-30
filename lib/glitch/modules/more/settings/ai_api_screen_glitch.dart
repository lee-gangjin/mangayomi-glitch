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
  final _busy = <String, int>{};

  @override
  void initState() {
    super.initState();
    for (final provider in aiApiProvidersGlitch) {
      AiApiKeysGlitch.read(provider).then((key) {
        if (mounted) setState(() => _keys[provider] = key);
      });
    }
  }

  Future<String?> _edit(
    String title,
    String current, {
    bool secret = false,
    bool multiline = false,
    bool number = false,
    String? reset,
  }) {
    var text = secret ? '' : current;
    return showDialog<String>(
      context: context,
      builder: (context) => ShioriDialog(
        title: title,
        content: TextFormField(
          initialValue: text,
          onChanged: (value) => text = value,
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
            onPressed: () => Navigator.of(context).pop(text),
            child: Text(context.l10n.ok),
          ),
        ],
      ),
    );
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
    final gemini = provider == 'gemini';
    final revision = gemini ? AiApiKeysGlitch.changed.value : 0;
    bool stale() => gemini && revision != AiApiKeysGlitch.changed.value;
    final key = await AiApiKeysGlitch.read(provider);
    if (!mounted ||
        stale() ||
        _busy[provider] == revision ||
        compatible &&
            ref.read(aiApiProviderGlitch).value?.compatibleUrl !=
                setting.compatibleUrl) {
      return;
    }
    var models = [
      for (final id in aiApiDefaultModelsGlitch[provider]!) (id: id, title: id),
    ];
    if (compatible ? setting.endpoint(provider) != null : key.isNotEmpty) {
      setState(() => _busy[provider] = revision);
      try {
        final listed = await aiApiModelsGlitch(
          provider,
          key,
          base: setting.endpoint(provider),
        );
        if (!mounted || stale()) return;
        if (listed.isNotEmpty) models = listed;
        botToast(
          compatible
              ? (ko ? '서버 확인됨' : 'Server verified')
              : (ko ? '키 확인됨' : 'Key verified'),
        );
      } catch (error, stack) {
        if (!mounted || stale()) return;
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
        if (mounted && _busy[provider] == revision) {
          setState(() => _busy.remove(provider));
        }
      }
    }
    if (!mounted || gemini && ModalRoute.of(context)?.isCurrent != true) return;
    final selected = setting.model(provider);
    if (gemini && !models.any((m) => m.id == selected)) {
      models.insert(0, (id: selected, title: selected));
    }
    const custom = '\u0000custom';
    final picked = models.isEmpty
        ? custom
        : await showShioriChoice<String>(
            context,
            title: ko
                ? '${aiApiProviderNameGlitch(provider, ko)} 모델'
                : '${aiApiProviderNameGlitch(provider, ko)} model',
            selected: selected,
            options: [
              for (final model in models) ShioriChoice(model.id, model.title),
              ShioriChoice(custom, ko ? '직접 입력' : 'Enter manually'),
            ],
          );
    if (picked == null || !mounted || stale()) return;
    final model = picked == custom
        ? await _edit(ko ? '모델 이름' : 'Model name', selected)
        : picked;
    if (model == null || model.trim().isEmpty || !mounted || stale()) return;
    if (gemini) setting = ref.read(aiApiProviderGlitch).value ?? setting;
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
              title: aiApiProviderNameGlitch(provider, ko),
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
                          ? '${aiApiProviderNameGlitch(provider, ko)} API 키'
                          : '${aiApiProviderNameGlitch(provider, ko)} API key',
                      currentKey,
                      secret: true,
                    );
                    if (value == null || !mounted) return;
                    final key = value.trim();
                    if (key == currentKey) return;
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
                      await AiApiKeysGlitch.write(provider, key);
                      if (!mounted) return;
                      setState(() {
                        _keys[provider] = key;
                        if (provider == 'gemini') _busy.remove(provider);
                      });
                    } catch (_) {
                      if (context.mounted) toastSaveFailedGlitch(context);
                      return;
                    }
                    if (provider == 'gemini' && key.isNotEmpty) {
                      await _pickModel(provider, setting);
                    }
                  },
                ),
                ShioriSettingRow(
                  title: ko ? '모델' : 'Model',
                  icon: Symbols.model_training_rounded,
                  subtitle: setting.model(provider).isEmpty
                      ? '—'
                      : setting.model(provider),
                  enabled: state.hasValue && !_busy.containsKey(provider),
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
                  ko ? '애니 지침' : 'Anime instructions',
                  setting.subtitleInstructions,
                  aiApiDefaultAnimeInstructionsGlitch,
                  (String v) => setting.copyWith(animeInstructions: v),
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
