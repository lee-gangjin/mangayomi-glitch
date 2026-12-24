import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:http_interceptor/http_interceptor.dart';

InterceptedClient animeRepoClientGlitch() => InterceptedClient.build(
  interceptors: [],
  client: MockClient((request) async {
    if (request.url.path == '/repo/repo.json') {
      return http.Response(
        '{"name":"Yūzōnō"}',
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (request.url.path != '/repo/index.min.json') {
      return http.Response('Not found', 404);
    }
    final entries = List.generate(200, (i) {
      final name = i == 199 ? 'AnimeOnsen' : 'Sample$i';
      final id = name.toLowerCase();
      return {
        'name': 'Aniyomi: $name',
        'pkg': 'eu.kanade.tachiyomi.animeextension.all.$id',
        'apk': '$id.apk',
        'lang': 'all',
        'code': 1,
        'version': '1.0.0',
        'nsfw': 0,
        'sources': [],
      };
    });
    return http.Response(jsonEncode(entries), 200);
  }),
);
