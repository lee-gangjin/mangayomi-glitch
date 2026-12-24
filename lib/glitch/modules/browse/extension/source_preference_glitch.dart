import 'package:mangayomi/eval/model/m_bridge.dart' show botToast;
import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/glitch/eval/mihon/failure_glitch.dart';
import 'package:mangayomi/glitch/eval/mihon/preferences_glitch.dart';
import 'package:mangayomi/glitch/eval/mihon/jellyfin_origin_glitch.dart';
import 'package:mangayomi/repositories/source_preference_repository.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/glitch/utils/locale_glitch.dart';

String mihonPreferenceMessageGlitch(
  BuildContext context,
  Source source,
  SourcePreference preference,
) {
  if (preference.key == 'host_url' && jellyfinDigestGlitch(source) != null) {
    return context.koGlitch
        ? '이 Jellyfin 확장이 이 서버에 로그인하도록 허용합니다. 저장하면 기존 로그인 정보와 라이브러리 선택이 지워집니다.'
        : 'Allow this Jellyfin extension to sign in to this server. Saving clears the previous sign-in information and library selection.';
  }
  return preference.editTextPreference?.dialogMessage ?? '';
}

Future<bool> acceptMihonPreferenceGlitch(
  BuildContext context,
  Source source,
  List<SourcePreference> current,
  SourcePreference preference,
  String value,
) async {
  try {
    final jellyfin = jellyfinDigestGlitch(source) != null;
    if (jellyfin && preference.key == 'host_url') {
      await confirmJellyfinOriginGlitch(source, current, value);
      return true;
    }
    final approval = source.originApprovalGlitch;
    final failure = await editMihonTextGlitch(
      source,
      current,
      preference,
      value,
    );
    if (jellyfin) {
      if (source.originApprovalGlitch != approval) {
        throw JellyfinApprovalFailureGlitch();
      }
      preference.editTextPreference!.value = value;
      await sourcePreferenceRepository.save(preference, source);
    }
    if (failure != null && context.mounted) botToast('$failure');
    return true;
  } on JellyfinApprovalFailureGlitch catch (error) {
    if (context.mounted) botToast(error.toString());
    return false;
  } on MihonFailureGlitch catch (error) {
    if (context.mounted) botToast('$error');
    return false;
  } catch (error) {
    if (context.mounted) botToast('${context.l10n.error} · $error');
    return false;
  }
}

Widget pendingChoiceGlitch(
  BuildContext context,
  ListPreference pref,
  ValueChanged<int> save,
) {
  final entries = pref.entries ?? const <String>[];
  return ShioriSettingRow(
    title: pref.title!,
    subtitle: pref.summary,
    enabled: entries.isNotEmpty,
    onTap: entries.isEmpty
        ? null
        : () async {
            final picked = await showShioriChoice<int>(
              context,
              title: pref.title!,
              options: [
                for (final (i, entry) in entries.indexed)
                  ShioriChoice(i, entry),
              ],
            );
            if (context.mounted && picked != null) save(picked);
          },
  );
}
