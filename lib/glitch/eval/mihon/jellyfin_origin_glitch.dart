import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/services/secure_storage.dart';
import 'package:mangayomi/glitch/utils/locale_glitch.dart';

import 'source_glitch.dart';

const jellyfinApksGlitch = {
  'be6028c529b767a6bbcf3ec063dad9aeecb1497f237529fe6b3ae61d75d10910',
  '6e72dfd9643f51a1ec56b26dbde1fca320186a5993c156b49b5af1dfc96d4f1b',
};

class JellyfinApprovalFailureGlitch implements Exception {
  @override
  String toString() => appKoGlitch
      ? '서버 주소를 설정에서 다시 확인한 뒤 로그인하세요.'
      : 'Confirm the server address in settings, then sign in again.';
}

String? jellyfinDigestGlitch(Source source) {
  if (source.sourceCodeLanguage != SourceCodeLanguage.mihon ||
      source.sourceCode?.isNotEmpty != true ||
      source.sourceCode!.length > 22369624) {
    return null;
  }
  final digest = sha256.convert(base64Decode(source.sourceCode!)).toString();
  return jellyfinApksGlitch.contains(digest) ? digest : null;
}

String jellyfinOriginGlitch(String address) {
  final url = Uri.tryParse(address.trim());
  if (url == null ||
      (url.scheme != 'https' && url.scheme != 'http') ||
      url.host.isEmpty ||
      url.userInfo.isNotEmpty ||
      url.hasQuery ||
      url.hasFragment) {
    throw JellyfinApprovalFailureGlitch();
  }
  return url.origin;
}

List<SourcePreference> _fields(Source source) {
  try {
    return (jsonDecode(source.preferenceList ?? '[]') as List)
        .map((row) => SourcePreference.fromJson(row))
        .toList();
  } catch (_) {
    throw JellyfinApprovalFailureGlitch();
  }
}

String? _address(Source source) =>
    _fields(source)
        .where((p) => p.key == 'host_url')
        .firstOrNull
        ?.editTextPreference
        ?.value;

Future<String?> _legacy(String generation) async {
  try {
    return await secureStorage.read(key: 'glitch-jellyfin-origin-$generation');
  } catch (_) {
    return null;
  }
}

Source preserveJellyfinApprovalGlitch(Source source) {
  if (source.originApprovalGlitch == null) return source;
  final latest = source.id == null ? null : isar.sources.getSync(source.id!);
  if (latest?.isAdded != true ||
      source.isAdded != true ||
      latest?.originApprovalGlitch != source.originApprovalGlitch ||
      latest?.sourceCode != source.sourceCode ||
      latest?.additionalParams != source.additionalParams ||
      latest?.preferenceList != source.preferenceList) {
    source.originApprovalGlitch = null;
  }
  return source;
}

Future<void> confirmJellyfinOriginGlitch(
  Source source,
  List<SourcePreference> current,
  String address,
) async {
  final digest = jellyfinDigestGlitch(source);
  if (digest == null || source.id == null) {
    throw JellyfinApprovalFailureGlitch();
  }
  final origin = jellyfinOriginGlitch(address);
  final generation = List.generate(
    24,
    (_) => Random.secure().nextInt(256),
  ).map((v) => v.toRadixString(16).padLeft(2, '0')).join();
  await dbWriteQueue.run(() async {
    final latest = isar.sources.getSync(source.id!);
    if (latest == null ||
        latest.isAdded != true ||
        latest.sourceCode != source.sourceCode ||
        mihonIdGlitch(latest) != mihonIdGlitch(source)) {
      throw JellyfinApprovalFailureGlitch();
    }
    final old = latest.originApprovalGlitch;
    final fields = _fields(latest);
    for (final field in fields) {
      if (field.key == 'host_url') {
        field.editTextPreference!.value = address.trim();
      }
      if (field.key == 'username' || field.key == 'password') {
        field.editTextPreference?.value = '';
      }
      if (field.key == 'library_pref') {
        field.listPreference?.entries = [];
        field.listPreference?.entryValues = [];
        field.listPreference?.valueIndex = null;
      }
    }
    final approval = jsonEncode({
      'digest': digest,
      'sourceId': mihonIdGlitch(latest),
      'localId': latest.id,
      'origin': origin,
      'generation': generation,
      'address': address.trim(),
    });
    await isar.writeTxn(() async {
      final saved = await isar.sources.get(source.id!);
      if (saved == null ||
          saved.sourceCode != latest.sourceCode ||
          saved.originApprovalGlitch != old ||
          saved.preferenceList != latest.preferenceList) {
        throw JellyfinApprovalFailureGlitch();
      }
      saved.originApprovalGlitch = approval;
      saved.preferenceList = jsonEncode(fields);
      saved.headers = null;
      await isar.sources.put(saved);
      for (final field in fields.where(
        (p) => [
          'host_url',
          'username',
          'password',
          'library_pref',
        ].contains(p.key),
      )) {
        final rows = await isar.sourcePreferences
            .filter()
            .sourceIdEqualTo(saved.id)
            .keyEqualTo(field.key)
            .findAll();
        await isar.sourcePreferences.deleteAll(rows.map((p) => p.id!).toList());
        field.id = null;
        field.sourceId = saved.id;
        await isar.sourcePreferences.put(field);
      }
    });
    source.originApprovalGlitch = approval;
    source.preferenceList = jsonEncode(fields);
    source.headers = null;
    current
      ..clear()
      ..addAll(fields);
  });
}

Future<Map<String, dynamic>?> jellyfinRequestApprovalGlitch(
  Source source,
  String digest,
  Map<String, dynamic> body,
) async {
  if (!jellyfinApksGlitch.contains(digest)) return null;
  final latest = source.id == null ? null : isar.sources.getSync(source.id!);
  final approval = latest?.originApprovalGlitch;
  Map<String, dynamic>? record;
  if (latest?.isAdded == true &&
      latest?.sourceCode == source.sourceCode &&
      latest?.originApprovalGlitch == source.originApprovalGlitch &&
      mihonIdGlitch(latest!) == mihonIdGlitch(source) &&
      approval != null) {
    final stored = approval.startsWith('{');
    final text = stored ? approval : await _legacy(approval);
    final now = isar.sources.getSync(source.id!);
    if (now?.isAdded != true ||
        now?.sourceCode != latest.sourceCode ||
        now?.originApprovalGlitch != approval ||
        now?.preferenceList != latest.preferenceList) {
      throw JellyfinApprovalFailureGlitch();
    }
    if (text != null) {
      Map<String, dynamic> parsed;
      try {
        parsed = jsonDecode(text) as Map<String, dynamic>;
      } catch (_) {
        throw JellyfinApprovalFailureGlitch();
      }
      if (parsed['digest'] == digest &&
          parsed['sourceId'] == mihonIdGlitch(latest) &&
          parsed['localId'] == latest.id &&
          (stored || parsed['generation'] == approval) &&
          parsed['address'] is String &&
          parsed['address'] == _address(latest) &&
          parsed['origin'] ==
              jellyfinOriginGlitch(parsed['address'] as String)) {
        record = parsed;
        body['preferences'] = _fields(latest);
      }
    }
  }
  if (record == null &&
      !{
        'preferencesAnime',
        'preferencesManga',
        'headersAnime',
        'headersManga',
        'supportLatestAnime',
        'supportLatestManga',
        'filtersAnime',
        'filtersManga',
      }.contains(body['method'])) {
    throw JellyfinApprovalFailureGlitch();
  }
  return record;
}
