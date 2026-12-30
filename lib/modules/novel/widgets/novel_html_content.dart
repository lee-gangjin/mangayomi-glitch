import 'package:mangayomi/services/reader/decoded_image_budget.dart'; // GLITCH
import 'dart:convert'; // GLITCH
import 'package:mangayomi/services/http/custom_extended_image_provider.dart'; // GLITCH
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/modules/novel/utils/novel_paginator.dart';
import 'package:shiori/shiori.dart';

Color parseNovelColor(String hex, {Color? fallback}) {
  try {
    String hexColor = hex.trim().replaceAll('#', '');
    if (hexColor.length == 6) {
      return Color(int.parse('FF$hexColor', radix: 16));
    } else if (hexColor.length == 8) {
      return Color(int.parse(hexColor, radix: 16));
    }
  } catch (_) {}
  // shiori: the book's own styles, set against whatever page colour the reader chose
  return fallback ?? Colors.grey;
}

TextAlign getNovelTextAlign(NovelTextAlign textAlign) {
  switch (textAlign) {
    case NovelTextAlign.left:
      return TextAlign.left;
    case NovelTextAlign.center:
      return TextAlign.center;
    case NovelTextAlign.right:
      return TextAlign.right;
    case NovelTextAlign.block:
      return TextAlign.justify;
  }
}

/// Bottom strip showing scroll percentage or current page/spread label in the
/// novel reader when enabled.
class NovelScrollProgressBanner extends StatelessWidget {
  final Stream<double> rebuildStream;
  final bool isContinuous;
  final NovelPaginationResult? Function() cachedPagination;
  final PageMode effectivePageMode;
  final int Function() currentSpreadIndex;
  final double Function() offset;
  final double Function() maxOffset;

  const NovelScrollProgressBanner({
    super.key,
    required this.rebuildStream,
    required this.isContinuous,
    required this.cachedPagination,
    required this.effectivePageMode,
    required this.currentSpreadIndex,
    required this.offset,
    required this.maxOffset,
  });

  String _label() {
    final pagination = cachedPagination();
    if (!isContinuous && pagination != null && pagination.pageCount > 0) {
      return effectivePageMode == PageMode.doublePage
          ? pagination.pageLabelForSpread(currentSpreadIndex())
          : pagination.pageLabelForIndex(currentSpreadIndex());
    }
    final curMax = maxOffset();
    final scrollPercentage = curMax > 0
        ? ((offset() / curMax) * 100).clamp(0, 100).toInt()
        : 0;
    return '$scrollPercentage %';
  }

  @override
  Widget build(BuildContext context) {
    return _LabelBuilder( // GLITCH
      stream: rebuildStream,
      label: _label,
      builder: (context, displayLabel) {
        return Consumer(
          builder: (context, ref, child) {
            final customBackgroundColor = ref.watch(
              novelReaderThemeStateProvider,
            );
            final customTextColor = ref.watch(
              novelReaderTextColorStateProvider,
            );
            return Row(
              children: [
                Expanded(
                  child: Container(
                    color: Color(
                      int.tryParse(
                        'FF${customBackgroundColor.replaceAll('#', '')}',
                        radix: 16,
                      ) ?? 0xFFFFFFFF,
                    ),
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(ShioriSpace.s4),
                        child: Text(
                          displayLabel,
                          style: TextStyle(
                            color: Color(
                              int.tryParse(
                                'FF${customTextColor.replaceAll('#', '')}',
                                radix: 16,
                              ) ?? 0xFF000000,
                            ),
                            fontSize: context.shiori.text.row.fontSize,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _LabelBuilder extends StatefulWidget {
  const _LabelBuilder({
    required this.stream,
    required this.label,
    required this.builder,
  });
  final Stream<double> stream;
  final String Function() label;
  final Widget Function(BuildContext context, String label) builder;

  @override
  State<_LabelBuilder> createState() => _LabelBuilderState();
}

class _LabelBuilderState extends State<_LabelBuilder> {
  StreamSubscription<double>? _events;
  String? _shown;

  void _listen() {
    _events?.cancel();
    _events = widget.stream.listen((_) {
      if (widget.label() != _shown) setState(() {});
    });
  }

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didUpdateWidget(_LabelBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.stream != widget.stream) _listen();
  }

  @override
  void dispose() {
    _events?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, _shown = widget.label());
}

// GLITCH
final _dataScheme = RegExp(r'^data:', caseSensitive: false);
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

class NovelIllustrationsGlitch {
  final _inline = <String, ImageProvider>{};

  ImageProvider? provider(String src, Map<String, String> headers, int? width) {
    final inline = _dataScheme.hasMatch(src);
    final cached = inline ? _inline[src] : null;
    if (cached != null &&
        (cached is ResizeImage ? cached.width : null) == width) {
      return cached;
    }
    final source = cached is ResizeImage
        ? cached.imageProvider
        : cached ?? novelRemoteImageProviderGlitch(src, headers);
    if (source == null) return null;
    final image = ResizeImage.resizeIfNeeded(
      width,
      null,
      source,
    ).retainReaderImageGlitch(this);
    if (inline) _inline[src] = image;
    return image;
  }

  void dispose() {
    _inline.clear();
    releaseReaderImagesGlitch(this);
  }
}
