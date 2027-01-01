import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/repositories/settings_repository.dart';

bool sourceReadAllowedGlitch() =>
    settingsRepository.current.incognitoMode != true;

String _context(Source source, List<SourcePreference> preferences) => sha256
    .convert(
      utf8.encode(
        jsonEncode([
          source.id,
          source.baseUrl,
          source.sourceCode,
          source.sourceCodeLanguage.name,
          source.additionalParams,
          source.preferenceList,
          source.headers,
          source.isAdded,
          (preferences..sort((a, b) => (a.key ?? '').compareTo(b.key ?? '')))
              .map((p) => p.toJson())
              .toList(),
        ]),
      ),
    )
    .toString();

String? sourceReadContextGlitch(Source source) {
  try {
    return _context(
      source,
      isar.sourcePreferences.filter().sourceIdEqualTo(source.id).findAllSync(),
    );
  } on IsarError {
    return null;
  }
}

Future<bool> sourceReadContextCurrentGlitch(int id, String? context) async {
  if (context == null) return false;
  try {
    final source = await isar.sources.get(id);
    final settings = await isar.settings.get(227);
    final preferences = await isar.sourcePreferences
        .filter()
        .sourceIdEqualTo(id)
        .findAll();
    return source != null &&
        settings?.incognitoMode != true &&
        _context(source, preferences) == context;
  } on IsarError {
    return false;
  }
}

Future<bool> sourceReadRequestCurrentGlitch(
  int sourceId,
  String url,
  Map<String, dynamic> message,
) async {
  if (!await sourceReadContextCurrentGlitch(
    sourceId,
    message['context'] as String,
  )) {
    return false;
  }
  final chapter = await isar.chapters.get(message['chapterId'] as int);
  final manga = await isar.mangas.get(message['mangaId'] as int);
  return chapter != null &&
      manga?.sourceId == sourceId &&
      chapter.mangaId == manga?.id &&
      chapter.url == url &&
      chapter.readUpdatedAtGlitch == message['readAt'] &&
      chapter.lastPageRead == message['lastPageRead'] &&
      chapter.isRead == (message['progress'] as Map)['read'];
}
