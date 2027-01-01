import 'dart:convert';

import 'package:mangayomi/models/page.dart';
import 'package:mangayomi/models/video.dart';
import 'package:path/path.dart' as p;

class DownloadPlan {
  DownloadPlan({
    required this.identity,
    required this.kind,
    required this.pages,
    this.video,
    this.createdAt = 0,
  });
  final String identity;
  final String kind;
  final List<PageUrl> pages;
  final Video? video;
  final int createdAt;

  String encode() => jsonEncode({
    'version': 1,
    'identity': identity,
    'kind': kind,
    'createdAt': createdAt,
    'pages': pages.map((page) => page.toJson()).toList(),
    'video': video?.toJson(),
  });

  static DownloadPlan? decode(String? data, {required String identity}) {
    if (data == null) return null;
    try {
      final map = jsonDecode(data) as Map<String, dynamic>;
      if (map['version'] != 1 ||
          map['identity'] != identity ||
          !['images', 'video', 'hls', 'novel'].contains(map['kind'])) {
        return null;
      }
      final pages = (map['pages'] as List).map((raw) {
        final value = raw as Map<String, dynamic>;
        final page = PageUrl.fromJson(value)
          ..fileName = value['fileName'] as String?;
        final uri = Uri.tryParse(page.url);
        if (uri == null ||
            !['http', 'https'].contains(uri.scheme) ||
            uri.host.isEmpty) {
          throw const FormatException('Invalid transfer URL');
        }
        final target = page.fileName;
        if (target != null &&
            (p.isAbsolute(target) || p.split(target).contains('..'))) {
          throw const FormatException('Invalid transfer destination');
        }
        return page;
      }).toList();
      if (pages.isEmpty) return null;
      return DownloadPlan(
        identity: identity,
        kind: map['kind'] as String,
        pages: pages,
        createdAt: map['createdAt'] as int? ?? 0,
        video: map['video'] == null
            ? null
            : Video.fromJson(map['video'] as Map<String, dynamic>),
      );
    } catch (_) {
      return null;
    }
  }
}
