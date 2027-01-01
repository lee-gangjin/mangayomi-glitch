import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/modules/browse/extension/extension_exit_tile_glitch.dart';
import 'package:mangayomi/services/wireguard/exit_assistant_glitch.dart';
import 'package:mangayomi/services/wireguard/exit_store_glitch.dart';
import 'package:mangayomi/utils/locale_glitch.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/browse/sources/sources_screen.dart';
import 'package:mangayomi/modules/main_view/providers/tv_mode_provider.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/utils/item_type_filters.dart';
import 'package:mangayomi/utils/item_type_localization.dart';
import 'package:mangayomi/utils/language.dart';
import 'package:material_ui/material_ui.dart';

String exitSourcesTitleGlitch(bool ko) =>
    ko ? '확장별 출구 노드' : 'Exit node per extension';

class ExitSourcesTileGlitch extends StatelessWidget {
  const ExitSourcesTileGlitch({super.key});

  @override
  Widget build(BuildContext context) => ShioriSettingRow(
    key: const ValueKey('glitch-exit-sources'),
    title: exitSourcesTitleGlitch(context.koGlitch),
    onTap: () => context.push('/glitchExitSources'),
  );
}

List<Source> sortExitSourcesGlitch(
  Iterable<Source> sources,
  Map<int, String> exits,
) {
  bool set(Source source) =>
      exitSupportedGlitch(source) && exits.containsKey(source.id);
  String name(Source source) => (source.name ?? '').toLowerCase();
  return sources
      .where((source) => !(source.name == 'local' && source.lang == ''))
      .toList()
    ..sort(
      (a, b) => set(a) == set(b)
          ? name(a).compareTo(name(b))
          : set(a)
          ? -1
          : 1,
    );
}

class ExitSourcesScreenGlitch extends ConsumerStatefulWidget {
  const ExitSourcesScreenGlitch({
    super.key,
    this.assistantOffered = exitAssistantOfferedGlitch,
  });

  final Future<bool> Function() assistantOffered;

  @override
  ConsumerState<ExitSourcesScreenGlitch> createState() =>
      _ExitSourcesScreenStateGlitch();
}

class _ExitSourcesScreenStateGlitch
    extends ConsumerState<ExitSourcesScreenGlitch>
    with SingleTickerProviderStateMixin {
  late final List<ItemType> _types = ref.read(animeOnlyTvModeProvider)
      ? const [ItemType.anime]
      : hiddenItemTypes(ref.read(hideItemsStateProvider));
  late final _tabs = TabController(length: _types.length, vsync: this);

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Widget _empty() => ShioriEmptyState(
    icon: Symbols.extension_rounded,
    title: context.koGlitch ? '확장 없음' : 'No extensions',
    compact: true,
  );

  Widget _list(ItemType type) {
    final sources = ref.watch(getSourcesStreamProvider(type)).asData?.value;
    if (sources == null) return const SizedBox.shrink();
    final sorted = sortExitSourcesGlitch(
      sources,
      ref.watch(sourceExitGlitchProvider).asData?.value ?? const {},
    );
    if (sorted.isEmpty) return _empty();
    return ListView.builder(
      itemCount: sorted.length,
      itemBuilder: (context, index) {
        final source = sorted[index];
        final lang = source.lang ?? '';
        return ExtensionExitTileGlitch(
          key: ValueKey('glitch-exit-source-${source.id}'),
          sourceId: source.id!,
          title: [
            source.name ?? '',
            if (lang.isNotEmpty) languageName(context, lang.toLowerCase()),
          ].join(' · '),
          supported: exitSupportedGlitch(source),
          assistantOffered: widget.assistantOffered,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(
        title: Text(exitSourcesTitleGlitch(context.koGlitch)),
        bottom: _types.length < 2
            ? null
            : TabBar(
                controller: _tabs,
                tabs: [
                  for (final type in _types) Tab(text: type.localized(l10n)),
                ],
              ),
      ),
      body: _types.isEmpty
          ? _empty()
          : TabBarView(
              controller: _tabs,
              children: [for (final type in _types) _list(type)],
            ),
    );
  }
}
