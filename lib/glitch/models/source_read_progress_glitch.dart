import 'package:mangayomi/eval/model/m_chapter.dart';
import 'package:mangayomi/models/chapter.dart';

int? readIntegerGlitch(String? value) {
  if (value == null || !RegExp(r'^(0|[1-9][0-9]*)$').hasMatch(value)) {
    return null;
  }
  final parsed = int.tryParse(value);
  return parsed != null && parsed <= 9007199254740991 ? parsed : null;
}

void stampChapterReadGlitch(Object? value, Object? before) {
  if (value is! Chapter) return;
  final old = before is Chapter ? before : null;
  if (old == null) {
    value.readUpdatedAtGlitch ??=
        value.isRead == true || (readIntegerGlitch(value.lastPageRead) ?? 0) > 0
        ? value.updatedAt ?? 0
        : 0;
    return;
  }
  final previous = old.readUpdatedAtGlitch ?? old.updatedAt ?? 0;
  if (value.isRead != old.isRead || value.lastPageRead != old.lastPageRead) {
    if ((value.readUpdatedAtGlitch ?? 0) <= previous) {
      value.readUpdatedAtGlitch = value.updatedAt ?? 0;
    }
  } else {
    if ((value.readUpdatedAtGlitch ?? 0) < previous ||
        value.readUpdatedAtGlitch == null) {
      value.readUpdatedAtGlitch = previous;
    }
  }
}

bool applySourceReadProgressGlitch(
  Chapter chapter,
  MChapter remote, {
  bool isNew = false,
}) {
  final read = remote.isRead;
  if (read == null) return false;
  final page = readIntegerGlitch(remote.lastPageRead);
  final at = readIntegerGlitch(remote.readAt);
  if ((remote.lastPageRead != null && page == null) ||
      (remote.readAt != null && (at == null || at == 0))) {
    return false;
  }
  if (!isNew &&
      (at == null ||
          at <= (chapter.readUpdatedAtGlitch ?? chapter.updatedAt ?? 0))) {
    return false;
  }
  chapter
    ..isRead = read
    ..lastPageRead = page == null || page == 0 ? '' : '$page'
    ..readUpdatedAtGlitch = at ?? 0;
  return true;
}
