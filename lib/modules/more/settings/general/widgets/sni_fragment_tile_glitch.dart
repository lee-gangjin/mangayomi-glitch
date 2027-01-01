import 'package:mangayomi/utils/locale_glitch.dart';
import 'package:shiori/shiori.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/services/http/sni_fragment_glitch.dart';

class SniFragmentTileGlitch extends ConsumerWidget {
  const SniFragmentTileGlitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(sniFragmentConfigProvider);
    final ko = context.koGlitch;
    return ShioriSwitchRow(
      value: config.enabled,
      title: ko ? 'SNI 파편화' : 'SNI fragmentation',
      onChanged: (value) => ref
          .read(sniFragmentConfigProvider.notifier)
          .update(config.copyWith(enabled: value)),
    );
  }
}

class IgnoreCertificateErrorsTileGlitch extends ConsumerWidget {
  const IgnoreCertificateErrorsTileGlitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(sniFragmentConfigProvider);
    final ko = context.koGlitch;
    return ShioriSwitchRow(
      value: config.ignoreCertificateErrors,
      title: ko ? '인증서 검증 무시' : 'Ignore certificate errors',
      onChanged: (value) => ref
          .read(sniFragmentConfigProvider.notifier)
          .update(config.copyWith(ignoreCertificateErrors: value)),
    );
  }
}
