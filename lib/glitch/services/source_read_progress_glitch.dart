import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'package:mangayomi/glitch/services/source_read_context_glitch.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/services/isolate_service.dart';

class SourceReadQueueGlitch {
  SourceReadQueueGlitch({this.delay = const Duration(seconds: 2)});
  final Duration delay;
  final _pending = <String, Future<bool> Function()>{};
  final _timers = <String, Timer>{};
  final _running = <String, Future<void>>{};

  void add(String key, Future<bool> Function() send, {bool immediate = false}) {
    _pending[key] = send;
    if (immediate) {
      unawaited(flush(key));
    } else {
      _timers.putIfAbsent(key, () => Timer(delay, () => unawaited(flush(key))));
    }
  }

  Future<void> flush(String key) async {
    _timers.remove(key)?.cancel();
    final running = _running[key];
    if (running != null) {
      await running;
      return flush(key);
    }
    final send = _pending.remove(key);
    if (send == null) return;
    final task = () async {
      try {
        await send();
      } catch (_) {}
    }();
    _running[key] = task;
    await task;
    _running.remove(key);
  }

  void discard(String key) {
    _timers.remove(key)?.cancel();
    _pending.remove(key);
  }
}

final sourceReadQueueGlitch = SourceReadQueueGlitch();
final _sentGlitch = <String, String>{};

bool sourceReaderReadStateGlitch(Chapter chapter, bool read) =>
    read || chapterRepository.findByIdSync(chapter.id!)?.isRead == true;

@visibleForTesting
Future<bool> Function(Source source, String url, String payload)
sourceReadSendGlitch = (source, url, payload) => getIsolateService.get<bool>(
  source: source,
  url: url,
  query: payload,
  serviceType: 'setReadProgressGlitch',
  useLogger: false,
);

@visibleForTesting
Future<bool> Function(Source source) sourceReadSupportsGlitch = (source) =>
    getIsolateService.get<bool>(
      source: source,
      serviceType: 'supportsReadProgressGlitch',
      useLogger: false,
    );

Source? _sourceForChapter(Chapter chapter) {
  final manga = mangaRepository.findById(chapter.mangaId!);
  if (manga == null ||
      manga.itemType != ItemType.manga ||
      manga.isLocalArchive == true) {
    return null;
  }
  final source = manga.sourceId == null
      ? null
      : sourceRepository.getById(manga.sourceId!);
  return source?.sourceCodeLanguage == SourceCodeLanguage.javascript
      ? source
      : null;
}

String? _contextForChapter(Chapter chapter) {
  if (settingsRepository.current.incognitoMode == true) return null;
  final source = _sourceForChapter(chapter);
  return source == null ? null : sourceReadContextGlitch(source);
}

String _key(Chapter chapter) =>
    '${isar.directory}/${chapter.mangaId}/${chapter.id}';

void sendSourceReadProgressGlitch(
  Chapter chapter, {
  int page = 0,
  int pages = 0,
  bool manual = false,
  bool immediate = false,
  String? expectedContext,
}) {
  try {
    if (settingsRepository.current.incognitoMode == true) return;
    final source = _sourceForChapter(chapter);
    if (source == null) return;
    final context = sourceReadContextGlitch(source);
    if (context == null) return;
    if (expectedContext != null && expectedContext != context) return;
    final progress = <String, dynamic>{
      'read': chapter.isRead == true,
      'page': manual ? 0 : page,
      'pages': manual ? 0 : pages,
      if (manual && chapter.isRead != true) 'reset': true,
    };
    final key = _key(chapter);
    final url = chapter.url;
    if (url == null ||
        url.isEmpty ||
        page < 0 ||
        pages < 0 ||
        (pages > 0 && page > pages)) {
      return;
    }
    final at = chapter.readUpdatedAtGlitch;
    final position = chapter.lastPageRead;
    final signature = jsonEncode([context, url, progress, at]);
    sourceReadQueueGlitch.add(key, () async {
      if (_sentGlitch[key] == signature ||
          !await sourceReadContextCurrentGlitch(source.id!, context)) {
        return false;
      }
      final latest = await chapterRepository.findById(chapter.id!);
      final parent = await mangaRepository.findByIdAsync(chapter.mangaId!);
      if (latest == null ||
          parent?.sourceId != source.id ||
          latest.url != url ||
          latest.readUpdatedAtGlitch != at ||
          latest.isRead != progress['read'] ||
          latest.lastPageRead != position) {
        return false;
      }
      final sent = await sourceReadSendGlitch(
        source,
        url,
        jsonEncode({
          'context': context,
          'progress': progress,
          'chapterId': chapter.id,
          'mangaId': chapter.mangaId,
          'readAt': at,
          'lastPageRead': position,
        }),
      );
      if (sent) {
        _sentGlitch.remove(key);
        _sentGlitch[key] = signature;
        if (_sentGlitch.length > 128) {
          _sentGlitch.remove(_sentGlitch.keys.first);
        }
      }
      return sent;
    }, immediate: immediate);
  } catch (_) {}
}

class SourceReaderSessionGlitch {
  bool _closed = false;
  final _keys = <String>{};
  Future<void> _saving = Future.value();
  Future<bool>? _supports;
  String? _supportContext;
  int _shownGeneration = 0, _receiveGeneration = 0;
  Set<int> _receivedPages = {};
  bool _receivedCompletion = false;

  Future<void> shown(Chapter chapter, void Function() save) async {
    final generation = ++_shownGeneration;
    try {
      final context = _contextForChapter(chapter);
      if (_closed || context == null) return;
      final source = _sourceForChapter(chapter)!;
      if (_supportContext != context) {
        _supportContext = context;
        _supports = sourceReadSupportsGlitch(source);
      }
      if (await _supports! &&
          !_closed &&
          generation == _shownGeneration &&
          await sourceReadContextCurrentGlitch(source.id!, context)) {
        save();
      }
    } catch (_) {
      _supportContext = null;
      _supports = null;
    }
  }

  void received({int? page, int? displayedPage, bool complete = false}) {
    _shownGeneration++;
    _receiveGeneration++;
    _receivedPages = {?page, ?displayedPage};
    _receivedCompletion = complete;
    for (final key in _keys) {
      sourceReadQueueGlitch.discard(key);
    }
  }

  void saved(
    Future<void> save,
    Chapter chapter,
    int page,
    int pages,
    List<Chapter> siblings,
  ) {
    final context = _contextForChapter(chapter);
    final generation = _receiveGeneration;
    _saving = save
        .then((_) {
          if (context == null ||
              generation != _receiveGeneration ||
              _receivedCompletion ||
              _receivedPages.contains(page)) {
            return;
          }
          _receivedPages.clear();
          _keys.add(_key(chapter));
          sendSourceReadProgressGlitch(
            chapter,
            page: page,
            pages: pages,
            immediate: _closed,
            expectedContext: context,
          );
          for (final sibling in siblings) {
            _keys.add(_key(sibling));
            sendSourceReadProgressGlitch(
              sibling,
              manual: true,
              immediate: _closed,
              expectedContext: context,
            );
          }
        })
        .catchError((_) {});
  }

  Future<void> close() async {
    _closed = true;
    await _saving;
    await Future.wait(_keys.map(sourceReadQueueGlitch.flush));
  }
}

extension SourceReadSavesGlitch on ChapterRepository {
  Future<void> putReadGlitch(List<Chapter> chapters, {Manga? manga}) async {
    final contexts = {
      for (final chapter in chapters) chapter.id: _contextForChapter(chapter),
    };
    for (final chapter in chapters) {
      if (chapter.isRead != true) chapter.lastPageRead = '1';
      chapter.readUpdatedAtGlitch = chapter.updatedAt =
          DateTime.now().millisecondsSinceEpoch;
    }
    if (manga == null) {
      await putAll(chapters);
    } else {
      await putAllWithManga(chapters, manga);
    }
    for (final chapter in chapters) {
      final context = contexts[chapter.id];
      if (context != null) {
        sendSourceReadProgressGlitch(
          chapter,
          manual: true,
          immediate: true,
          expectedContext: context,
        );
      }
    }
  }
}
