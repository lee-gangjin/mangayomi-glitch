import 'package:mangayomi/glitch/modules/manga/download/providers/downloads_glitch.dart'; // GLITCH
import 'dart:async';
import 'dart:ui';

import 'package:mangayomi/models/chapter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart'
    show ProviderScope, WidgetRef;
import 'package:riverpod_annotation/riverpod_annotation.dart';
part 'download_provider.g.dart';

@riverpod
Future<void> downloadChapter(
  Ref ref, {
  required Chapter chapter,
  bool? useWifi,
  VoidCallback? callback,
}) async {
  return DownloadsGlitch.request(ref.container, chapter, wifiOnly: useWifi, callback: callback); // GLITCH
}

/// Pauses the download queue: no download starts, and the running ones stop
/// where they are and stay queued. Downloads asked for while it is paused
/// join the queue and wait; only [resumeDownloads] starts it again.
void pauseDownloads() {
  unawaited(DownloadsGlitch.pause()); // GLITCH
}

/// Resumes the queue after [pauseDownloads]: every queued download starts
/// again, from the top of the list.
void resumeDownloads(WidgetRef ref) {
  unawaited(DownloadsGlitch.resume(ProviderScope.containerOf(ref.context))); // GLITCH
}

@riverpod
Future<void> processDownloads(Ref ref, {bool? useWifi}) async {
  return DownloadsGlitch.wake(ref.container); // GLITCH
}
