import 'package:mangayomi/utils/locale_glitch.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/providers/always_show_bars_glitch.dart';
import 'package:mangayomi/utils/toast_glitch.dart';
import 'package:mangayomi/modules/more/widgets/list_tile_widget.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

String _label(SystemBarsSurfaceGlitch surface, bool ko) => switch (surface) {
  SystemBarsSurfaceGlitch.manga => ko ? '만화 뷰어' : 'Manga reader',
  SystemBarsSurfaceGlitch.player => ko ? '애니 뷰어' : 'Anime viewer',
  SystemBarsSurfaceGlitch.novel => ko ? '소설 뷰어' : 'Novel reader',
};

class SystemBarsTileGlitch extends ConsumerWidget {
  const SystemBarsTileGlitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ko = context.koGlitch;
    final values =
        ref.watch(systemBarsProviderGlitch).asData?.value ??
        AlwaysShowBarsGlitch.current;
    final on = [
      for (final s in SystemBarsSurfaceGlitch.values)
        if (values[s] ?? false) _label(s, ko),
    ];
    final title = ko ? '시스템 바 항상 표시' : 'Always show system bars';
    return ListTileWidget(
      key: const ValueKey('glitch-system-bars'),
      title: title,
      subtitle: on.isEmpty ? (ko ? '사용 안 함' : 'Off') : on.join(', '),
      icon: Symbols.fullscreen_exit_rounded,
      onTap: () => showShioriSheet<void>(
        context,
        title: title,
        builder: (_) => const _SystemBarsSheetGlitch(),
      ),
    );
  }
}

class _SystemBarsSheetGlitch extends ConsumerWidget {
  const _SystemBarsSheetGlitch();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ko = context.koGlitch;
    final values =
        ref.watch(systemBarsProviderGlitch).asData?.value ??
        AlwaysShowBarsGlitch.current;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final s in SystemBarsSurfaceGlitch.values)
          ShioriSwitchRow(
            title: _label(s, ko),
            value: values[s] ?? false,
            onChanged: (value) async {
              try {
                await ref.read(systemBarsProviderGlitch.notifier).set(s, value);
              } catch (_) {
                if (context.mounted) toastSaveFailedGlitch(context);
              }
            },
          ),
      ],
    );
  }
}
