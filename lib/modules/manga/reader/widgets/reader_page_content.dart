import 'package:mangayomi/glitch/modules/reader_common/page_curl_glitch.dart'; // GLITCH
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/manga/reader/image_view_paged.dart';
import 'package:mangayomi/modules/manga/reader/image_view_webtoon.dart';
import 'package:mangayomi/modules/manga/reader/subsampling_scale_image_view/subsampling_scale_image_view.dart'
    as ssiv;
import 'package:mangayomi/modules/manga/reader/u_chap_data_preload.dart';
import 'package:mangayomi/modules/manga/reader/widgets/reader_page_states.dart';
import 'package:mangayomi/modules/manga/reader/widgets/image_actions_dialog.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/modules/more/settings/reader/reader_screen.dart';
import 'package:mangayomi/utils/extensions/build_context_extensions.dart';

/// The reader's actual page content: the continuous (webtoon) list, or the
/// paged (single/double-page) PageView, depending on [readerMode] and
/// [pageMode]. Everything else in the reader (app bar, bottom bar, gesture
/// overlay, flash overlay...) is layered on top of this by the caller, which
/// also owns all the mutable state this widget only reads or reports back
/// through callbacks.
class ReaderPageContent extends ConsumerWidget {
  final List<UChapDataPreload> pages;
  final Chapter chapter;
  final ReaderMode readerMode;
  final PageMode pageMode;
  final BackgroundColor backgroundColor;
  final bool isCurrentPageZoomed;
  final ScrollController continuousScrollController;
  final Axis scrollDirection;

  /// The view of the reader engine, with or without the page curl.
  final Widget Function(bool curl) sequence;

  final void Function(UChapDataPreload page, bool failed) onFailedToLoadImage;
  const ReaderPageContent({
    super.key,
    required this.pages,
    required this.chapter,
    required this.readerMode,
    required this.pageMode,
    required this.backgroundColor,
    required this.isCurrentPageZoomed,
    required this.continuousScrollController,
    required this.scrollDirection,
    required this.sequence,
    required this.onFailedToLoadImage,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final curlGlitch = pageCurlOnGlitch(context, ref, readerMode, zoomed: isCurrentPageZoomed); // GLITCH

    if (readerMode.isContinuous) {
      return ImageViewWebtoon(
        scrollController: continuousScrollController,
        scrollDirection: readerMode.isHorizontalContinuous
            ? Axis.horizontal
            : Axis.vertical,
        zoomOutDisabled: ref.watch(webtoonDisableZoomOutStateProvider),
        doubleTapZoomEnabled: ref.watch(
          webtoonDoubleTapZoomEnabledStateProvider,
        ),
        child: sequence(false),
      );
    }

    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(
        end: getBackgroundColor(backgroundColor) ?? context.shiori.color.ink0,
      ),
      duration: ShioriMotion.enter,
      builder: (context, animColor, animChild) {
        return Material(
          color: animColor,
          shadowColor: animColor,
          child: animChild,
        );
      },
      child: sequence(curlGlitch),
    );
  }
}

/// A single page in the (non-double-page) paged PageView: a transition page,
/// or a zoomable [ImageViewPaged] with its own loading/error/retry states.
class ReaderPagedItem extends ConsumerWidget {
  final int index;
  final UChapDataPreload page;
  final Chapter chapter;
  final PageController pageController;
  final ssiv.SubsamplingScaleImageViewController controller;
  final bool isVisible;
  final BackgroundColor backgroundColor;
  final void Function(UChapDataPreload page, bool failed) onFailedToLoadImage;
  final void Function(int index, double width, double height) onWidePage;
  final void Function(int index) onWideSinglePageLoaded;

  const ReaderPagedItem({
    super.key,
    required this.index,
    required this.page,
    required this.chapter,
    required this.pageController,
    required this.controller,
    required this.isVisible,
    required this.backgroundColor,
    required this.onFailedToLoadImage,
    required this.onWidePage,
    required this.onWideSinglePageLoaded,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ImageViewPaged(
      data: page,
      pageController: pageController,
      controller: controller,
      isVisible: isVisible,
      onImageLoaded: (width, height) {
        if (ref.read(splitWidePagesStateProvider) && width > height * 1.2) {
          onWidePage(index, width.toDouble(), height.toDouble());
        }
        if (width > height) {
          onWideSinglePageLoaded(index);
        }
      },
      loadStateChanged: (state) {
        if (state.loadState == ssiv.LoadState.loading) {
          final ImageChunkEvent? loadingProgress = state.loadingProgress;
          final double progress = loadingProgress?.expectedTotalBytes != null
              ? loadingProgress!.cumulativeBytesLoaded /
                    loadingProgress.expectedTotalBytes!
              : 0;
          return Container(
            color:
                getBackgroundColor(backgroundColor) ??
                context.shiori.color.ink0,
            height: context.height(0.8),
            child: ReaderPageLoading(progress: progress),
          );
        }
        if (state.loadState == ssiv.LoadState.completed) {
          onFailedToLoadImage(page, false);
          return null; // Dessine l'image via SubsamplingScaleImageView
        }
        if (state.loadState == ssiv.LoadState.failed) {
          onFailedToLoadImage(page, true);
          return Container(
            color:
                getBackgroundColor(backgroundColor) ??
                context.shiori.color.ink0,
            height: context.height(0.8),
            child: ReaderPageError(
              onRetry: () {
                state.reLoadImage();
                onFailedToLoadImage(page, false);
              },
            ),
          );
        }
        return const SizedBox.shrink();
      },
      onLongPressData: (datas) => ImageActionsDialog.show(
        context: context,
        data: datas,
        manga: chapter.manga.value!,
        chapterName: chapter.name!,
      ),
    );
  }
}
