import 'package:mangayomi/utils/locale_glitch.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:shiori/shiori.dart';

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/more/widgets/list_tile_widget.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/utils/chapter_recognition.dart';
import 'package:mangayomi/utils/extensions/chapter_extensions.dart';

class DownloadedWorksTileGlitch extends StatelessWidget {
  const DownloadedWorksTileGlitch({super.key});

  @override
  Widget build(BuildContext context) => ListTileWidget(
    title: _ko(context) ? '다운로드 작품 정리' : 'Downloaded works',
    icon: Symbols.folder_delete_rounded,
    onTap: () => context.push('/glitchDownloads'),
  );
}

class DownloadedWorkGlitch {
  DownloadedWorkGlitch(this.manga, this.chapters);
  final Manga manga;
  final List<Chapter> chapters;
}

List<DownloadedWorkGlitch> groupDownloadedWorksGlitch(List<Download> rows) {
  final byManga = <int, DownloadedWorkGlitch>{};
  for (final row in rows) {
    if (row.isDownload != true) continue;
    final chapter = _linked(row.chapter);
    if (chapter == null) continue;
    final manga = _linked(chapter.manga);
    if (manga == null || manga.id == null) continue;
    byManga
        .putIfAbsent(manga.id!, () => DownloadedWorkGlitch(manga, []))
        .chapters
        .add(chapter);
  }
  final works = byManga.values.toList()
    ..sort(
      (a, b) => (a.manga.name ?? '').toLowerCase().compareTo(
        (b.manga.name ?? '').toLowerCase(),
      ),
    );
  final recognition = ChapterRecognition();
  for (final work in works) {
    final numbers = {
      for (final chapter in work.chapters)
        chapter.id: recognition.parseChapterNumber(
          work.manga.name ?? '',
          chapter.name ?? '',
        ),
    };
    work.chapters.sort((a, b) {
      final byNumber = numbers[b.id]!.compareTo(numbers[a.id]!);
      return byNumber != 0 ? byNumber : (b.id ?? 0).compareTo(a.id ?? 0);
    });
  }
  return works;
}

T? _linked<T>(IsarLink<T> link) {
  if (!link.isLoaded) {
    try {
      link.loadSync();
    } catch (_) {
      return link.value;
    }
  }
  return link.value;
}

bool _ko(BuildContext context) => context.koGlitch;

Future<bool> _confirmGlitch(BuildContext context, String message) async {
  final ko = _ko(context);
  return await showShioriConfirm(
    context,
    title: ko ? '다운로드 삭제' : 'Delete downloads',
    message: message,
    confirmLabel: context.l10n.delete,
    cancelLabel: context.l10n.cancel,
    destructive: true,
  );
}

Future<void> _deleteChaptersGlitch(List<Chapter> chapters) async {
  for (final chapter in chapters) {
    await chapter.deleteDownloadedFiles();
  }
}

class DownloadedWorksScreenGlitch extends StatefulWidget {
  const DownloadedWorksScreenGlitch({super.key});

  @override
  State<DownloadedWorksScreenGlitch> createState() =>
      _DownloadedWorksScreenGlitchState();
}

class _DownloadedWorksScreenGlitchState
    extends State<DownloadedWorksScreenGlitch> {
  bool _deleting = false;
  late final _works = downloadRepository.watchDownloaded().map(
    groupDownloadedWorksGlitch,
  );

  Future<void> _deleteWork(DownloadedWorkGlitch work) async {
    final ko = _ko(context);
    final count = work.chapters.length;
    final name = work.manga.name ?? '';
    final confirmed = await _confirmGlitch(
      context,
      ko
          ? "'$name'의 다운로드 회차 $count개를 삭제합니다."
          : "Deletes $count downloaded chapter(s) of '$name'.",
    );
    if (!confirmed || !mounted) return;
    setState(() => _deleting = true);
    try {
      await _deleteChaptersGlitch(work.chapters);
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ko = _ko(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(ko ? '다운로드 작품 정리' : 'Downloaded works'),
        bottom: _deleting
            ? const PreferredSize(
                preferredSize: Size.fromHeight(2),
                child: ShioriProgressBar(height: 2),
              )
            : null,
      ),
      body: StreamBuilder<List<DownloadedWorkGlitch>>(
        stream: _works,
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const ShioriLoading();
          }
          final works = snapshot.data!;
          if (works.isEmpty) {
            return Center(
              child: Text(ko ? '다운로드한 작품이 없습니다.' : 'No downloaded works.'),
            );
          }
          return ListView.builder(
            padding: pageInsets(context),
            itemCount: works.length,
            itemBuilder: (context, index) {
              final work = works[index];
              final count = work.chapters.length;
              return ShioriListRow(
                title: work.manga.name ?? '',
                titleMaxLines: 2,
                subtitle: ko ? '$count개 회차' : '$count chapter(s)',
                trailing: IconButton(
                  tooltip: ko ? '전체 삭제' : 'Delete all',
                  icon: const Icon(Symbols.delete_sweep_rounded),
                  onPressed: _deleting ? null : () => _deleteWork(work),
                ),
                onTap: () => context.push(
                  '/glitchDownloadedChapters',
                  extra: work.manga.id,
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class DownloadedChaptersScreenGlitch extends StatefulWidget {
  const DownloadedChaptersScreenGlitch({super.key, required this.mangaId});
  final int mangaId;

  @override
  State<DownloadedChaptersScreenGlitch> createState() =>
      _DownloadedChaptersScreenGlitchState();
}

class _DownloadedChaptersScreenGlitchState
    extends State<DownloadedChaptersScreenGlitch> {
  bool _deleting = false;
  late final _works = downloadRepository.watchDownloaded().map(
    groupDownloadedWorksGlitch,
  );

  Future<void> _delete(List<Chapter> chapters, String message) async {
    final confirmed = await _confirmGlitch(context, message);
    if (!confirmed || !mounted) return;
    setState(() => _deleting = true);
    try {
      await _deleteChaptersGlitch(chapters);
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ko = _ko(context);
    return StreamBuilder<List<DownloadedWorkGlitch>>(
      stream: _works,
      builder: (context, snapshot) {
        final work = snapshot.data
            ?.where((w) => w.manga.id == widget.mangaId)
            .firstOrNull;
        final name = work?.manga.name ?? '';
        final chapters = work?.chapters ?? const <Chapter>[];
        return Scaffold(
          appBar: AppBar(
            title: Text(
              name.isEmpty ? (ko ? '다운로드 회차' : 'Downloaded chapters') : name,
            ),
            actions: [
              if (chapters.isNotEmpty)
                IconButton(
                  tooltip: ko ? '전체 삭제' : 'Delete all',
                  icon: const Icon(Symbols.delete_sweep_rounded),
                  onPressed: _deleting
                      ? null
                      : () => _delete(
                          List.of(chapters),
                          ko
                              ? "'$name'의 다운로드 회차 ${chapters.length}개를 삭제합니다."
                              : "Deletes ${chapters.length} downloaded chapter(s) of '$name'.",
                        ),
                ),
            ],
            bottom: _deleting
                ? const PreferredSize(
                    preferredSize: Size.fromHeight(2),
                    child: ShioriProgressBar(height: 2),
                  )
                : null,
          ),
          body: !snapshot.hasData
              ? const ShioriLoading()
              : chapters.isEmpty
              ? Center(
                  child: Text(
                    ko ? '다운로드한 회차가 없습니다.' : 'No downloaded chapters.',
                  ),
                )
              : ListView.builder(
                  padding: pageInsets(context),
                  itemCount: chapters.length,
                  itemBuilder: (context, index) {
                    final chapter = chapters[index];
                    final title = chapter.name ?? '';
                    return ShioriListRow(
                      title: title,
                      titleMaxLines: 2,
                      subtitle: (chapter.scanlator ?? '').isEmpty
                          ? null
                          : chapter.scanlator,
                      trailing: IconButton(
                        tooltip: context.l10n.delete,
                        icon: const Icon(Symbols.delete_outline_rounded),
                        onPressed: _deleting
                            ? null
                            : () => _delete(
                                [chapter],
                                ko
                                    ? "'$title' 다운로드를 삭제합니다."
                                    : "Deletes the download of '$title'.",
                              ),
                      ),
                    );
                  },
                ),
        );
      },
    );
  }
}
