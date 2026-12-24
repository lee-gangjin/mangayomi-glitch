import 'package:mangayomi/glitch/eval/mihon/page_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/eval/mihon/detail_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/eval/mihon/filters_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/eval/mihon/runtime_glitch.dart'; // GLITCH
import 'package:mangayomi/glitch/eval/mihon/listing_page_glitch.dart'; // GLITCH
import 'dart:convert';
import 'dart:math';

import 'package:mangayomi/eval/http_response_extensions.dart';
import 'package:mangayomi/eval/model/filter.dart';
import 'package:mangayomi/eval/model/m_chapter.dart';
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/eval/model/m_pages.dart';
import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/models/page.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/video.dart';
// GLITCH

import '../../models/manga.dart';
import '../interface.dart';

/// Some Mihon sources return memo data without repeating the requested slug.
/// The memo enriches that address; storing it alone loses the work on refresh.
String resolveMihonDetailUrl(String requestedUrl, String? returnedUrl) {
  const memoMarker = '|mangayomi-memo|';
  final returned = returnedUrl?.trim() ?? '';
  if (returned.isEmpty) return requestedUrl;
  if (returned.startsWith(memoMarker)) {
    final base = requestedUrl.split(memoMarker).first;
    return base.isEmpty ? requestedUrl : '$base$returned';
  }
  return returned;
}

class MihonExtensionService implements ExtensionService {
  @override
  late Source source;

  MihonExtensionService(this.source); // GLITCH
  final _runtime = MihonRuntimeGlitch();

  @override
  void dispose() => _runtime.dispose(); // GLITCH

  @override
  Map<String, String> getHeaders() {
    return source.headers != null && source.headers!.isNotEmpty
        ? (jsonDecode(source.headers!) as Map?)?.toMapStringString ?? {}
        : {};
  }

  @override
  bool get supportsLatest {
    return source.supportLatest ?? false;
  }

  @override
  String get sourceBaseUrl {
    return source.baseUrl!;
  }

  @override
  Future<MPages> getPopular(int page) async {
    final name = source.itemType == ItemType.anime ? "Anime" : "Manga";
    final res = await _runtime.call(source, { // GLITCH
      "method": "getPopular$name",
      "page": mihonListingPageGlitch(page), // GLITCH
      "search": "",
      "preferences": getSourcePreferences(),
    });
    return mihonListingGlitch(res, source.itemType); // GLITCH
  }

  @override
  Future<MPages> getLatestUpdates(int page) async {
    final name = source.itemType == ItemType.anime ? "Anime" : "Manga";
    final res = await _runtime.call(source, { // GLITCH
      "method": "getLatest$name",
      "page": mihonListingPageGlitch(page), // GLITCH
      "search": "",
      "preferences": getSourcePreferences(),
    });
    return mihonListingGlitch(res, source.itemType); // GLITCH
  }

  @override
  Future<MPages> search(String query, int page, List<dynamic> filters) async {
    final name = source.itemType == ItemType.anime ? "Anime" : "Manga";
    final res = await _runtime.call(source, { // GLITCH
      "method": "getSearch$name",
      "page": max(1, page),
      "search": query,
      "filterList": mihonFiltersGlitch(filters), // GLITCH
      "preferences": getSourcePreferences(),
    });
    return mihonListingGlitch(res, source.itemType); // GLITCH
  }

  @override
  Future<MManga> getDetail(String url) async {
    final name = source.itemType == ItemType.anime ? "Anime" : "Manga";
    final res = await _runtime.call(source, { // GLITCH
      "method": "getDetails$name",
      if (source.itemType == ItemType.manga) "mangaData": {"url": url},
      if (source.itemType == ItemType.anime) "animeData": {"url": url},
      "preferences": getSourcePreferences(),
    });
    final data = res as Map<String, dynamic>; // GLITCH
    final detail = MihonDetailGlitch( // GLITCH
      name: data['title'],
      link: resolveMihonDetailUrl(url, data['url'] as String?),
      artist: data['artist'],
      author: data['author'],
      description: data['description'],
      genre:
          (data['genre'] as String?)
              ?.split(',')
              .map((e) => e.toString())
              .toList() ??
          [],
      status: switch (data['status'] as int?) {
        1 => Status.ongoing,
        2 => Status.completed,
        4 => Status.publishingFinished,
        5 => Status.canceled,
        6 => Status.onHiatus,
        _ => Status.unknown,
      },
      imageUrl: data['thumbnail_url'], // GLITCH
    );
    await detail.loadChapters(() => getChapterList(url)); // GLITCH
    return detail;
  }

  Future<List<MChapter>> getChapterList(String url) async {
    final res = await _runtime.call(source, { // GLITCH
      "method": source.itemType == ItemType.anime
          ? "getEpisodeList"
          : "getChapterList",
      if (source.itemType == ItemType.manga) "mangaData": {"url": url},
      if (source.itemType == ItemType.anime) "animeData": {"url": url},
      "preferences": getSourcePreferences(),
    });
    final data = res as List; // GLITCH
    return data
        .map(
          (e) => MChapter(
            name: e['name'],
            url: e['url'],
            dateUpload:
                (e['date_upload'] as int?)?.toString() ??
                DateTime.now().millisecondsSinceEpoch.toString(),
            scanlator: e['scanlator'],
          ),
        )
        .toList();
  }

  @override
  Future<List<PageUrl>> getPageList(String url) async {
    final preferences = getSourcePreferences(); // GLITCH
    final res = await _runtime.call(source, { // GLITCH
      "method": "getPageList",
      ...mihonChapterGlitch(source, url), // GLITCH
      "preferences": preferences, // GLITCH
    });
    final data = res as List; // GLITCH
    return data.map((e) => mihonPageGlitch(source, e, preferences)).toList(); // GLITCH
  }

  @override
  Future<List<Video>> getVideoList(String url) async {
    final res = await _runtime.call(source, { // GLITCH
      "method": "getVideoList",
      ...mihonChapterGlitch(source, url), // GLITCH
      "preferences": getSourcePreferences(),
    });
    final data = res as List; // GLITCH
    final videos = <Video>[];
    for (final e in data) {
      if (e is! Map) continue;
      final videoUrl = (e['videoUrl'] as String?)?.trim() ?? '';
      final rawUrl = (e['url'] as String?)?.trim() ?? '';
      final effectiveUrl = (videoUrl.isNotEmpty && videoUrl != 'null')
          ? videoUrl
          : rawUrl;
      if (effectiveUrl.isEmpty || effectiveUrl == 'null') continue;
      final originalUrl = (rawUrl.isNotEmpty && rawUrl != 'null')
          ? rawUrl
          : effectiveUrl;
      final rawQuality = (e['quality'] as String?)?.trim() ?? '';
      final rawTitle = (e['videoTitle'] as String?)?.trim() ?? '';
      final quality = rawQuality.isNotEmpty
          ? rawQuality
          : (rawTitle.isNotEmpty ? rawTitle : 'Default');

      final tempHeaders =
          e['headers']?['namesAndValues\$okhttp'] as List<dynamic>?;
      final Map<String, String> headers = {};
      if (tempHeaders != null) {
        for (var i = 0; i + 1 < tempHeaders.length; i += 2) {
          headers[tempHeaders[i].toString()] = tempHeaders[i + 1].toString();
        }
      } else if (e['headers'] is Map) {
        (e['headers'] as Map).forEach((k, v) {
          if (k != null && v != null && k != 'namesAndValues\$okhttp') {
            headers[k.toString()] = v.toString();
          }
        });
      }
      videos.add(
        Video(
          effectiveUrl, // GLITCH
          quality,
          originalUrl, // GLITCH
          headers: headers,
          audios:
              (e['audioTracks'] as List?)
                  ?.map(
                    (e) => Track(
                      file: e['file'] ?? e['url'], // GLITCH
                      label: e['label'] ?? e['lang'],
                    ),
                  )
                  .toList() ??
              [],
          subtitles:
              (e['subtitleTracks'] as List?)
                  ?.map(
                    (e) => Track(
                      file: e['file'] ?? e['url'], // GLITCH
                      label: e['label'] ?? e['lang'],
                    ),
                  )
                  .toList() ??
              [],
        ),
      );
    }
    return videos;
  }

  @override
  Future<String> getHtmlContent(String name, String url) async {
    return "";
  }

  @override
  Future<String> cleanHtmlContent(String html) async {
    return html;
  }

  @override
  FilterList getFilterList() {
    return source.getFilterList() ?? FilterList([]);
  }

  @override
  List<SourcePreference> getSourcePreferences() {
    if (source.preferenceList == null) {
      return [];
    }
    final data = jsonDecode(source.preferenceList!) as List;
    return data.map((e) => SourcePreference.fromJson(e)).toList();
  }
// GLITCH
}
