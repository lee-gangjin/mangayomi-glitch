import 'package:mangayomi/utils/locale_glitch.dart'; // GLITCH
import 'package:mangayomi/modules/novel/tts/novel_tts_background_glitch.dart'; // GLITCH
import 'package:mangayomi/modules/novel/tts/novel_tts_continuation_glitch.dart'; // GLITCH
import 'package:mangayomi/modules/novel/widgets/novel_boundary_theme_glitch.dart'; // GLITCH
import 'package:mangayomi/services/reader/decoded_image_budget.dart'; // GLITCH
import "package:mangayomi/utils/chapter_gaps.dart"; // GLITCH
import "package:mangayomi/modules/reader_common/reader_chapter_turn_glitch.dart"; // GLITCH
import "package:mangayomi/modules/novel/utils/novel_paginator.dart"; // GLITCH
import "package:mangayomi/utils/extensions/manga_extensions.dart"; // GLITCH
import "package:mangayomi/modules/more/download_queue/download_ahead_glitch.dart"; // GLITCH
import 'package:mangayomi/modules/novel/widgets/novel_remote_image_glitch.dart'; // GLITCH
import 'package:mangayomi/services/custom_fonts_glitch.dart'; // GLITCH
import 'package:mangayomi/services/novel_defaults_glitch.dart'; // GLITCH
import 'package:mangayomi/providers/always_show_bars_glitch.dart'; // GLITCH
import 'package:mangayomi/modules/reader_common/page_curl_glitch.dart';
import 'package:mangayomi/providers/page_curl_glitch.dart'; // GLITCH
import 'package:mangayomi/utils/duo_glitch.dart'; // GLITCH
import 'package:mangayomi/modules/reader_common/widgets/reader_app_bar.dart'; // GLITCH
import 'package:mangayomi/modules/reader_common/engine/reader_page_controller.dart';
import 'package:mangayomi/modules/reader_common/engine/reader_remote_progress.dart';
import 'package:mangayomi/modules/reader_common/engine/reader_sequence.dart';
import 'package:mangayomi/modules/reader_common/widgets/reader_interactive_region.dart';

import 'novel_translate_view_glitch.dart'; // GLITCH
import 'widgets/novel_reader_surface_glitch.dart'; // GLITCH
import 'widgets/novel_settings_glitch.dart'; // GLITCH

import 'package:collection/collection.dart'; // GLITCH
import 'package:mangayomi/utils/extensions/dom_extensions.dart'; // GLITCH

import 'widgets/novel_page_text_scale_glitch.dart'; // GLITCH

import 'package:flutter/foundation.dart';

import 'utils/novel_menu_system_ui_glitch.dart'; // GLITCH

import 'package:mangayomi/modules/reader_common/scroll_stop_tap_glitch.dart'; // GLITCH
import 'package:mangayomi/services/reader_keys_glitch.dart'; // GLITCH

import 'novel_chapter_boundary_glitch.dart'; // GLITCH

import 'package:mangayomi/modules/novel/widgets/novel_tap_zones_glitch.dart'; // GLITCH
import 'package:flutter_html/flutter_html.dart'; // GLITCH
import 'package:html/dom.dart' as dom; // GLITCH
import 'package:flutter/widgets.dart' as widgets; // GLITCH

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/modules/reader_common/missing_chapters_warning.dart';
import 'package:mangayomi/modules/reader_common/key_bindings.dart';
import 'package:mangayomi/modules/novel/utils/reading_time.dart';
import 'package:shiori/shiori.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/modules/reader_common/mixins/reader_gestures.dart';
import 'package:mangayomi/modules/reader_common/widgets/auto_scroll_button.dart';
import 'package:mangayomi/modules/reader_common/widgets/reader_bottom_panel.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/modules/novel/novel_reader_controller_provider.dart';
import 'package:mangayomi/modules/novel/mixins/novel_pagination_tts_mixin.dart';
import 'package:mangayomi/modules/novel/tts/novel_tts_service.dart';
import 'package:mangayomi/modules/novel/tts/tts_player_bar.dart';
import 'package:mangayomi/modules/novel/tts/tts_settings_tab.dart';
import 'package:mangayomi/modules/more/settings/appearance/providers/app_font_family.dart';
import 'package:mangayomi/modules/novel/utils/novel_reader_fonts.dart';
import 'package:mangayomi/modules/novel/widgets/novel_bottom_bar.dart';
import 'package:mangayomi/modules/novel/widgets/novel_general_settings_tab.dart';
import 'package:mangayomi/modules/novel/widgets/novel_html_content.dart';
import 'package:mangayomi/modules/novel/widgets/novel_reader_settings_sheet.dart';
import 'package:mangayomi/modules/widgets/custom_draggable_tabbar.dart';
import 'package:mangayomi/modules/widgets/error_state.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/src/rust/api/epub.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/utils/system_ui.dart';
import 'package:mangayomi/utils/utils.dart';
import 'package:mangayomi/services/external_browser.dart';
import 'package:window_manager/window_manager.dart';
import 'package:mangayomi/modules/reader_common/mixins/reader_auto_scroll.dart';
import 'package:mangayomi/modules/reader_common/mixins/reader_session.dart';
part 'novel_sequence.dart'; // GLITCH

class NovelReaderView extends ConsumerStatefulWidget {
  final int chapterId;
  NovelReaderView({super.key, required this.chapterId});
  late final Chapter chapter = chapterRepository.getById(chapterId);
  @override
  ConsumerState<NovelReaderView> createState() => _NovelReaderViewState();
}

class NovelWebView extends ConsumerStatefulWidget {
  const NovelWebView({
    super.key,
    required this.chapter,
    required this.result,
    this.onChapterGlitch,
  }); // GLITCH
  final ValueChanged<Chapter>? onChapterGlitch; // GLITCH

  final Chapter chapter;
  final AsyncValue<(String, EpubNovel?)> result;

  @override
  ConsumerState createState() {
    return _NovelWebViewState();
  }
}

class _NovelWebViewState extends ConsumerState<NovelWebView>
    with
        TickerProviderStateMixin,
        WidgetsBindingObserver,
        ReaderAutoScroll,
        NovelPaginationAndTtsMixin<NovelWebView>,
        ReaderSession<NovelWebView> {
  void _novelReaderTapGlitch([double? offset]) => _novelScrollTapGlitch.run(
    () => offset == null ? _isViewFunction() : _onBtnTapped(offset),
    continuous: _readerMode.isContinuous,
  );

  Future<bool> _novelGoToChapterGlitch(
    bool next, {
    bool fromTts = false,
  }) async {
    if (!fromTts) _sequence.cancelTts(stop: true);
    if (_sequence.restoring && !fromTts) return false;
    if (next
        ? !readerController.hasNextChapter
        : !readerController.hasPreviousChapter) {
      return false;
    }
    final target = next
        ? readerController.getNextChapter()
        : readerController.getPrevChapter();
    if (next &&
        !await confirmSkippingMissingChapters(
          context,
          readerController,
          target,
        )) {
      return false;
    }
    if (!mounted || (fromTts && !_sequence.ttsContinuation.pending)) {
      return false;
    }
    await _sequence.go(target, progress: next ? 0 : 1, fromTts: fromTts);
    return true;
  }
  Widget _buildNovelHtmlWidget({
    required BuildContext context,
    required String htmlData,
    required String? fontFamily,
    required int fontSize,
    required double lineHeight,
    required int padding,
    required TextAlign textAlign,
    required int paragraphSpacing,
    required Color textColor,
    required Color backgroundColor,
    required bool showTts,
    EpubNovel? measureBookGlitch,
    required Chapter sequenceChapterGlitch,
    bool measureOnlyGlitch = false, // GLITCH
    bool scrollFragmentGlitch = false, // GLITCH
  }) {
    final illustrations =
        _sequence.entries[sequenceChapterGlitch.id]!.illustrations;
    final width = _sequence.width;
    final column = _sequence.spread && !_readerMode.isContinuous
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
          ? max(1.0, _sequence.height - 2 * padding - novelImagePageInsetGlitch)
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
          paragraphSpacing,
          textColor,
          backgroundColor,
          tts,
          measureOnlyGlitch,
          scrollFragmentGlitch,
          _readerMode,
          _sequence.height,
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
              : _sequence.height, // GLITCH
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
                margin: Margins.only(bottom: paragraphSpacing.toDouble()),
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

    return !showTts || measureOnlyGlitch
        ? html(null)
        : _spokenParagraph(htmlData, html);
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
  Widget _novelScaffoldGlitch(BuildContext context, Widget body) =>
      NovelReaderInsetGlitch(child: scaffoldWith(context, body));

  Widget _readerSurfaceGlitch(
    BuildContext context,
    PageMode effectivePageMode,
    BackgroundColor backgroundColor,
    bool showProgress,
  ) {
    return ReaderChapterTurnGlitch(
      turn: _goToChapter,
      select: (target) => _sequence.go(
        target,
        progress: target.id == chapter.id
            ? offset
            : double.tryParse(
                    chapterRepository.getById(target.id!).lastPageRead ?? '',
                  ) ??
                  0,
      ),
      child: _withNovelProgressGlitch(
        ReaderKeyboardHandler(
          // GLITCH
          onEscape: () => _goBack(context),
          onFullScreen: () => _setFullScreen(),
          onNextChapter: () => _goToChapter(true),
          onPreviousChapter: () => _goToChapter(false),
          onNextPage: () => _onBtnTapped(100),
          onPreviousPage: () => _onBtnTapped(-100),
          onToggleUI: _isViewFunction,
          onShowShortcuts: () => showReaderShortcuts(
            context,
            zoom: false,
            bindings: ref.read(keyBindingsStateProvider),
          ),
          bindings: ref.watch(keyBindingsStateProvider),
        ).wrapWithKeyboardListener(
          child: NotificationListener<ScrollNotification>(
            onNotification: (notification) {
              if (notification is ScrollStartNotification) {
                if (notification.dragDetails != null) {
                  isUserDragging = true;
                  _sequence.cancelNavigation();
                }
              } else if (notification is ScrollEndNotification) {
                isUserDragging = false;
                _sequence.settled();
              }
              if (notification is UserScrollNotification) {
                if (notification.direction == ScrollDirection.idle) {
                  if (_isView) {
                    _isViewFunction();
                  }
                }
              }
              return true;
            },
            child: ReaderVolumeKeysGlitch(
              // GLITCH
              scroll: _readerMode.isContinuous ? scrollController : null,
              onPage: (forward) => _onBtnTapped(forward ? 100 : -100),
              child: _novelScrollTapGlitch.wrap(
                // GLITCH
                continuous: _readerMode.isContinuous,
                controller: scrollController,
                child: NovelReaderSurfaceGlitch(
                  // GLITCH
                  child: NovelReaderSafeAreaGlitch(
                    // GLITCH
                    top: !DuoGlitch.current, // GLITCH
                    bottom: !duoFoldedGlitch(
                      MediaQuery.sizeOf(context),
                    ), // GLITCH
                    right: readerPageRightSafeGlitch(context), // GLITCH
                    child:
                        (_sequence.ready
                                ? AsyncData(
                                    _sequence.entries[chapter.id]!.content!,
                                  )
                                : widget.result)
                            .when(
                              data: (initialData) {
                                final data =
                                    _sequence.entries[chapter.id]?.content ??
                                    initialData;
                                return Stack(
                                  children: [
                                    Consumer(
                                      builder: (context, ref, _) {
                                        epubBook = data.$2;
                                        currentHtmlContent = data.$1;
                                        chapterMinutes ??= readingMinutes(
                                          data.$1,
                                        ); // GLITCH

                                        final padding = ref.watch(
                                          novelReaderPaddingStateProvider,
                                        );
                                        final lineHeight = ref.watch(
                                          novelReaderLineHeightStateProvider,
                                        );
                                        final textAlign = ref.watch(
                                          novelTextAlignStateProvider,
                                        );
                                        final (paragraphSpacing, _) = ref.watch(
                                          novelDefaultsGlitchProvider.select(
                                            (settings) => (
                                              settings.paragraphSpacing,
                                              settings.skipChapterPage,
                                            ),
                                          ),
                                        );
                                        final customBackgroundColor = ref.watch(
                                          novelReaderThemeStateProvider,
                                        );
                                        final customTextColor = ref.watch(
                                          novelReaderTextColorStateProvider,
                                        );
                                        final fontKey = ref.watch(
                                          novelFontFamilyStateProvider,
                                        );
                                        final fontFamily =
                                            resolveNovelFontFamily(fontKey) ??
                                            CustomFontsGlitch.familyFor(
                                              fontKey,
                                            ) ??
                                            ref.watch(
                                              appFontFamilyProvider.select(
                                                (t) => t.$2,
                                              ),
                                            );
                                        final fontSize = ref.watch(
                                          novelFontSizeStateProvider,
                                        );
                                        final parsedTextColor = parseNovelColor(
                                          customTextColor,
                                          fallback: Colors.white,
                                        );
                                        final parsedBackgroundColor =
                                            parseNovelColor(
                                              customBackgroundColor,
                                              // shiori: the book's own styles, set against whatever page colour the reader chose
                                              fallback: const Color(0xFF292832),
                                            );
                                        final textAlignEnum = getNovelTextAlign(
                                          textAlign,
                                        );

                                        return _sequence.view(
                                          layoutRevision: (
                                            fontSize,
                                            lineHeight,
                                            padding,
                                            fontFamily,
                                            paragraphSpacing,
                                            textAlignEnum,
                                          ),
                                          paged: !_readerMode.isContinuous,
                                          spread:
                                              effectivePageMode ==
                                              PageMode.doublePage,
                                          sheet: (item, child) =>
                                              NovelReaderInsetGlitch(
                                                child: _menu(
                                                  (
                                                    menu,
                                                  ) => NovelReaderBodyGlitch(
                                                    isUiVisible: menu,
                                                    progress: showProgress
                                                        ? _novelProgressBannerGlitch(
                                                            effectivePageMode,
                                                            item,
                                                          )
                                                        : null,
                                                    child: child,
                                                  ),
                                                ),
                                              ),
                                          curl: pageCurlOnGlitch(
                                            context,
                                            ref,
                                            _readerMode,
                                            novel: true,
                                          ),
                                          builder:
                                              (
                                                sourceChapter,
                                                book,
                                                html,
                                                measure,
                                              ) => _buildNovelHtmlWidget(
                                                context: context,
                                                htmlData: html,
                                                fontFamily: fontFamily,
                                                fontSize: fontSize,
                                                lineHeight: lineHeight,
                                                padding: padding,
                                                textAlign: textAlignEnum,
                                                paragraphSpacing:
                                                    paragraphSpacing,
                                                textColor: parsedTextColor,
                                                backgroundColor:
                                                    parsedBackgroundColor,
                                                showTts:
                                                    sourceChapter.id ==
                                                        chapter.id &&
                                                    showTts,
                                                measureOnlyGlitch: measure,
                                                measureBookGlitch: book,
                                                sequenceChapterGlitch:
                                                    sourceChapter,
                                                scrollFragmentGlitch:
                                                    _readerMode.isContinuous,
                                              ),
                                        );
                                      },
                                    ),
                                    Positioned.fill(
                                      child: NovelReaderInsetGlitch(
                                        child: Stack(
                                          children: [
                                            ReaderInteractiveHitTestBlocker(
                                              child: NovelTapZonesGlitch(
                                                // GLITCH
                                                isRTL:
                                                    _readerMode.isRTL, // GLITCH
                                                usePageTapZones: ref.watch(
                                                  novelTapToScrollStateProvider,
                                                ),
                                                isContinuousMode:
                                                    _readerMode.isContinuous,
                                                onPageStep:
                                                    _novelReaderTapGlitch,
                                                onToggleUi: () =>
                                                    _novelReaderTapGlitch(),
                                              ),
                                            ),

                                            _menu((_) => _appBar()),
                                            _menu(
                                              (_) => _bottomBar(
                                                backgroundColor,
                                                effectivePageMode,
                                              ),
                                            ),
                                            _menu(
                                              (menu) => ReaderAutoScrollButton(
                                                isContinuousMode:
                                                    _readerMode.isContinuous,
                                                isUiVisible: menu,
                                                autoScrollPage: _autoScrollPage,
                                                autoScroll: _autoScroll,
                                                onToggle: () {
                                                  _autoScroll.value =
                                                      !_autoScroll.value;
                                                },
                                              ),
                                            ),
                                            if (ttsSupported &&
                                                showTts &&
                                                currentHtmlContent != null)
                                              _menu(
                                                (menu) => Positioned(
                                                  bottom: menu
                                                      ? ReaderBottomPanel.heightAbove(
                                                          context,
                                                        )
                                                      : 0,
                                                  left: 0,
                                                  right: 0,
                                                  child: TtsPlayerBar(
                                                    htmlContent:
                                                        currentHtmlContent!,
                                                    onClose: () {
                                                      if (mounted) {
                                                        setState(
                                                          () => showTts = false,
                                                        );
                                                      }
                                                    },
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                );
                              },
                              loading: () => _novelScaffoldGlitch(
                                context,
                                const ShioriLoading(),
                              ),
                              error: (err, stack) {
                                if (widget.result.isRefreshing ||
                                    widget.result.isReloading) {
                                  return _novelScaffoldGlitch(
                                    context,
                                    const ShioriLoading(),
                                  );
                                }
                                return _novelScaffoldGlitch(
                                  context,
                                  ErrorState(
                                    detail: err.toString(),
                                    onRetry: () => ref.invalidate(
                                      novelChapterContentProviderGlitch(
                                        widget.chapter.id!,
                                      ), // GLITCH
                                    ),
                                  ),
                                );
                              },
                            ),
                  ),
                ),
              ), // GLITCH
            ), // GLITCH
          ),
          focusNode: _keyboardFocusNode,
        ),
      ),
    ); // GLITCH
  }

  void _onBtnTapped(double value) {
    if (!_readerMode.isContinuous) {
      _sequence.turn(value > 0);
      return;
    }
    if (scrollController.hasClients) {
      final currentOffset = scrollController.offset;
      final maxScroll = scrollController.position.maxScrollExtent;

      final newOffset = currentOffset + value;
      scrollController.animateTo(
        min(newOffset, maxScroll),
        duration: ShioriMotion.of(context, ShioriMotion.fast),
        curve: Curves.linear,
      );
    }
  }

  void _isViewFunction() {
    final fullScreenReader = ref.read(fullScreenReaderStateProvider);
    if (mounted) _menuVisible.value = !_isView;
    // GLITCH
    updateNovelMenuSystemUiGlitch(
      fullScreenReader: fullScreenReader,
      menuVisible: _isView,
    );
  }
  @override
  ValueNotifier<bool> get autoScrollEnabled => _autoScroll;
  @override
  ValueNotifier<double> get autoScrollSpeed => _pageOffset;
  @override
  ScrollController get autoScrollController => scrollController;
  @override
  bool get canAutoScroll => _isContinuousMode();

  /// Resolved in [initState], not lazily.
  ///
  /// As a `late` field with an initialiser this was read for the first time
  /// by whatever touched it first, and on a reader closed before its first
  /// build got that far, that was `dispose()`. Riverpod forbids `ref` there:
  /// it needs the BuildContext, and the element is already deactivated. See
  /// issue #949, reported from the novel reader on 0.8.9.
  @override
  late NovelReaderController readerController; // GLITCH
  ProviderSubscription<void>? _sequenceSubscriptionGlitch; // GLITCH
  late final _sequence = _NovelSequence(this, setState); // GLITCH
  late final _remoteProgress = ReaderRemoteProgress(
    ref: ref,
    isMounted: () => mounted,
    chapter: () => chapter,
    current: () => scrolled ? offset : null,
    jump: (at) => _sequence.jump(chapter.id!, at.toDouble()),
    save: (at) => readerController.setChapterOffset(at.toDouble(), 1, true),
  );
  @override
  final scrollController = ScrollController(
    initialScrollOffset: 0,
    keepScrollOffset: true,
  );
  late PageMode _pageMode = readerController.getPageMode();
  late ReaderMode _readerMode = readerController.getReaderMode();
  NovelReaderController? _popHistoryGlitch; // GLITCH
  late final String? _novelInitialProgressGlitch; // GLITCH
  final _novelScrollTapGlitch = ReaderScrollTapIntentGlitch(); // GLITCH

  @override
  bool scrolled = false;
  @override
  double offset = 0;
  @override
  double maxOffset = 0;
  int fontSize = 14;

  @override
  void scrollToTtsParagraph(int index) => _sequence.paragraph(index); // GLITCH

  void onScroll() {
    if (_sequence.initialized) return; // GLITCH
    if (scrollController.hasClients) {
      offset = scrollController.offset;
      maxOffset = scrollController.position.maxScrollExtent;
      rebuildDetail.add(offset);
      if (scrolled) {
        readerController.setChapterOffset(offset, maxOffset, false); // GLITCH
      }
    }
  }

  @override
  void didUpdateWidget(covariant NovelWebView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.chapter.id != widget.chapter.id) return;
    if (oldWidget.result.asData?.value.$1 == widget.result.asData?.value.$1) {
      return;
    }
    if (!_sequence.ttsContinuation.pending) {
      NovelTtsService.instance.stop();
    }
    chapterMinutes = null;
  }

  @override
  void dispose() {
    // GLITCH
    _saveNovelProgressGlitch(disposing: true);
    _menuVisible.dispose();
    _sequence.dispose();
    _remoteProgress.dispose();
    _sequenceSubscriptionGlitch?.close();
    DuoReaderTurnGlitch.detach(this);
    WidgetsBinding.instance.removeObserver(this);
    closeSession();
    scrollController.removeListener(onScroll);
    scrollController.dispose();
    rebuildDetail.close();
    disposeAutoScroll();
    _autoScroll.removeListener(onAutoScrollChanged);
    _autoScroll.value = false;
    _autoScroll.dispose();
    _autoScrollPage.dispose();
    _keyboardFocusNode.dispose();
    disposePaginationAndTts();
    if (novelTtsStartGlitch == _sequence.ttsStart) {
      novelTtsStartGlitch = null;
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // GLITCH
    if (state == AppLifecycleState.resumed) {
      resumeSession();
      _sequence.ttsForeground();
      // Reading aloud keeps its own place.
      if (NovelTtsService.instance.state == TtsState.stopped) {
        unawaited(_remoteProgress.resumed());
      }
      return;
    }
    if (!sessionSuspended) _saveNovelProgressGlitch();
    suspendSession();
    if (state == AppLifecycleState.inactive &&
        ref.read(volumeKeysPagingStateProvider)) {
      NovelTtsService.instance.keepBackgroundSessionGlitch();
    }
  }

  @override
  void turnPage({required bool forward}) => _onBtnTapped(forward ? 100 : -100);

  @override
  late Chapter chapter = widget.chapter;
  @override
  EpubNovel? epubBook;

  @override
  final StreamController<double> rebuildDetail =
      StreamController<double>.broadcast();
  @override
  void initState() {
    super.initState();
    // GLITCH
    DuoReaderTurnGlitch.attach(
      this,
      (forward) => turnPage(forward: forward),
      _isViewFunction,
    );
    _sequenceSubscriptionGlitch = ref.listenManual(
      novelReaderControllerProvider(chapter: chapter),
      (_, _) {},
    ); // GLITCH
    readerController = ref.read(
      novelReaderControllerProvider(chapter: chapter).notifier,
    );
    chapter = readerController.chapter; // GLITCH
    _novelInitialProgressGlitch = chapter.lastPageRead;
    readerController.setHistoryUpdate(); // GLITCH
    WidgetsBinding.instance.addObserver(this);
    openSession();
    _autoScroll.addListener(onAutoScrollChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      scrollController.addListener(onScroll);
      final initFontSize = ref.read(novelFontSizeStateProvider);
      setState(() {
        fontSize = initFontSize;
      });
      if (_autoScroll.value && _isContinuousMode()) {
        startAutoScroll();
      }
    });
    if (!isDesktop && ref.read(fullScreenReaderStateProvider)) {
      hideSystemBarsGlitch(SystemBarsSurfaceGlitch.novel); // GLITCH
    }
    initTtsSubscriptions();
    novelTtsStartGlitch = _sequence.ttsStart;
    novelTtsCompletedGlitch = _sequence.ttsCompleted;
    novelTtsCancelGlitch = _sequence.cancelTts;
  }

  late bool _isBookmarked = readerController.getChapterBookmarked();

  final _menuVisible = ValueNotifier(false);
  bool get _isView => _menuVisible.value;
  final _keyboardFocusNode = FocusNode();

  double get pixelRatio => View.of(context).devicePixelRatio;

  Size get size => View.of(context).physicalSize / pixelRatio;

  Color _backgroundColor(BuildContext context) =>
      readerChromeColorGlitch(context); // GLITCH

  void _setFullScreen({bool? value}) async {
    if (isDesktop) {
      value = await windowManager.isFullScreen();
      setFullScreen(value: !value);
    }
    if (!mounted) return;
    final bool isOn = value ?? ref.read(fullScreenReaderStateProvider);
    ref.read(fullScreenReaderStateProvider.notifier).set(!isOn);
  }

  late final _autoScroll = ValueNotifier(
    readerController.autoScrollValues().$1,
  );
  late final _pageOffset = ValueNotifier(
    readerController.autoScrollValues().$2,
  );
  late final _autoScrollPage = ValueNotifier(_autoScroll.value);

  bool _isContinuousMode() {
    return _readerMode.isContinuous;
  }

  /// Goes to either next or previous chapter
  ///
  /// The [next] parameter determines the navigation direction:
  /// - `true` -> navigate to next chapter
  /// - `false` -> navigate to previous chapter
  ///
  /// If the reader is already at the first or last chapter (depending on
  /// the direction), the method returns without navigating.
  void _goToChapter(bool next) => _novelGoToChapterGlitch(next); // GLITCH

  @override
  Widget build(BuildContext context) {
    // GLITCH
    listenSession();
    final backgroundColor = ref.watch(backgroundColorStateProvider);
    final showProgress = ref.watch(novelShowScrollPercentageStateProvider);
    final doublePageAuto = ref.watch(doublePageAutoStateProvider);
    final effectivePageMode = doublePageAuto
        ? (MediaQuery.orientationOf(context) == Orientation.landscape
              ? PageMode.doublePage
              : PageMode.onePage)
        : _pageMode;

    if (lastReaderMode != _readerMode && !_readerMode.isContinuous) {
      _autoScroll.value = false;
      stopAutoScroll();
    }
    lastReaderMode = _readerMode;

    return _readerSurfaceGlitch(
      context,
      effectivePageMode,
      backgroundColor,
      showProgress,
    );
  }

  Widget scaffoldWith(
    BuildContext context,
    Widget body, {
    bool restoreUi = false,
  }) {
    return Scaffold(
      backgroundColor: Colors.transparent, // GLITCH
      appBar: AppBar(
        title: const Text(''),
        leading: BackButton(
          onPressed: () {
            if (restoreUi) {
              restoreSystemUI();
            }
            Navigator.of(context).pop();
          },
        ),
      ),
      body: NovelBoundaryThemeGlitch(child: body), // GLITCH
    );
  }

  void _goBack(BuildContext context) {
    restoreSystemUI();
    Navigator.pop(context);
  }


  Widget _appBar() {
    return ReaderAppBar(
      chapter: chapter,
      mangaName: readerController.getMangaName(),
      chapterTitle: readerController.getChapterTitle(),
      isVisible: _isView,
      isBookmarked: _isBookmarked,
      backgroundColor: _backgroundColor,
      // In the bottom panel, within reach.
      showChapterList: false,
      onBackPressed: () => Navigator.pop(context),
      onBookmarkPressed: () {
        readerController.setChapterBookmarked();
        setState(() => _isBookmarked = !_isBookmarked);
      },
      onWebViewPressed: (chapter.manga.value!.isLocalArchive ?? false)
          ? null
          : () async {
              final manga = chapter.manga.value!;
              final source = getSource(
                manga.lang!,
                manga.source!,
                manga.sourceId,
                installedOnly: true,
              );
              if (source == null) return;
              final url = chapter.url!.startsWith('/')
                  ? '${source.baseUrl}/${chapter.url!}'
                  : chapter.url!;
              if (Platform.isLinux) {
                // The chosen browser, or the system default: the reader cannot
                // show a page on Linux, so the link leaves the app.
                await ExternalBrowser.open(url);
              } else {
                context.push(
                  '/mangawebview',
                  extra: {
                    'url': url,
                    'sourceId': source.id.toString(),
                    'title': chapter.name!,
                  },
                );
              }
            },
    );
  }

  // GLITCH
  Widget _spokenParagraph(
    String html,
    Widget Function(({int paragraph, int wordStart, int wordEnd})?) buildHtml,
  ) {
    int? paragraph;
    var active = false;
    return ValueListenableBuilder(
      valueListenable: ttsProgress,
      child: buildHtml(null),
      builder: (_, tts, child) {
        if (tts.paragraph != paragraph) {
          paragraph = tts.paragraph;
          active = html.contains('data-tts-index="$paragraph"');
        }
        return active ? buildHtml(tts) : child!;
      },
    );
  }

  Widget _bottomBar(
    BackgroundColor backgroundColor,
    PageMode effectivePageMode,
  ) {
    return NovelBottomBar(
      onProgress: (progress) => _sequence.jump(chapter.id!, progress),
      chapter: chapter,
      readerController: readerController,
      isVisible: _isView,
      backgroundColor: _backgroundColor,
      rebuildStream: rebuildDetail.stream,
      readerMode: _readerMode,
      effectivePageMode: effectivePageMode,
      cachedPagination: () => cachedPagination,
      currentSpreadIndex: () => currentSpreadIndex,
      spreadController: spreadController,
      offset: () => offset,
      maxOffset: () => maxOffset,
      chapterMinutes: () => chapterMinutes,
      ttsSupported: ttsSupported,
      showTts: showTts,
      onFontSizeChanged: (size) => setState(() => fontSize = size),
      onLayoutModeCycled: (mode, pageMode) {
        setState(() {
          _readerMode = mode;
          _pageMode = pageMode;
        });
      },
      onToggleTts: () {
        setState(() {
          showTts = !showTts;
        });
      },
      onOpenSettings: () async {
        bool autoScrollAlreadyFalse = _autoScroll.value == false;
        if (!autoScrollAlreadyFalse) {
          _autoScroll.value = false;
        }
        await customDraggableTabBar(
          tabs: [
            Tab(text: context.l10n.reader),
            Tab(text: context.l10n.general),
            if (ttsSupported) Tab(text: context.l10n.tts),
            Tab(text: context.translationLabelGlitch), // GLITCH
          ],
          children: [
            ReaderSettingsTab(
              readerController: readerController,
              currentReaderMode: _readerMode,
              onReaderModeChanged: (newMode) {
                setState(() {
                  _readerMode = newMode;
                });
              },
              currentPageMode: effectivePageMode,
              onPageModeChanged: (newMode) {
                setState(() {
                  _pageMode = newMode;
                });
              },
            ),
            GeneralSettingsTab(
              autoScrollPage: _autoScrollPage,
              autoScroll: _autoScroll,
              readerController: readerController,
              pageOffset: _pageOffset,
            ),
            if (ttsSupported) const TtsSettingsTab(),
            NovelReaderSettingsGlitch(
              mangaId: chapter.mangaId,
              chapter: chapter,
            ), // GLITCH
          ],
          context: context,
          vsync: this,
        );
        if (!autoScrollAlreadyFalse || _autoScroll.value) {
          if (_autoScrollPage.value && _isContinuousMode()) {
            _autoScroll.value = true;
          }
        }
      },
    );
  }


  // GLITCH
  Widget _menu(Widget Function(bool menu) build) => ValueListenableBuilder(
    valueListenable: _menuVisible,
    builder: (context, menu, _) => build(menu),
  );

  // GLITCH
  Widget _novelProgressBannerGlitch(PageMode mode, [ReaderItem? item]) =>
      Visibility.maintain(
        visible: item == null || item.kind == ReaderItemKind.page,
        child: NovelScrollProgressBanner(
          rebuildStream: rebuildDetail.stream,
          isContinuous: _readerMode.isContinuous,
          cachedPagination: () => item == null
              ? cachedPagination
              : _sequence.entries[item.chapter]?.pages,
          effectivePageMode: mode,
          currentSpreadIndex: () => item?.part ?? currentSpreadIndex,
          offset: () => offset,
          maxOffset: () => maxOffset,
        ),
      );

  Widget _withNovelProgressGlitch(Widget child) => PopScope<void>(
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) return;
      readingStopwatch.stop();
      _saveNovelProgressGlitch(popping: true);
    },
    child: child,
  );

  void _saveNovelProgressGlitch({
    bool popping = false,
    bool disposing = false,
  }) {
    if (scrolled) readerController.setChapterOffset(offset, maxOffset, true);
    final seconds = readingStopwatch.elapsed.inSeconds;
    readingStopwatch.reset();
    final controller = readerController;
    if (disposing && identical(_popHistoryGlitch, controller) && seconds == 0) {
      return;
    }
    final write = controller.setHistoryUpdate(elapsedSeconds: seconds);
    if (popping) {
      _popHistoryGlitch = controller;
      unawaited(
        write.catchError(
          (Object error) =>
              controller.setHistoryUpdate(elapsedSeconds: seconds),
        ),
      );
    } else {
      unawaited(write);
    }
  }
}

// GLITCH
class NovelRetainedHtmlGlitch extends StatefulWidget {
  const NovelRetainedHtmlGlitch({
    super.key,
    required this.revision,
    required this.builder,
  });
  final Object revision;
  final WidgetBuilder builder;
  @override
  State<NovelRetainedHtmlGlitch> createState() => _RetainedState();
}

class _RetainedState extends State<NovelRetainedHtmlGlitch> {
  Object? _revision;
  Widget? _child;
  @override
  Widget build(BuildContext context) {
    final revision = (
      widget.revision,
      Theme.of(context),
      MediaQuery.textScalerOf(context),
      Directionality.of(context),
    );
    if (_revision != revision) {
      _revision = revision;
      _child = widget.builder(context);
    }
    return _child!;
  }
}
