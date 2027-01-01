import 'package:isar_community/isar.dart';

part 'sync_chapter_alias_glitch.g.dart';

@collection
class SyncChapterAliasGlitch {
  Id id;

  @Index()
  int chapterClientId;

  SyncChapterAliasGlitch({required this.id, required this.chapterClientId});
}
