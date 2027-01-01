import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/utils/atomic_json.dart';

final hideDetailDiscoveryGlitchProvider =
    AsyncNotifierProvider<HideDetailDiscoveryGlitch, bool>(
      HideDetailDiscoveryGlitch.new,
      retry: (_, _) => null,
    );

class HideDetailDiscoveryGlitch extends AsyncNotifier<bool> {
  HideDetailDiscoveryGlitch({this.directory = getApplicationSupportDirectory});

  final Future<Directory> Function() directory;
  final _writes = DbWriteQueue();

  Future<File> _file() async =>
      File('${(await directory()).path}/glitch_detail_visibility.json');

  @override
  Future<bool> build() async {
    final file = await _file();
    if (!await file.exists()) return false;
    final json = jsonDecode(await file.readAsString());
    if (json is! Map || json['hideRecommendationsAndRelated'] is! bool) {
      throw const FormatException('Invalid detail visibility setting');
    }
    return json['hideRecommendationsAndRelated'] as bool;
  }

  Future<void> setHidden(bool hidden) async {
    final result = _writes.run(() async {
      try {
        await future;
      } catch (_) {}
      final file = await _file();
      await writeJsonFileGlitch(file, {
        'hideRecommendationsAndRelated': hidden,
      });
      if (ref.mounted) state = AsyncData(hidden);
    });
    await result;
  }
}
