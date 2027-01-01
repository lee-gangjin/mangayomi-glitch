import 'dart:convert';
import 'dart:io';

import 'package:mangayomi/utils/atomic_json.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/services/live_sync/extension_preferences_glitch.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:path_provider/path_provider.dart';

const swapPopularLatestKeyGlitch = 'swapPopularLatest';
const defaultBrowseLayoutGlitch = <String, dynamic>{
  'hideRecent': false,
  swapPopularLatestKeyGlitch: false,
  'manga': <String>[],
  'anime': <String>[],
  'novel': <String>[],
};

bool validBrowseLayoutGlitch(dynamic value) {
  if (value is! Map || value['hideRecent'] is! bool) return false;
  final swap = value[swapPopularLatestKeyGlitch];
  if (value.length != (swap == null ? 4 : 5) ||
      (swap != null && swap is! bool)) {
    return false;
  }
  for (final type in ItemType.values) {
    final order = value[type.name];
    if (order is! List ||
        order.length > 1000 ||
        order.any(
          (key) => key is! String || !RegExp(r'^[a-f0-9]{64}$').hasMatch(key),
        ) ||
        order.toSet().length != order.length) {
      return false;
    }
  }
  return true;
}

Map<String, dynamic>? liveSyncBrowseLayoutGlitch(Map<String, dynamic>? value) =>
    value == null ? null : ({...value}..remove(swapPopularLatestKeyGlitch));

String browseSourceKeyGlitch(Source source) => sha256
    .convert(utf8.encode(extensionPreferenceSourceGlitch(source)))
    .toString();

List<Source> orderedBrowseSourcesGlitch(
  List<Source> sources,
  List<dynamic> order,
) {
  final ranks = {for (var i = 0; i < order.length; i++) order[i]: i};
  final keys = {
    for (final source in sources) source: browseSourceKeyGlitch(source),
  };
  return [...sources]..sort((a, b) {
    final rank = (ranks[keys[a]] ?? order.length).compareTo(
      ranks[keys[b]] ?? order.length,
    );
    if (rank != 0) return rank;
    final name = (a.name ?? '').compareTo(b.name ?? '');
    return name != 0 ? name : keys[a]!.compareTo(keys[b]!);
  });
}

final browseLayoutProviderGlitch =
    AsyncNotifierProvider<BrowseLayoutGlitch, Map<String, dynamic>>(
      BrowseLayoutGlitch.new,
      retry: (_, _) => null,
    );

class BrowseLayoutGlitch extends AsyncNotifier<Map<String, dynamic>> {
  BrowseLayoutGlitch({this.directory = getApplicationSupportDirectory});
  final Future<Directory> Function() directory;
  final _writes = DbWriteQueue();
  Future<File> _file() async =>
      File('${(await directory()).path}/glitch_browse_layout.json');

  @override
  Future<Map<String, dynamic>> build() async {
    final file = await _file();
    if (!await file.exists()) return defaultBrowseLayoutGlitch;
    final value = jsonDecode(await file.readAsString());
    if (!validBrowseLayoutGlitch(value)) {
      throw const FormatException('Invalid browse layout');
    }
    return Map<String, dynamic>.from(value as Map);
  }

  Future<void> _update(
    Map<String, dynamic> Function(Map<String, dynamic>) change,
  ) {
    final result = _writes.run(() async {
      final value = change(await future);
      if (!validBrowseLayoutGlitch(value)) {
        throw const FormatException('Invalid browse layout');
      }
      final file = await _file();
      await writeJsonFileGlitch(file, value);
      if (ref.mounted) state = AsyncData(value);
    });
    return result;
  }

  Future<void> setHidden(bool hidden) =>
      _update((current) => {...current, 'hideRecent': hidden});
  Future<void> setSwapPopularLatest(bool swap) =>
      _update((current) => {...current, swapPopularLatestKeyGlitch: swap});
  Future<void> apply(Map<String, dynamic> value) {
    final snapshot = {
      for (final entry in value.entries)
        entry.key: entry.value is List
            ? List.of(entry.value as List)
            : entry.value,
    };
    return _update((_) => snapshot);
  }

  Future<void> setOrder(ItemType type, List<String> keys) {
    final snapshot = List<String>.of(keys);
    final selected = snapshot.toSet();
    return _update(
      (current) => {
        ...current,
        type.name: snapshot.isEmpty
            ? <String>[]
            : [
                ...snapshot,
                ...List<String>.from(current[type.name] as List)
                    .where((key) => !selected.contains(key)),
              ],
      },
    );
  }
}
