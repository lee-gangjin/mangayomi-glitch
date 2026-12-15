import 'dart:convert';

import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/glitch/utils/toast_glitch.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/db.dart' as db;

const sourceCodeLimitGlitch = 0xFFFFFF - (1 << 20);

bool sourceCodeFitsGlitch(String code) =>
    code.length * 3 <= sourceCodeLimitGlitch ||
    utf8.encode(code).length <= sourceCodeLimitGlitch;

bool get _ko => appKoGlitch;

StateError sourceTooLargeGlitch(Source source) => StateError(
  _ko
      ? '확장 프로그램 크기 초과 (15 MiB): ${source.name}'
      : 'Extension too large (15 MiB): ${source.name}',
);

List<String> repairBrokenSourcesGlitch(Isar isar) {
  final broken = <int, String>{};
  for (final id in isar.sources.where().idProperty().findAllSync()) {
    try {
      isar.sources.getSync(id);
    } catch (_) {
      String? name;
      try {
        name = isar.sources
            .where()
            .idEqualTo(id)
            .nameProperty()
            .findFirstSync();
      } catch (_) {}
      broken[id] = name ?? '#$id';
    }
  }
  if (broken.isEmpty) return const [];
  isar.writeTxnSync(() {
    isar.sources.deleteAllSync(broken.keys.toList());
    isar.sourcePreferences
        .filter()
        .anyOf(broken.keys, (q, int id) => q.sourceIdEqualTo(id))
        .deleteAllSync();
  });
  return broken.values.toList();
}

void _toast(List<String> names) => botToast(
  _ko
      ? '손상된 확장 프로그램 삭제: ${names.join(', ')}'
      : 'Removed broken extensions: ${names.join(', ')}',
  second: 6,
);

Stream<T> repairSourcesGlitch<T>(
  Stream<T> Function() open, {
  Isar? isar,
  void Function(List<String> names) notify = _toast,
}) async* {
  while (true) {
    try {
      await for (final value in open()) {
        yield value;
      }
      return;
    } on RangeError {
      final removed = repairBrokenSourcesGlitch(isar ?? db.isar);
      if (removed.isEmpty) rethrow;
      notify(removed);
    }
  }
}
