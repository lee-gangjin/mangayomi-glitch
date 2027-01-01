import 'package:fixnum/fixnum.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';

const _prefix = 'mihon-id:';

String? _id(Object? value) {
  if (value is! int && value is! String) return null;
  return int.tryParse('$value', radix: 10)?.toString();
}

Int64? mihonProtoIdGlitch(Object? raw) {
  final id = _id(raw);
  return id == null ? null : Int64.parseInt(id);
}

void preserveMihonIdGlitch(Source source, Object? raw) {
  final id = _id(raw);
  if (id != null) source.additionalParams = '$_prefix$id';
}

String? mihonIdGlitch(Source source) {
  final params = source.additionalParams ?? '';
  if (!params.startsWith(_prefix)) return null;
  return _id(params.substring(_prefix.length));
}

int? catalogIdGlitch(Source source) {
  final id = mihonIdGlitch(source);
  if (source.sourceCodeLanguage == SourceCodeLanguage.mihon &&
      id != null &&
      source.id == _alternateKey(source, id)) {
    return 'mihon-$id'.hashCode;
  }
  return source.id;
}

int _alternateKey(Source source, String id) =>
    'mihon-${source.itemType.name}-$id'.hashCode;

String? _sharedGlitch(Source? source, int id) {
  final original = source == null ? null : mihonIdGlitch(source);
  return source?.sourceCodeLanguage == SourceCodeLanguage.mihon &&
          original != null &&
          id == 'mihon-$original'.hashCode
      ? original
      : null;
}

List<int> sharedSourceIdsGlitch(Source? Function(int) lookup, int id) {
  final source = lookup(id);
  final original = _sharedGlitch(source, id);
  return [
    id,
    if (original != null)
      for (final type in [ItemType.manga, ItemType.anime])
        if (type != source!.itemType) 'mihon-${type.name}-$original'.hashCode,
  ];
}

int localSourceIdGlitch(Source? Function(int) lookup, int id, ItemType type) {
  final source = lookup(id);
  final original = _sharedGlitch(source, id);
  return original == null || source!.itemType == type || type == ItemType.novel
      ? id
      : 'mihon-${type.name}-$original'.hashCode;
}

Source localMihonListingGlitch(Source source, Source? Function(int) lookup) {
  final id = mihonIdGlitch(source);
  if (source.sourceCodeLanguage != SourceCodeLanguage.mihon ||
      id == null ||
      source.id != 'mihon-$id'.hashCode) {
    return source;
  }
  final original = lookup(source.id!);
  if (original?.itemType == source.itemType) return source;
  final alternate = _alternateKey(source, id);
  final other = lookup(alternate);
  bool sameSource(Source s) =>
      s.sourceCodeLanguage == SourceCodeLanguage.mihon &&
      mihonIdGlitch(s) == id &&
      s.lang == source.lang;
  if (other != null && sameSource(other) && other.itemType == source.itemType) {
    return Source.fromJson(source.toJson())..id = alternate;
  }
  if (original == null || !sameSource(original)) return source;
  if (other != null || alternate == source.id) {
    throw StateError('Conflicting Mihon source keys');
  }
  return Source.fromJson(source.toJson())..id = alternate;
}

bool recoverMihonIdGlitch(Source stored, Source listing) {
  final id = mihonIdGlitch(listing);
  if (listing.sourceCodeLanguage != SourceCodeLanguage.mihon ||
      id == null ||
      (stored.additionalParams ?? '').isNotEmpty ||
      stored.id != listing.id ||
      catalogIdGlitch(listing) != 'mihon-$id'.hashCode ||
      stored.lang != listing.lang ||
      stored.name != listing.name ||
      stored.baseUrl != listing.baseUrl ||
      stored.itemType != listing.itemType) {
    return false;
  }
  preserveMihonIdGlitch(stored, id);
  return true;
}

String? storedMihonTitleGlitch(
  Source source,
  String url, {
  bool favorite = true,
}) {
  final db = Isar.getInstance('mangayomiDb');
  final id = source.id;
  final original = mihonIdGlitch(source);
  if (db == null ||
      id == null ||
      url.isEmpty ||
      source.sourceCodeLanguage != SourceCodeLanguage.mihon ||
      source.itemType != ItemType.manga ||
      (original != null &&
          catalogIdGlitch(source) != 'mihon-$original'.hashCode)) {
    return null;
  }
  final rows = db.mangas
      .where()
      .favoriteItemTypeEqualTo(favorite, ItemType.manga)
      .filter()
      .sourceIdEqualTo(id)
      .linkEqualTo(url)
      .langEqualTo(source.lang)
      .limit(2)
      .nameProperty()
      .findAllSync();
  if (rows.length != 1 || (rows.single?.trim().isEmpty ?? true)) return null;
  return rows.single;
}
