import 'dart:convert';

import 'package:mangayomi/glitch/utils/reader_image_residency_glitch.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:html/dom.dart' as dom;
import 'package:shiori/shiori.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/services/http/custom_extended_image_provider.dart';
import 'package:mangayomi/utils/headers.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:material_ui/material_ui.dart';

const novelImagePageInsetGlitch = 16.0;

Map<String, String> novelImageHeadersGlitch(WidgetRef ref, Chapter chapter) {
  final manga = chapter.manga.value;
  final source = manga?.source;
  final lang = manga?.lang;
  if (source == null || lang == null) return const {};
  return ref.read(
    headersProvider(source: source, lang: lang, sourceId: manga!.sourceId),
  );
}

String? novelRemoteImageSrcGlitch(dom.Element element) {
  if (element.localName != 'img') return null;
  final src = element.attributes['src']?.trim();
  if (src == null ||
      !RegExp(
        r'^(https?://|data:image/[^;]+;base64,)',
        caseSensitive: false,
      ).hasMatch(src)) {
    return null;
  }
  return src;
}

final _dataScheme = RegExp(r'^data:', caseSensitive: false);
final _base64Body = RegExp(r'[a-zA-Z0-9+/_-]*');
final _singlePadding = RegExp(r'[AEIMQUYcgkosw048](?:=|%3[Dd])$');
final _doublePadding = RegExp(r'[AQgw](?:=|%3[Dd]){2}$');

bool _validInlineImage(String src) {
  final start = src.indexOf(',') + 1;
  final end = _base64Body.matchAsPrefix(src, start)!.end;
  return switch ((end - start) % 4) {
    0 => end == src.length,
    2 => _doublePadding.matchAsPrefix(src, end - 1) != null,
    3 => _singlePadding.matchAsPrefix(src, end - 1) != null,
    _ => false,
  };
}

ImageProvider? novelRemoteImageProviderGlitch(
  String src,
  Map<String, String> headers,
) {
  if (!_dataScheme.hasMatch(src)) {
    return CustomExtendedNetworkImageProvider(src, headers: headers);
  }
  try {
    return MemoryImage(base64Decode(src.substring(src.indexOf(',') + 1)));
  } on FormatException {
    return null;
  }
}

Widget? novelRemoteImageGlitch(
  dom.Element element, {
  required Map<String, String> headers,
  double? pageHeight,
  bool measureOnly = false,
  Object? owner,
}) {
  final src = novelRemoteImageSrcGlitch(element);
  if (src == null) return null;
  if (measureOnly && _dataScheme.hasMatch(src) && !_validInlineImage(src)) {
    return null;
  }
  final provider = measureOnly
      ? null
      : novelRemoteImageProviderGlitch(src, headers);
  if (!measureOnly && provider == null) return null;
  final image = provider == null
      ? null
      : Image(
          image: owner == null
              ? provider
              : provider.retainReaderImageGlitch(owner),
          fit: pageHeight == null ? BoxFit.fitWidth : BoxFit.contain,
          width: double.infinity,
          errorBuilder: (context, error, _) {
            AppLogger.log(
              'novel image failed: ${src.length > 120 ? src.substring(0, 120) : src}: $error',
              logLevel: LogLevel.error,
            );
            return Container(
              padding: const EdgeInsets.all(ShioriSpace.s8),
              color: context.shiori.color.error.background,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Symbols.broken_image_rounded,
                    color: context.shiori.color.error.foreground,
                  ),
                  const SizedBox(width: ShioriSpace.s8),
                  Flexible(
                    child: Text(
                      'Image not loaded: ${Uri.tryParse(src)?.pathSegments.lastOrNull ?? src}',
                      style: TextStyle(
                        color: context.shiori.color.error.foreground,
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
  if (pageHeight == null) {
    return image == null
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.symmetric(vertical: ShioriSpace.s8),
            child: image,
          );
  }
  return SizedBox(height: pageHeight, width: double.infinity, child: image);
}

class NovelImageScopeGlitch extends InheritedWidget {
  const NovelImageScopeGlitch({
    super.key,
    required this.headers,
    required super.child,
  });

  final Map<String, String> headers;

  static Map<String, String>? of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<NovelImageScopeGlitch>()
      ?.headers;

  @override
  bool updateShouldNotify(NovelImageScopeGlitch oldWidget) =>
      oldWidget.headers != headers;
}

Widget? novelScopedRemoteImageGlitch(
  BuildContext context,
  dom.Element element,
) {
  final headers = NovelImageScopeGlitch.of(context);
  return headers == null
      ? null
      : novelRemoteImageGlitch(element, headers: headers);
}
