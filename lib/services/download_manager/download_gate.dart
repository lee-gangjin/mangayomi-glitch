import 'dart:math';

import 'package:flutter/foundation.dart';

import 'package:mangayomi/models/chapter.dart';

final _scheduledDownloadIds = <int>{};

final scheduledDownloads = ValueNotifier<Set<int>>(const {});

final downloadsPaused = ValueNotifier<bool>(false);

bool isDownloadScheduled(int? id) => _scheduledDownloadIds.contains(id);

/// Claims [id] for scheduling. Returns false if it was already scheduled,
/// so the caller can no-op instead of starting a second concurrent attempt
/// for the same chapter.
bool scheduleDownload(int id) {
  final added = _scheduledDownloadIds.add(id);
  if (added) scheduledDownloads.value = Set.unmodifiable(_scheduledDownloadIds);
  return added;
}

void unscheduleDownload(int? id) {
  if (_scheduledDownloadIds.remove(id)) {
    scheduledDownloads.value = Set.unmodifiable(_scheduledDownloadIds);
  }
}

/// concurrency limit and per-source serialization already prevent hammering, so
/// downloads should start as soon as a slot is free. Otherwise it is the chosen
/// base plus 25% to 100% random jitter, spacing requests out and varying them so
/// a source is less likely to IP-block or wear a plugin out. See #621.
Duration downloadStartDelay(int baseSeconds) {
  if (baseSeconds <= 0) return Duration.zero;
  final base = baseSeconds * 1000;
  final jitter = (base * (0.25 + Random().nextDouble() * 0.75)).round();
  return Duration(milliseconds: base + jitter);
}

/// Key identifying the source a chapter belongs to, used to serialize
/// downloads from the same source. Falls back to a per-chapter unique key when
/// the source can't be resolved, so an unknown source never over-serializes.
String chapterSourceKey(Chapter chapter) {
  if (!chapter.manga.isLoaded) {
    try {
      chapter.manga.loadSync();
    } catch (_) {}
  }
  final m = chapter.manga.value;
  if (m?.source == null) return 'chapter-${chapter.id}';
  return '${m!.source}|${m.lang}|${m.sourceId}';
}
