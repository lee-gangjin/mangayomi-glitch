import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/eval/model/filter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/manga/home/manga_home_screen.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/services/get_filter_list.dart';
import 'package:mangayomi/services/isolate_service.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/glitch/utils/toast_glitch.dart';
import 'package:shiori/shiori.dart';

import 'author_filter_glitch.dart';

class AuthorLinkGlitch extends StatefulWidget {
  final Manga manga;
  final bool sourceExist;
  const AuthorLinkGlitch({
    super.key,
    required this.manga,
    required this.sourceExist,
  });

  @override
  State<AuthorLinkGlitch> createState() => _AuthorLinkGlitchState();
}

class _AuthorLinkGlitchState extends State<AuthorLinkGlitch> {
  bool _loading = false;
  String get _author => (widget.manga.author?.trim().isNotEmpty ?? false)
      ? widget.manga.author!.trim()
      : widget.manga.artist?.trim() ?? '';

  Future<void> _open() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final manga = widget.manga;
      final source = manga.sourceId == null
          ? sourceRepository
                .getActiveByItemTypeLangName(
                  manga.itemType,
                  manga.lang ?? '',
                  manga.source ?? '',
                )
                .firstOrNull
          : sourceRepository.getById(manga.sourceId!);
      if (source == null) return;
      final defaults = glitchRunsInWorker(source)
          ? await getIsolateService.get<List<dynamic>>(
              source: source,
              serviceType: 'getFiltersGlitch',
            )
          : getFilterList(source: source);
      if (!mounted) return;
      final filters = FilterList.fromJson(FilterList(defaults).toJson())
          .filters;
      if (!selectAuthorFilterGlitch(filters, _author)) {
        botToast(
          context.koGlitch
              ? '이 소스는 해당 작가 필터를 지원하지 않습니다.'
              : 'This source does not support a filter for this author.',
        );
        return;
      }
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => MangaHomeScreen(
            source: source,
            isSearch: true,
            initialFiltersGlitch: filters,
          ),
        ),
      );
    } catch (error) {
      if (mounted) toastError(error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled =
        _author.isNotEmpty &&
        widget.sourceExist &&
        !(widget.manga.isLocalArchive ?? false);
    return InkWell(
      onTap: enabled && !_loading ? _open : null,
      child: Text(
        _author.isEmpty ? context.l10n.unknown : _author,
        style: context.shiori.text.row.copyWith(color: context.shiori.color.fg),
      ),
    );
  }
}
