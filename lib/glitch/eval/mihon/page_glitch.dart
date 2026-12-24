import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:mangayomi/models/page.dart';
import 'package:mangayomi/eval/http_response_extensions.dart';
import 'package:mangayomi/eval/mihon/service.dart';
import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';

import 'package:isar_community/isar.dart';
import 'package:mangayomi/glitch/repositories/chapter_query_glitch.dart';

import 'runtime_glitch.dart';
import 'drawing_glitch.dart';

Map<String, dynamic> mihonChapterGlitch(Source source, String url, [Isar? db]) {
  final chapter = chapterOfSourceGlitch(source.name, source.lang, url, db);
  final anime = source.itemType == ItemType.anime;
  final link = anime ? null : chapter?.manga.value?.link;
  return {
    anime ? 'episodeData' : 'chapterData': {
      'url': url,
      'name': ?chapter?.name,
      'scanlator': ?chapter?.scanlator,
      'date_upload': ?int.tryParse(chapter?.dateUpload ?? ''),
    },
    if (link != null && link.isNotEmpty) 'mangaData': {'url': link},
  };
}

PageUrl mihonPageGlitch(
  Source source,
  Map page,
  List<SourcePreference> preferences,
) {
  final headers = (page['headers'] as Map?)?.toMapStringString;
  final image = page['imageUrl'] as String?;
  final path = page['url'] as String?;
  if (image != null && image.isNotEmpty) {
    if ((page['render'] == true || page['request'] == true) &&
        page['index'] is int) {
      return MihonPageGlitch(
        source,
        page['index'],
        path ?? '',
        preferences,
        image: image,
        render: page['render'] == true,
        request: page['request'] == true,
        headers: headers,
      );
    }
    return PageUrl(image, headers: headers);
  }
  if (path == null ||
      path.isEmpty ||
      page['index'] is! int ||
      (page['index'] as int) < 0) {
    throw const FormatException('Missing Mihon page address');
  }
  return MihonPageGlitch(
    source,
    page['index'],
    path,
    preferences,
    request: page['request'] == true,
    headers: headers,
  );
}

class MihonPageGlitch extends PageUrl {
  MihonPageGlitch(
    this.source,
    this.index,
    this.path,
    this.preferences, {
    this.image,
    this.render = false,
    this.request = false,
    super.headers,
  }) : super(
         'mihon-page://${source.id}/$index/${sha256.convert(utf8.encode(image ?? path))}'
         '${(image ?? '').toLowerCase().contains('.gif') ? '.gif' : ''}',
       );

  final Source source;
  final int index;
  final String? image;
  final String path;
  final bool render;
  final bool request;
  final List<SourcePreference> preferences;

  Future<dynamic> _call(String method, String? image, [Map? more]) =>
      MihonRuntimeGlitch().call(source, {
        'method': method,
        'pageData': {'index': index, 'url': path, 'imageUrl': image},
        'preferences': preferences,
        ...?more,
      });

  Future<(Uri, Map<String, String>?)> resolve() async {
    final url = image ?? await _call('getImageUrl', null) as String;
    final original = Uri.parse(url);
    if (render) {
      final drawn = await resolveDrawingGlitch(
        original,
        (heights, background, imageHeaders) async =>
            await _call('renderPage', url, {
              'heights': heights,
              'background': background,
              'imageHeaders': imageHeaders,
            }) as Map?,
      );
      if (drawn != original) return (drawn, null);
    }
    if (!request) return (original, null);
    try {
      return mihonImageRequestGlitch(await _call('getImageRequest', url));
    } catch (_) {
      if (!original.isScheme('http') && !original.isScheme('https')) rethrow;
      return (original, null);
    }
  }
}

Future<(List<(int, Duration)>, bool)> mihonPaceGlitch(
  Source source,
  Uri url,
) async {
  final pace = await MihonRuntimeGlitch().call(source, {
    'method': 'requestPace',
    'pageData': {'index': 0, 'url': '', 'imageUrl': '$url'},
    'preferences': MihonExtensionService(source).getSourcePreferences(),
  });
  return (
    [
      for (final [int count, int ms] in pace['limits'] as List)
        (count, Duration(milliseconds: ms)),
    ],
    pace['moved'] == true,
  );
}

Future<dynamic> _imageAsk(
  Source source,
  Uri url,
  String method, [
  Future<void>? gone,
]) => MihonRuntimeGlitch().call(source, {
  'method': method,
  'pageData': {'index': 0, 'url': '', 'imageUrl': '$url'},
  'preferences': MihonExtensionService(source).getSourcePreferences(),
}, gone);

Future<(Uri, Map<String, String>)?> mihonImageFallbackGlitch(
  Source source,
  Uri url,
) async {
  final asked = await _imageAsk(source, url, 'getImageFallback');
  return asked == null ? null : mihonImageRequestGlitch(asked);
}

Future<(Uri, Map<String, String>, List<int>?)?> mihonImageSentGlitch(
  Source source,
  Uri url, [
  Future<void>? gone,
]) async =>
    mihonImageBytesGlitch(await _imageAsk(source, url, 'getImageSent', gone));

(Uri, Map<String, String>, List<int>?)? mihonImageBytesGlitch(dynamic asked) {
  if (asked == null) return null;
  final (url, headers) = mihonImageRequestGlitch(asked);
  final body = asked['body'];
  return (url, headers, body is List<int> ? body : null);
}

(Uri, Map<String, String>) mihonImageRequestGlitch(dynamic asked) {
  final url = Uri.parse(asked['url'] as String);
  if (!url.isScheme('http') && !url.isScheme('https')) {
    throw const FormatException('Mihon image address');
  }
  return (url, (asked['headers'] as Map).cast<String, String>());
}

Future<(Uri, Map<String, String>?)> Function()? pageResolverGlitch(
  PageUrl? page,
) => page is MihonPageGlitch ? page.resolve : null;
