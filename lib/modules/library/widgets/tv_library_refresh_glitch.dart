import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/library/providers/isar_providers.dart';
import 'package:mangayomi/modules/library/tv_home/tv_home_layout.dart';
import 'package:mangayomi/modules/library/widgets/library_update_runner.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:material_ui/material_ui.dart';

class TvLibraryRefreshGlitch extends ConsumerStatefulWidget {
  const TvLibraryRefreshGlitch({super.key, this.buttonKey});

  final Key? buttonKey;

  @override
  ConsumerState<TvLibraryRefreshGlitch> createState() =>
      _TvLibraryRefreshGlitchState();
}

class _TvLibraryRefreshGlitchState
    extends ConsumerState<TvLibraryRefreshGlitch> {
  bool _focused = false;

  void _refresh() {
    ref
        .read(
          getAllMangaStreamProvider(categoryId: null, itemType: ItemType.anime),
        )
        .whenData(
          (list) => updateLibrary(
            ref: ref,
            context: context,
            mangaList: list,
            itemType: ItemType.anime,
          ),
        );
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(
      getAllMangaStreamProvider(categoryId: null, itemType: ItemType.anime),
    );
    final accent = context.shiori.color.accentInk;
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: ShioriSpace.s12),
      child: Focus(
        onFocusChange: (f) => setState(() => _focused = f),
        onKeyEvent: (node, event) {
          if (!isTvSelectKey(event.logicalKey)) return KeyEventResult.ignored;
          if (event is KeyUpEvent) _refresh();
          return KeyEventResult.handled;
        },
        child: Semantics(
          button: true,
          label: context.l10n.update_library,
          child: GestureDetector(
            key: widget.buttonKey,
            onTap: _refresh,
            child: AnimatedContainer(
              duration: ShioriMotion.fast,
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _focused
                    ? accent
                    : accent.withValues(alpha: Alphas.focus),
              ),
              child: Icon(
                Symbols.refresh_rounded,
                fill: 1,
                size: 22,
                color: _focused ? ShioriColors.onFill(accent) : accent,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
