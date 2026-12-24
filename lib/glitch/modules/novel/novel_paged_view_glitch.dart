part of '../../../modules/novel/novel_reader_view.dart';

extension _NovelPagedViewGlitch on _NovelWebViewState {
  Widget _buildNovelHtmlWidget({
    required BuildContext context,
    required String htmlData,
    required String? fontFamily,
    required int fontSize,
    required double lineHeight,
    required int padding,
    required TextAlign textAlign,
    required bool removeExtraSpacing,
    required Color textColor,
    required Color backgroundColor,
    required bool showTts,
    EpubNovel? measureBookGlitch,
    required Chapter sequenceChapterGlitch,
    bool measureOnlyGlitch = false, // GLITCH
    bool scrollFragmentGlitch = false, // GLITCH
  }) {
    final illustrations =
        _sequenceGlitch.entries[sequenceChapterGlitch.id]!.illustrations;
    final width = _sequenceGlitch.width;
    final column = _sequenceGlitch.spread && !_readerMode.isContinuous
        ? (width - 1) / 2
        : width;
    final decodeWidth = max(
      1,
      (column * View.of(context).devicePixelRatio).ceil(),
    );
    Widget html(({int paragraph, int wordStart, int wordEnd})? tts) {
      final showTts = tts != null;
      final imageHeaders = novelImageHeadersGlitch(ref, sequenceChapterGlitch);
      final imagePage = measureOnlyGlitch || !_readerMode.isContinuous
          ? max(
              1.0,
              _sequenceGlitch.height - 2 * padding - novelImagePageInsetGlitch,
            )
          : null;
      return NovelRetainedHtmlGlitch(
        // GLITCH
        revision: (
          htmlData,
          illustrations,
          decodeWidth,
          fontFamily,
          fontSize,
          lineHeight,
          padding,
          textAlign,
          removeExtraSpacing,
          NovelDefaultsGlitch.current.paragraphSpacing,
          textColor,
          backgroundColor,
          tts,
          measureOnlyGlitch,
          scrollFragmentGlitch,
          _readerMode,
          _sequenceGlitch.height,
          measureBookGlitch,
          imageHeaders,
        ),
        builder: (context) => novelPageTextScaleGlitch(
          // GLITCH
          context: context,
          fontSize: fontSize.toDouble(),
          paged: measureOnlyGlitch || !_readerMode.isContinuous, // GLITCH
          pageHeight: measureOnlyGlitch || _readerMode.isContinuous
              ? null
              : _sequenceGlitch.height, // GLITCH
          builder: (effectiveFontSize) => Html(
            data:
                !measureOnlyGlitch &&
                    (!_readerMode.isContinuous || scrollFragmentGlitch) &&
                    showTts
                ? NovelTtsService.instance.highlightPageGlitch(
                    htmlData,
                    tts.paragraph,
                    tts.wordStart,
                    tts.wordEnd,
                  )
                : htmlData, // GLITCH
            style: {
              "body": Style(
                fontFamily: fontFamily,
                fontSize: FontSize(effectiveFontSize), // GLITCH
                color: textColor,
                backgroundColor: backgroundColor,
                margin: Margins.zero,
                padding: scrollFragmentGlitch
                    ? HtmlPaddings.symmetric(horizontal: padding.toDouble())
                    : HtmlPaddings.all(padding.toDouble()), // GLITCH
                lineHeight: LineHeight(lineHeight),
                textAlign: textAlign,
              ),
              "p": Style(
                fontFamily: fontFamily,
                margin: Margins.only(
                  bottom: novelParagraphSpacingGlitch(removeExtraSpacing),
                ),
                fontSize: FontSize(effectiveFontSize), // GLITCH
                lineHeight: LineHeight(lineHeight),
                textAlign: textAlign,
              ),
              "div": Style(
                fontFamily: fontFamily,
                fontSize: FontSize(effectiveFontSize), // GLITCH
                lineHeight: LineHeight(lineHeight),
                textAlign: textAlign,
              ),
              "span": Style(
                fontFamily: fontFamily,
                fontSize: _readerMode.isContinuous && !measureOnlyGlitch
                    ? FontSize(effectiveFontSize)
                    : null, // GLITCH
                lineHeight: LineHeight(lineHeight),
              ),
              "h1, h2, h3, h4, h5, h6": Style(
                fontFamily: fontFamily,
                color: textColor,
                lineHeight: LineHeight(lineHeight),
                textAlign: textAlign,
              ),
              // shiori: document styling on the user-selected book background
              "a": Style(
                color: Colors.blue, // shiori: document colours on the reader-selected book background
                textDecoration: TextDecoration.underline,
              ),
              // shiori: document styling on the user-selected book background
              "img": Style(
                width: Width(100, Unit.percent),
                height: Height.auto(),
              ),
              // shiori: document styling on the user-selected book background
              "table": Style(
                border: Border.all(color: Colors.grey, width: 1), // shiori: document colours on the reader-selected book background
                margin: Margins.symmetric(vertical: 10),
              ),
              // shiori: document styling on the user-selected book background
              "td, th": Style(
                border: Border.all(color: Colors.grey, width: 0.5), // shiori: document colours on the reader-selected book background
                padding: HtmlPaddings.all(8),
              ),
              // shiori: document styling on the user-selected book background
              "th": Style(
                fontWeight: FontWeight.bold,
                backgroundColor: Colors.grey.withValues(alpha: 0.2), // shiori: document colours on the reader-selected book background
              ),
              // shiori: document styling on the user-selected book background
              "blockquote": Style(
                border: Border(left: BorderSide(color: Colors.grey, width: 4)), // shiori: document colours on the reader-selected book background
                padding: HtmlPaddings.only(left: 15),
                margin: Margins.symmetric(vertical: 10),
                fontStyle: FontStyle.italic,
              ),
              // shiori: document styling on the user-selected book background
              "pre, code": Style(
                backgroundColor: Colors.grey.withValues(alpha: 0.2), // shiori: document colours on the reader-selected book background
                padding: HtmlPaddings.all(8),
                fontFamily: 'monospace',
              ),
              "hr": Style(margin: Margins.symmetric(vertical: 20)),
              if (showTts && tts.paragraph >= 0)
                "[data-tts-active]": Style(
                  // shiori: TTS paragraph wash, same value as the upstream continuous view
                  backgroundColor: context.shiori.color.accentInk.withValues(
                    alpha: 0.10,
                  ),
                  border: (!_readerMode.isContinuous || scrollFragmentGlitch)
                      ? null
                      : Border(
                          // GLITCH
                          left: BorderSide(
                            color: context.shiori.color.accentInk,
                            width: 3,
                          ),
                        ),
                  padding: (!_readerMode.isContinuous || scrollFragmentGlitch)
                      ? null
                      : HtmlPaddings.only(left: 8), // GLITCH
                ),
              if (showTts && tts.paragraph >= 0)
                "[data-tts-word]": Style(
                  // shiori: TTS word wash, same value as the upstream continuous view
                  backgroundColor: context.shiori.color.accentInk.withValues(
                    alpha: 0.35,
                  ),
                  textDecoration: TextDecoration.underline,
                  textDecorationColor: context.shiori.color.accentInk,
                ),
            },
            extensions: [
              TagExtension(
                tagsToExtend: {"img", "source"},
                builder: (extensionContext) {
                  final element = extensionContext.node as dom.Element;
                  final customWidget = _buildCustomWidgets(
                    element,
                    measureBookGlitch,
                    illustrations,
                    imagePage,
                    measureOnlyGlitch,
                  );
                  if (customWidget != null) {
                    return customWidget;
                  }
                  return novelRemoteImageGlitch(
                        element,
                        headers: imageHeaders,
                        pageHeight: imagePage,
                        measureOnly: measureOnlyGlitch,
                        owner: illustrations,
                        decodeWidth: decodeWidth,
                      ) ??
                      const SizedBox.shrink();
                },
              ),
            ],
            onLinkTap: (url, attributes, element) {
              if (url != null) {
                context.push(
                  "/mangawebview",
                  extra: {'url': url, 'title': url},
                );
              }
            },
          ),
        ),
      ); // GLITCH
    }

    // Only the chunk holding the spoken paragraph follows the word; the rest keep their built Html.
    if (!showTts || measureOnlyGlitch) return html(null);
    return ValueListenableBuilder(
      valueListenable: ttsProgress,
      builder: (_, tts, _) => html(
        htmlData.contains('data-tts-index="${tts.paragraph}"') ? tts : null,
      ),
    );
  }

  Widget? _buildCustomWidgets(
    dom.Element element,
    EpubNovel? book,
    NovelIllustrationsGlitch owner,
    double? pageHeight,
    bool measureOnly,
  ) {
    if (book == null) return null;

    if (element.localName == "img" && element.getSrc != null) {
      final src = element.getSrc!;
      final fileName = src.split("/").last;
      final image = book.images
          .firstWhereOrNull(
            (img) =>
                img.name.endsWith(fileName) ||
                img.name.contains(fileName.replaceAll('%20', ' ')),
          )
          ?.content;

      if (image != null) {
        // A picture in a page view is one page high, as a remote one is, so its height is known before it is decoded.
        if (measureOnly) return SizedBox(height: pageHeight);
        return Container(
          height: pageHeight,
          width: pageHeight == null ? null : double.infinity,
          padding: pageHeight == null
              ? const EdgeInsets.symmetric(vertical: 8.0)
              : null,
          child: widgets.Image(
            errorBuilder: (context, error, stackTrace) => Container(
              padding: const EdgeInsets.all(8),
              color: context.shiori.color.error.background,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Symbols.broken_image_rounded,
                    color: context.shiori.color.error.foreground,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      'Image not loaded: $fileName',
                      style: context.shiori.text.meta.copyWith(
                        color: context.shiori.color.error.foreground,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            fit: BoxFit.contain,
            image: ResizeImage(
              MemoryImage(image),
              width: View.of(context).physicalSize.width.round(),
            ).retainReaderImageGlitch(owner),
          ),
        );
      }
    }

    return null;
  }
}
