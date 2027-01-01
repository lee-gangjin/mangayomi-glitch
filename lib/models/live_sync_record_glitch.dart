import 'package:isar_community/isar.dart';

part 'live_sync_record_glitch.g.dart';

@collection
class LiveSyncRecordGlitch {
  Id id = Isar.autoIncrement;

  @Index(unique: true, replace: true)
  late String key;

  @Index(composite: [CompositeIndex('kind')])
  late String scope;

  late String kind;

  @Index()
  late String entity;

  late String data;

  bool sealed = false;

  @Index(composite: [CompositeIndex('scope'), CompositeIndex('kind')])
  bool urgent = false;
}
