import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/glitch/providers/novel_translation_queue_glitch.dart';
import 'package:mangayomi/glitch/repositories/page_translation_cache_glitch.dart';
import 'package:mangayomi/glitch/services/translate/download_translate_glitch.dart';
import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:mangayomi/glitch/utils/toast_glitch.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:shiori/shiori.dart';

class TranslationCacheManagerTileGlitch extends StatelessWidget {
  const TranslationCacheManagerTileGlitch({super.key});

  @override
  Widget build(BuildContext context) => ShioriSettingRow(
    title: context.koGlitch ? '번역 캐시 관리' : 'Manage translation cache',
    icon: Symbols.folder_rounded,
    onTap: () => Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const TranslationCacheManagerGlitch(),
      ),
    ),
  );
}

class TranslationCacheManagerGlitch extends ConsumerStatefulWidget {
  const TranslationCacheManagerGlitch({super.key});
  @override
  ConsumerState<TranslationCacheManagerGlitch> createState() => _State();
}

class _State extends ConsumerState<TranslationCacheManagerGlitch> {
  Map<String?, Map<String, int>> _pages = {};
  Map<String, int> _novels = {};
  Map<String, String> _seriesNames = {}, _chapterNames = {};
  bool _loading = true, _busy = false, _inside = false;
  Map<String, int> _unknownNovels = {};
  int _loadId = 0;
  String? _series, _error;
  bool get ko => context.koGlitch;
  String label(String korean, String english) => ko ? korean : english;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    final loadId = ++_loadId;
    try {
      final pages = await pageTranslationCacheGlitch.list();
      final novels = await ref
          .read(novelTranslationStoreProviderGlitch)
          .cachedChapters();
      final seriesNames = <String, String>{}, chapterNames = <String, String>{};
      for (final owner in {
        ...pages.keys.whereType<String>(),
        ...novels.owners.keys,
      }) {
        final ids = owner.split(':');
        seriesNames.putIfAbsent(
          ids.first,
          () =>
              mangaRepository.findById(int.parse(ids.first))?.name ??
              '#${ids.first}',
        );
        final chapter = chapterRepository.findByIdSync(int.parse(ids.last));
        chapterNames[owner] = chapter?.mangaId == int.parse(ids.first)
            ? chapter?.name ?? '#${ids.last}'
            : '#${ids.last}';
      }
      if (!mounted || loadId != _loadId) return;
      setState(() {
        _pages = pages;
        _novels = novels.owners;
        _unknownNovels = novels.unclassified;
        _seriesNames = seriesNames;
        _chapterNames = chapterNames;
        _loading = false;
        _error = null;
      });
    } catch (_) {
      if (mounted && loadId == _loadId) {
        setState(() {
          _loading = false;
          _error = label('캐시 목록을 읽지 못했습니다.', 'Could not read the cache list.');
        });
      }
    }
  }

  Future<void> _delete(
    String? owner,
    String name, {
    bool series = false,
    String? path,
  }) async {
    final unclassifiedPages =
        owner == null && (path == null || !path.startsWith('novel/'));
    final confirmed = await showShioriConfirm(
      context,
      title: label('번역 캐시 삭제', 'Delete translation cache'),
      message: unclassifiedPages
          ? label(
              '미분류 캐시를 삭제합니다. 연결된 작품을 확인할 수 없어 진행 중인 만화 번역과 기존 다운로드의 자동 번역을 중지하고 미분류 완료 표식을 초기화합니다. 원문과 분류된 공유 캐시는 유지됩니다.',
              'Deletes unclassified cache. Since its series cannot be identified, running manga translations and automatic translation of existing downloads stop, and unclassified completion markers reset. Originals and classified shared cache are kept.',
            )
          : label(
              '$name의 기기 번역 캐시와 글자 인식 결과를 삭제하고 해당 번역 작업을 중지합니다. 원문과 다른 작품이 사용하는 공유 캐시는 유지됩니다.',
              'Deletes cached translations and recognized text for $name on this device and stops its translation jobs. Originals and shared cache used by other series are kept.',
            ),
      confirmLabel: label('삭제', 'Delete'),
      cancelLabel: label('취소', 'Cancel'),
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    setState(() => _busy = true);
    try {
      final ids = owner?.split(':');
      final affected = {..._pages.keys.whereType<String>(), ..._novels.keys}
          .where(
            (value) => owner == null
                ? false
                : series
                ? value.split(':').first == ids!.first
                : value == owner,
          );
      final downloaded = unclassifiedPages
          ? await downloadRepository.watchDownloaded().first
          : null;
      final chapterIds = {
        if (unclassifiedPages) ...downloadTranslateJobsGlitch.keys,
        if (downloaded != null) ...downloaded.map((v) => v.id).whereType<int>(),
        for (final value in affected) int.parse(value.split(':').last),
        if (ids != null)
          for (final id in downloadTranslateJobsGlitch.keys)
            if (series
                ? chapterRepository.findByIdSync(id)?.mangaId ==
                      int.parse(ids.first)
                : id == int.parse(ids.last))
              id,
      };
      await excludeDownloadTranslationsGlitch(chapterIds);
      for (final id in chapterIds) {
        cancelDownloadTranslateGlitch(id);
      }
      if (path == null || !path.startsWith('novel/')) {
        await pageTranslationCacheGlitch.delete(
          owner,
          series: series,
          onlyPath: path,
        );
      }
      if (owner == null) {
        for (final file in _unknownNovels.keys) {
          if (path == null || path == 'novel/$file') {
            await ref
                .read(novelTranslationStoreProviderGlitch)
                .removeUnclassified(file);
          }
        }
      }
      if (ids != null) {
        await ref
            .read(novelTranslationQueueProviderGlitch.notifier)
            .clearCache(
              mangaId: int.parse(ids.first),
              chapterId: series ? null : int.parse(ids.last),
            );
      }
      downloadTranslationMarkedGlitch.value++;
    } catch (_) {
      if (mounted) toastSaveFailedGlitch(context);
    } finally {
      await _load();
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _row(
    String name,
    int bytes,
    VoidCallback remove, {
    VoidCallback? open,
  }) => ShioriSettingRow(
    title: name,
    subtitle: '${(bytes / 1024).ceil()} KB',
    enabled: !_busy,
    onTap: _busy ? null : open,
    trailing: IconButton(
      tooltip: label('삭제', 'Delete'),
      onPressed: _busy ? null : remove,
      icon: const Icon(Symbols.delete_rounded),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final owners = {..._pages.keys.whereType<String>(), ..._novels.keys};
    int size(String owner) =>
        (_pages[owner]?.values.fold(0, (a, b) => a + b) ?? 0) +
        (_novels[owner] ?? 0);
    final legacy = label('미분류 캐시', 'Unclassified cache');
    final unclassified = {
      ...?_pages[null],
      for (final entry in _unknownNovels.entries)
        'novel/${entry.key}': entry.value,
    };
    final rows = <Widget>[];
    if (!_inside) {
      final groups = <String, List<String>>{};
      for (final owner in owners) {
        (groups[owner.split(':').first] ??= []).add(owner);
      }
      final ids = groups.keys.toList()
        ..sort((a, b) => _seriesNames[a]!.compareTo(_seriesNames[b]!));
      for (final id in ids) {
        rows.add(
          _row(
            _seriesNames[id]!,
            groups[id]!.fold(0, (v, owner) => v + size(owner)),
            () => _delete('$id:0', _seriesNames[id]!, series: true),
            open: () => setState(() {
              _inside = true;
              _series = id;
            }),
          ),
        );
      }
      if (unclassified.isNotEmpty) {
        rows.add(
          _row(
            legacy,
            unclassified.values.fold(0, (a, b) => a + b),
            () => _delete(null, legacy),
            open: () => setState(() {
              _inside = true;
              _series = null;
            }),
          ),
        );
      }
    } else if (_series == null) {
      for (final entry in unclassified.entries) {
        rows.add(
          _row(
            entry.key,
            entry.value,
            () => _delete(null, entry.key, path: entry.key),
          ),
        );
      }
    } else {
      final chapters =
          owners.where((v) => v.split(':').first == _series).toList()..sort();
      for (final owner in chapters) {
        rows.add(
          _row(
            _chapterNames[owner]!,
            size(owner),
            () => _delete(owner, _chapterNames[owner]!),
          ),
        );
      }
    }
    return PopScope(
      canPop: !_inside && !_busy,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && !_busy && _inside) setState(() => _inside = false);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            _inside
                ? _seriesNames[_series] ?? legacy
                : label('번역 캐시 관리', 'Manage translation cache'),
          ),
          leading: _inside
              ? IconButton(
                  tooltip: label('뒤로', 'Back'),
                  icon: const Icon(Icons.arrow_back),
                  onPressed: _busy
                      ? null
                      : () => setState(() => _inside = false),
                )
              : null,
          actions: [
            IconButton(
              tooltip: label('새로고침', 'Refresh'),
              onPressed: _busy ? null : _load,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: ListView(
          padding: pageInsets(context),
          children: [
            if (_loading || _busy) const ShioriProgressBar(height: 2),
            if (_error != null) ShioriSettingRow(title: _error!),
            if (!_loading && _error == null && rows.isEmpty)
              ShioriSettingRow(
                title: label('저장된 번역 캐시가 없습니다.', 'No cached translations.'),
              ),
            ...rows,
          ],
        ),
      ),
    );
  }
}
