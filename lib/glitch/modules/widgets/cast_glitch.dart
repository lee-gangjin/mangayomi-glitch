import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/glitch/services/upscale/upscale_glitch.dart';

import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:html/parser.dart' as html;
import 'package:media_kit/media_kit.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/services/reader/u_chap_data_preload.dart';
import 'package:mangayomi/services/http/custom_extended_image_provider.dart';
import 'package:mangayomi/glitch/services/cast/cast_foreground_glitch.dart';
import 'package:mangayomi/glitch/services/cast/controller_glitch.dart';
import 'package:mangayomi/glitch/eval/mihon/page_glitch.dart';
import 'package:mangayomi/glitch/services/http/cloudflare_headers_glitch.dart';
import 'package:mangayomi/utils/extensions/others.dart';
import 'package:mangayomi/utils/headers.dart';
import 'package:mangayomi/eval/model/m_bridge.dart';

String _text(BuildContext context, String ko, String en) =>
    context.koGlitch ? ko : en;

class CastTouchpadGlitch extends StatefulWidget {
  const CastTouchpadGlitch({super.key, required this.controller});
  final CastControllerGlitch controller;
  @override
  State<CastTouchpadGlitch> createState() => _CastTouchpadGlitchState();
}

class _CastTouchpadGlitchState extends State<CastTouchpadGlitch> {
  Offset _distance = Offset.zero;
  Axis? _axis;
  CastControllerGlitch get c => widget.controller;

  @override
  void dispose() {
    c.cancelComicDrag();
    super.dispose();
  }

  void _step(int direction) {
    if (c.busy) return;
    unawaited(c.run(() => c.comicStep(direction)));
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final vertical = c.fitWidth || c.content!.webtoon;
      final label = c.content!.webtoon
          ? _text(context, '위아래로 밀어 스크롤', 'Swipe up or down to scroll')
          : vertical
          ? _text(
              context,
              '좌우로 페이지 이동 · 위아래로 스크롤',
              'Swipe sideways for pages, vertically to scroll',
            )
          : _text(
              context,
              '좌우로 밀어 페이지 이동',
              'Swipe left or right to turn pages',
            );
      return Semantics(
        label: label,
        onIncrease: () =>
            c.content!.webtoon ? c.run(() => c.comicScroll(1)) : _step(1),
        onDecrease: () =>
            c.content!.webtoon ? c.run(() => c.comicScroll(-1)) : _step(-1),
        child: GestureDetector(
          key: const ValueKey('cast-touchpad'),
          behavior: HitTestBehavior.opaque,
          dragStartBehavior: DragStartBehavior.down,
          onPanStart: (_) {
            _distance = Offset.zero;
            _axis = null;
          },
          onPanUpdate: (event) {
            if (c.busy) return;
            _distance += event.delta;
            final fresh = _axis == null;
            if (fresh && _distance.distance < 8) return;
            _axis ??= _distance.dx.abs() > _distance.dy.abs()
                ? Axis.horizontal
                : Axis.vertical;
            if (_axis == Axis.vertical && vertical) {
              c.comicDrag(
                -(fresh ? _distance.dy : event.delta.dy) /
                    constraints.maxHeight.clamp(120, double.infinity),
              );
            }
          },
          onPanEnd: (_) {
            if (_axis == Axis.horizontal &&
                !c.content!.webtoon &&
                _distance.dx.abs() >= 40) {
              _step((_distance.dx < 0) != c.content!.rightToLeft ? 1 : -1);
            }
          },
          onPanCancel: c.cancelComicDrag,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(ShioriShape.card),
            ),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      c.content!.webtoon
                          ? Symbols.swipe_vertical_rounded
                          : Symbols.swipe_rounded,
                      size: 40,
                    ),
                    const SizedBox(height: 12),
                    Text(label, textAlign: TextAlign.center),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

class CastButtonGlitch extends ConsumerStatefulWidget {
  const CastButtonGlitch({
    super.key,
    required this.prepare,
    this.comic = false,
    this.color,
    this.owner,
    this.canPrepare,
    this.prepareAutomatic,
  });
  final Future<CastContentGlitch> Function() prepare;
  final bool comic;
  final Color? color;
  final String? owner;
  final bool Function()? canPrepare;
  final Future<CastContentGlitch> Function()? prepareAutomatic;

  @override
  ConsumerState<CastButtonGlitch> createState() => _CastButtonGlitchState();
}

class _CastButtonGlitchState extends ConsumerState<CastButtonGlitch> {
  String? _attempted;

  void _autoLoad(CastControllerGlitch controller) {
    if (!controller.connected) {
      _attempted = null;
      return;
    }
    final owner = widget.owner;
    if (owner == null ||
        _attempted == owner ||
        controller.busy ||
        controller.content?.owner == owner ||
        !(ModalRoute.isCurrentOf(context) ?? true) ||
        widget.canPrepare?.call() == false) {
      return;
    }
    _attempted = owner;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          widget.owner != owner ||
          !controller.connected ||
          !(ModalRoute.isCurrentOf(context) ?? true)) {
        return;
      }
      if (controller.busy) {
        _attempted = null;
        return;
      }
      unawaited(
        controller.run(() async {
          final content = await (widget.prepareAutomatic ?? widget.prepare)();
          if (!mounted ||
              widget.owner != owner ||
              !controller.connected ||
              !(ModalRoute.isCurrentOf(context) ?? true)) {
            return;
          }
          await controller.load(content);
        }),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!castSupportedGlitch) return const SizedBox.shrink();
    final controller = ref.watch(castControllerProviderGlitch);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        _autoLoad(controller);
        return IconButton(
          tooltip: 'Chromecast',
          icon: Icon(
            controller.connected
                ? Symbols.cast_connected_rounded
                : Symbols.cast_rounded,
            color: controller.connected
                ? context.shiori.color.accentInk
                : widget.color,
          ),
          onPressed: () => showDialog<void>(
            context: context,
            builder: (_) => CastPanelGlitch(
              controller: controller,
              prepare: widget.prepare,
              comic: widget.comic,
            ),
          ),
        );
      },
    );
  }
}

class CastMangaButtonGlitch extends ConsumerWidget {
  const CastMangaButtonGlitch({
    super.key,
    required this.owner,
    required this.chapter,
    required this.pages,
    required this.currentPage,
    required this.onPage,
    required this.rightToLeft,
    this.webtoon = false,
    this.previousChapter,
    this.nextChapter,
  });
  final Future<bool> Function()? previousChapter;
  final Future<bool> Function()? nextChapter;
  final Chapter chapter;
  final String owner;
  final List<UChapDataPreload> Function() pages;
  final int Function() currentPage;
  final ValueChanged<int> onPage;
  final bool rightToLeft;
  final bool webtoon;

  @override
  Widget build(BuildContext context, WidgetRef ref) => CastButtonGlitch(
    comic: true,
    owner: owner,
    canPrepare: () =>
        pages().any((p) => p.chapter?.id == chapter.id && p.index != null),
    prepare: () async {
      final seen = <int>{};
      final selected = pages()
          .where(
            (p) =>
                p.chapter?.id == chapter.id &&
                p.index != null &&
                seen.add(p.index!),
          )
          .toList();
      final loaders = <Future<File> Function()>[];
      for (final page in selected) {
        final snapshot = UChapDataPreload(
          page.chapter,
          page.directory,
          page.pageUrl,
          page.isLocale,
          page.archiveImage,
          page.index,
          page.chapterUrlModel,
          page.pageIndex,
          localImagePath: page.localImagePath,
        )..resolvedFilePath = page.resolvedFilePath;
        final manga = chapter.manga.value;
        final provider = page.isLocale != true && page.pageUrl != null
            ? CustomExtendedNetworkImageProvider(
                page.pageUrl!.url,
                cache: true,
                cacheMaxAge: const Duration(days: 7),
                imageCacheFolderName: 'cacheimagemanga',
                showCloudFlareError: false,
                pageResolverGlitch: pageResolverGlitch(page.pageUrl),
                headers: imageHeadersGlitch(
                  manga?.source != null && manga?.lang != null
                      ? ref.read(
                          headersProvider(
                            source: manga!.source!,
                            lang: manga.lang!,
                            sourceId: manga.sourceId,
                          ),
                        )
                      : null,
                  page.pageUrl!.headers,
                ),
              )
            : null;
        loaders.add(() async {
          final path = await snapshot.getLocalFilePath;
          if (path != null && await File(path).exists()) return File(path);
          final file = provider == null
              ? null
              : await loadImageFileGlitch(provider);
          if (file == null) throw StateError('cast_image');
          return file;
        });
      }
      final index = selected.indexWhere((p) => p.index == currentPage());
      if (chapter.mangaId != null) {
        final setting = mangaUpscaleOverrideProviderGlitch(chapter.mangaId!);
        if (!ref.read(setting).hasValue) await ref.read(setting.future);
      }
      if (!ref.read(mangaUpscaleProviderGlitch).hasValue) {
        await ref.read(mangaUpscaleProviderGlitch.future);
      }
      if (!ref.read(extensionMangaUpscaleProviderGlitch).hasValue) {
        await ref.read(extensionMangaUpscaleProviderGlitch.future);
      }
      return CastContentGlitch.comic(
        mangaId: chapter.mangaId,
        splitWidePages: ref.read(splitWidePagesStateProvider),
        splitRightFirst: rightToLeft ^ ref.read(dualPageInvertStateProvider),
        owner: owner,
        title: '${chapter.manga.value?.name ?? ''} · ${chapter.name ?? ''}',
        pages: loaders,
        page: index < 0 ? 0 : index,
        rightToLeft: rightToLeft,
        webtoon: webtoon,
        onPage: (index) => onPage(selected[index].index!),
        previousChapter: previousChapter,
        nextChapter: nextChapter,
      );
    },
  );
}

class CastAnimeButtonGlitch extends StatelessWidget {
  const CastAnimeButtonGlitch({
    super.key,
    required this.owner,
    required this.chapter,
    required this.player,
    required this.onProgress,
    required this.isMounted,
    required this.previousEpisode,
    required this.nextEpisode,
    required this.onEpisode,
  });
  final Chapter Function()? previousEpisode;
  final Chapter Function()? nextEpisode;
  final Future<void> Function(Chapter) onEpisode;
  final Chapter chapter;
  final String owner;
  final Player player;
  final void Function(Duration, Duration) onProgress;
  final bool Function() isMounted;

  Future<CastContentGlitch> _prepare({bool automatic = false}) async {
    if (!isMounted()) throw StateError('cast_cancelled');
    await player.pause();
    if (!isMounted()) throw StateError('cast_cancelled');
    final playlist = player.state.playlist;
    if (playlist.medias.isEmpty) throw StateError('cast_no_video');
    final media = playlist.medias[playlist.index];
    return CastContentGlitch.video(
      owner: owner,
      title: '${chapter.manga.value?.name ?? ''} · ${chapter.name ?? ''}',
      video: media.uri,
      headers: media.httpHeaders ?? {},
      position: automatic
          ? (media.start ?? player.state.position)
          : player.state.position,
      onStarted: () async {
        if (isMounted()) await player.pause();
      },
      onProgress: (position, duration) {
        if (isMounted()) onProgress(position, duration);
      },
      onStopped: (position) async {
        if (isMounted()) await player.seek(position);
      },
      previousChapter: _episode(previousEpisode),
      nextChapter: _episode(nextEpisode),
    );
  }

  Future<bool> Function()? _episode(Chapter Function()? episode) =>
      episode == null
      ? null
      : () async {
          await onEpisode(episode());
          return true;
        };

  @override
  Widget build(BuildContext context) => StreamBuilder<Playlist>(
    stream: player.stream.playlist,
    initialData: player.state.playlist,
    builder: (context, _) => CastButtonGlitch(
      color: Colors.white,
      owner: owner,
      canPrepare: () => player.state.playlist.medias.isNotEmpty,
      prepare: () async => _prepare(),
      prepareAutomatic: () async => _prepare(automatic: true),
    ),
  );
}

class CastPreviewSurfaceGlitch extends ConsumerWidget {
  const CastPreviewSurfaceGlitch({
    super.key,
    required this.manga,
    required this.child,
  });
  final Manga manga;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (castSupportedGlitch && (ModalRoute.isCurrentOf(context) ?? true)) {
      final controller = ref.read(castControllerProviderGlitch);
      final title = (manga.name ?? '').characters.take(512).toString();
      final description = _plainDescription(manga.description ?? '');
      final cover = manga.customCoverFromTracker ?? manga.imageUrl ?? '';
      final headers = manga.source != null && manga.lang != null
          ? ref.read(
              headersProvider(
                source: manga.source!,
                lang: manga.lang!,
                sourceId: manga.sourceId,
              ),
            )
          : <String, String>{};
      final preview = CastPreviewGlitch(
        key: '${manga.id}/$title/$description/$cover',
        title: title,
        description: description,
        cover: cover,
        headers: headers,
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted || !(ModalRoute.isCurrentOf(context) ?? true)) {
          return;
        }
        unawaited(controller.preview(preview).catchError((Object _) {}));
      });
    }
    return child;
  }
}

String _plainSource = '';
String _plainText = '';
String _plainDescription(String source) {
  if (source != _plainSource) {
    _plainSource = source;
    _plainText = (html.parseFragment(source).text ?? '').characters
        .take(4000)
        .toString();
  }
  return _plainText;
}

class CastSettingsTileGlitch extends ConsumerWidget {
  const CastSettingsTileGlitch({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!castSupportedGlitch) return const SizedBox.shrink();
    return ListTile(
      leading: const Icon(Symbols.cast_rounded),
      title: const Text('Chromecast'),
      onTap: () => showDialog<void>(
        context: context,
        builder: (_) =>
            CastPanelGlitch(controller: ref.read(castControllerProviderGlitch)),
      ),
    );
  }
}

extension CastSurfaceExtensionGlitch on Widget {
  Widget castSurfaceGlitch(String owner) =>
      CastSurfaceGlitch(owner: owner, child: this);
  Widget castPreviewGlitch(Manga manga) =>
      CastPreviewSurfaceGlitch(manga: manga, child: this);
}

class CastSurfaceGlitch extends ConsumerWidget {
  const CastSurfaceGlitch({
    super.key,
    required this.owner,
    required this.child,
  });
  final String owner;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.watch(castControllerProviderGlitch);
    return ListenableBuilder(
      listenable: controller,
      child: child,
      builder: (context, child) {
        final active = controller.content?.owner == owner;
        return Stack(
          fit: StackFit.expand,
          children: [
            ExcludeFocus(
              excluding: active,
              child: TickerMode(
                enabled: !active,
                child: Offstage(offstage: active, child: child),
              ),
            ),
            if (active)
              CastPanelGlitch(
                key: ValueKey(owner),
                controller: controller,
                inline: true,
              ),
          ],
        );
      },
    );
  }
}

class CastVideoSurfaceGlitch extends ConsumerStatefulWidget {
  const CastVideoSurfaceGlitch({
    super.key,
    required this.owner,
    required this.player,
    required this.child,
  });
  final String owner;
  final Player player;
  final Widget child;

  @override
  ConsumerState<CastVideoSurfaceGlitch> createState() =>
      _CastVideoSurfaceGlitchState();
}

class _CastVideoSurfaceGlitchState
    extends ConsumerState<CastVideoSurfaceGlitch> {
  StreamSubscription<bool>? _playing;

  @override
  void initState() {
    super.initState();
    final controller = ref.read(castControllerProviderGlitch);
    _playing = widget.player.stream.playing.listen((playing) {
      if (playing && controller.ownsVideo(widget.owner)) {
        unawaited(widget.player.pause().catchError((Object _) {}));
      }
    });
  }

  @override
  void dispose() {
    unawaited(_playing?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      CastSurfaceGlitch(owner: widget.owner, child: widget.child);
}

class CastPanelGlitch extends StatefulWidget {
  const CastPanelGlitch({
    super.key,
    required this.controller,
    this.prepare,
    this.comic = false,
    this.inline = false,
  });
  final CastControllerGlitch controller;
  final Future<CastContentGlitch> Function()? prepare;
  final bool comic;
  final bool inline;
  @override
  State<CastPanelGlitch> createState() => _CastPanelGlitchState();
}

class _CastPanelGlitchState extends State<CastPanelGlitch> {
  CastControllerGlitch get c => widget.controller;
  bool _requested = false;
  double? _pageDrag;
  double? _seekDrag;
  double? _widthDrag;
  bool get _missingReceiver => widget.comic && !castCustomReceiverGlitch;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.inline || _missingReceiver || c.connected) return;
      unawaited(
        c.run(() async {
          await c.discover();
          if (!mounted) await c.stopDiscovery();
        }),
      );
    });
    unawaited(c.loadRemotePreferences());
  }

  @override
  void dispose() {
    if (widget.inline) c.cancelComicDrag();
    if (!widget.inline) unawaited(c.stopDiscovery());
    if (_requested && c.busy && !c.loaded) {
      unawaited(c.disconnect().catchError((Object _) {}));
    }
    super.dispose();
  }

  Future<void> _load([CastContentGlitch? prepared]) async {
    if (widget.prepare == null || !mounted) return;
    final content = prepared ?? await widget.prepare!();
    if (!mounted) return;
    _requested = true;
    final controller = c;
    final failureText = _text(
      context,
      '전송하지 못했습니다. 다시 시도하세요.',
      'Could not cast. Try again.',
    );
    var handedOff = false;
    void handOff() {
      if (!mounted || handedOff || !identical(controller.content, content)) {
        return;
      }
      if (ModalRoute.of(context)?.isCurrent != true) return;
      handedOff = true;
      _requested = false;
      Navigator.pop(context);
    }

    controller.addListener(handOff);
    try {
      await controller.load(content);
      if (!mounted && !handedOff && !controller.loaded) {
        await controller.disconnect();
      }
    } catch (_) {
      if (handedOff) botToast(failureText, second: 5);
      rethrow;
    } finally {
      controller.removeListener(handOff);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: c,
    builder: (context, _) => widget.inline
        ? _remote(context)
        : Dialog(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440, maxHeight: 620),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        const Icon(Symbols.cast_rounded),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Chromecast',
                            style: context.shiori.text.section,
                          ),
                        ),
                        IconButton(
                          tooltip: _text(context, '닫기', 'Close'),
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(Symbols.close_rounded),
                        ),
                      ],
                    ),
                    SizedBox(
                      height: 4,
                      child: c.busy ? const ShioriProgressBar(height: 2) : null,
                    ),
                    const SizedBox(height: 12),
                    Flexible(
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_missingReceiver)
                              Text(
                                _text(
                                  context,
                                  '만화 전송에는 전용 Cast 수신기 설정이 필요합니다.',
                                  'Manga casting requires a custom Cast receiver.',
                                ),
                              )
                            else if (!c.connected) ...[
                              for (final device in c.devices)
                                ListTile(
                                  leading: const Icon(Symbols.tv_rounded),
                                  title: Text(device.friendlyName),
                                  onTap: c.busy
                                      ? null
                                      : () {
                                          _requested = true;
                                          c.run(() async {
                                            final prepared = await widget
                                                .prepare
                                                ?.call();
                                            if (!mounted) return;
                                            await c.connect(device);
                                            if (!mounted) {
                                              await c.disconnect();
                                              return;
                                            }
                                            await _load(prepared);
                                          });
                                        },
                                ),
                              if (c.devices.isEmpty && !c.busy)
                                Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: Text(
                                    _text(
                                      context,
                                      '기기를 찾지 못했습니다.',
                                      'No devices found.',
                                    ),
                                  ),
                                ),
                              TextButton.icon(
                                onPressed: c.busy
                                    ? null
                                    : () => c.run(c.discover),
                                icon: const Icon(Symbols.refresh_rounded),
                                label: Text(
                                  _text(context, '다시 찾기', 'Search again'),
                                ),
                              ),
                            ] else ...[
                              Text(
                                c.deviceName ?? '',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              if (c.content?.isComic == false)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 12,
                                  ),
                                  child: Text(
                                    c.content!.title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              if (widget.prepare != null && !_missingReceiver)
                                TextButton.icon(
                                  onPressed: c.busy ? null : () => c.run(_load),
                                  icon: const Icon(Symbols.cast_rounded),
                                  label: Text(
                                    _text(
                                      context,
                                      '현재 내용 전송',
                                      'Cast current content',
                                    ),
                                  ),
                                ),
                              TextButton(
                                onPressed: c.busy
                                    ? null
                                    : () => c.run(c.disconnect),
                                child: Text(
                                  _text(context, '전송 종료', 'Stop casting'),
                                ),
                              ),
                            ],
                            if (c.error != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 12),
                                child: Text(
                                  _error(context),
                                  style: TextStyle(
                                    color:
                                        context.shiori.color.error.foreground,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
  );

  bool get _controlsBlocked => c.busy || !c.loaded;

  Widget _remote(BuildContext context) {
    if (c.content == null) return const SizedBox.shrink();
    return Material(
      child: SafeArea(
        child: Column(
          children: [
            Row(
              children: [
                const BackButton(),
                const Icon(Symbols.cast_connected_rounded, size: 20),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    c.deviceName ?? 'Chromecast',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                if (c.content?.isComic == true)
                  Consumer(
                    builder: (context, ref, _) {
                      final mangaId = c.content?.mangaId;
                      final setting = ref.watch(
                        effectiveMangaUpscaleProviderGlitch(mangaId),
                      );
                      return IconButton(
                        tooltip: _text(context, '업스케일', 'Upscale'),
                        icon: const Icon(Symbols.auto_awesome_rounded),
                        onPressed: _controlsBlocked || !setting.hasValue
                            ? null
                            : () async {
                                final mode =
                                    await showShioriChoice<
                                      MangaUpscaleModeGlitch
                                    >(
                                      context,
                                      title: _text(
                                        context,
                                        '만화 업스케일',
                                        'Manga upscale',
                                      ),
                                      selected: setting.asData?.value,
                                      options: [
                                        for (final option in ref.watch(
                                          availableMangaUpscaleModesProviderGlitch,
                                        ))
                                          ShioriChoice(
                                            option,
                                            option.title(context.koGlitch),
                                          ),
                                      ],
                                    );
                                if (mode == null ||
                                    !context.mounted ||
                                    c.busy ||
                                    c.content?.mangaId != mangaId) {
                                  return;
                                }
                                await c.run(() async {
                                  if (mangaId == null) {
                                    await ref
                                        .read(
                                          mangaUpscaleProviderGlitch.notifier,
                                        )
                                        .set(mode);
                                  } else {
                                    await ref
                                        .read(
                                          mangaUpscaleOverrideProviderGlitch(
                                            mangaId,
                                          ).notifier,
                                        )
                                        .set(mode);
                                  }
                                  await c.reloadComicUpscale();
                                });
                              },
                      );
                    },
                  ),
                const SizedBox(width: 16),
              ],
            ),
            SizedBox(
              height: 4,
              child: _controlsBlocked
                  ? const ShioriProgressBar(height: 2)
                  : null,
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  if (c.content!.isComic) {
                    return _comicRemote(context, constraints);
                  }
                  final wide =
                      constraints.maxWidth >= 600 &&
                      constraints.maxWidth > constraints.maxHeight;
                  final primary = Column(
                    mainAxisSize: MainAxisSize.min,
                    children: _videoControls(context),
                  );
                  final secondary = Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ..._videoOptions(context),
                      ..._chapterButtons(context),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: _controlsBlocked
                            ? null
                            : () => c.run(c.disconnect),
                        icon: const Icon(Symbols.cast_connected_rounded),
                        label: Text(_text(context, '전송 종료', 'Stop casting')),
                      ),
                      if (c.error != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Text(
                            _error(context),
                            style: TextStyle(
                              color: context.shiori.color.error.foreground,
                            ),
                          ),
                        ),
                    ],
                  );
                  return SingleChildScrollView(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: constraints.maxHeight,
                      ),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: wide ? 960 : 560,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: wide
                                ? Row(
                                    children: [
                                      Expanded(flex: 3, child: primary),
                                      const SizedBox(width: 24),
                                      Expanded(flex: 2, child: secondary),
                                    ],
                                  )
                                : Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      primary,
                                      const SizedBox(height: 24),
                                      secondary,
                                    ],
                                  ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _remoteButton(IconData icon, String label, VoidCallback? onPressed) =>
      Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Tooltip(
            message: label,
            child: FilledButton.tonal(
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 120),
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 16,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(ShioriShape.card),
                ),
              ),
              onPressed: onPressed,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 48),
                  const SizedBox(height: 8),
                  Text(label, textAlign: TextAlign.center),
                ],
              ),
            ),
          ),
        ),
      );

  Widget _chapterButton(BuildContext context, bool next) {
    final comic = c.content!.isComic;
    final go = next ? c.content!.nextChapter : c.content!.previousChapter;
    final forward = next ^ (comic && c.content!.rightToLeft);
    return Expanded(
      child: TextButton.icon(
        onPressed: _controlsBlocked || go == null ? null : () => c.run(go),
        iconAlignment: forward ? IconAlignment.end : IconAlignment.start,
        icon: Icon(
          forward ? Symbols.skip_next_rounded : Symbols.skip_previous_rounded,
        ),
        label: Text(
          next
              ? _text(
                  context,
                  comic ? '다음 회차' : '다음 화',
                  comic ? 'Next chapter' : 'Next episode',
                )
              : _text(
                  context,
                  comic ? '이전 회차' : '이전 화',
                  comic ? 'Previous chapter' : 'Previous episode',
                ),
        ),
      ),
    );
  }

  List<Widget> _chapterButtons(BuildContext context) => [
    if (c.content!.previousChapter != null || c.content!.nextChapter != null)
      Row(
        textDirection: c.content!.isComic && c.content!.rightToLeft
            ? TextDirection.rtl
            : TextDirection.ltr,
        children: [
          _chapterButton(context, false),
          _chapterButton(context, true),
        ],
      ),
  ];

  Widget _comicRemote(BuildContext context, BoxConstraints constraints) {
    final touchpad = c.touchpad && c.touchpadSupported;
    final options = _comicOptions(context);
    final hasPages = c.content!.pages.length > 1;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 960),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Column(
            children: [
              Expanded(
                child: touchpad
                    ? CastTouchpadGlitch(controller: c)
                    : Center(
                        child: SingleChildScrollView(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: _comicControls(context),
                          ),
                        ),
                      ),
              ),
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: (constraints.maxHeight - 152).clamp(80, 300),
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${c.page + 1} / ${c.content!.pages.length}',
                              textAlign: TextAlign.center,
                            ),
                          ),
                          Expanded(
                            flex: 4,
                            child: Column(
                              children: hasPages ? [options.first] : const [],
                            ),
                          ),
                        ],
                      ),
                      ...options.skip(hasPages ? 1 : 0),
                      ..._chapterButtons(context),
                      Row(
                        children: [
                          Switch(
                            value: touchpad,
                            onChanged: _controlsBlocked || !c.touchpadSupported
                                ? null
                                : (value) => c.run(() => c.setTouchpad(value)),
                          ),
                          Expanded(
                            child: Text(_text(context, '터치패드', 'Touchpad')),
                          ),
                          TextButton(
                            onPressed: _controlsBlocked
                                ? null
                                : () => c.run(c.disconnect),
                            child: Text(
                              _text(context, '전송 종료', 'Stop casting'),
                            ),
                          ),
                        ],
                      ),
                      if (c.error != null)
                        Text(
                          _error(context),
                          style: TextStyle(
                            color: context.shiori.color.error.foreground,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _error(BuildContext context) => switch (c.error) {
    'cast_relay' => _text(
      context,
      'TV에 전송할 이 기기의 네트워크 주소를 찾지 못했습니다.',
      'Could not find this device’s network address for casting.',
    ),
    'cast_network' => _text(
      context,
      'TV에 연결하지 못했습니다. 네트워크와 방화벽 설정을 확인하세요.',
      'Could not reach the TV. Check the network and firewall settings.',
    ),
    'cast_tls' => _text(
      context,
      'TV와 보안 연결을 설정하지 못했습니다.',
      'Could not establish a secure connection to the TV.',
    ),
    'cast_status' => _text(
      context,
      'TV의 연결 응답을 받지 못했습니다. 다시 시도하세요.',
      'The TV did not respond to the connection request. Try again.',
    ),
    'cast_launch' => _text(
      context,
      'TV에서 Cast 수신기 앱을 실행하지 못했습니다.',
      'Could not launch the Cast receiver app on the TV.',
    ),
    'receiver' => _text(
      context,
      '전용 수신기 설정이 필요합니다.',
      'A custom receiver is required.',
    ),
    'wifi' => _text(
      context,
      '휴대폰과 TV를 같은 Wi-Fi에 연결하세요.',
      'Connect your phone and TV to the same Wi-Fi.',
    ),
    'format' => _text(
      context,
      '이 스트림 형식은 중계 전송을 지원하지 않습니다.',
      'This stream format cannot be relayed.',
    ),
    'image' => _text(
      context,
      'TV에서 이미지를 불러오지 못했습니다.',
      'The TV could not load the image.',
    ),
    'playback' => _text(
      context,
      'TV에서 영상을 재생하지 못했습니다. 형식과 연결을 확인하세요.',
      'The TV could not play this video. Check its format and connection.',
    ),
    _ => _text(
      context,
      'Cast 연결을 완료하지 못했습니다. 기기와 네트워크를 확인하고 다시 시도하세요.',
      'Could not complete the Cast connection. Check the device and network, then retry.',
    ),
  };

  List<Widget> _comicControls(BuildContext context) => [
    if (c.content!.webtoon)
      Row(
        children: [
          _remoteButton(
            Symbols.arrow_upward_rounded,
            _text(context, '위로', 'Scroll up'),
            _controlsBlocked ? null : () => c.run(() => c.comicScroll(-1)),
          ),
          _remoteButton(
            Symbols.arrow_downward_rounded,
            _text(context, '아래로', 'Scroll down'),
            _controlsBlocked ? null : () => c.run(() => c.comicScroll(1)),
          ),
        ],
      )
    else
      Row(
        textDirection: c.content!.rightToLeft
            ? TextDirection.rtl
            : TextDirection.ltr,
        children: [
          _remoteButton(
            c.content!.rightToLeft
                ? Symbols.navigate_next_rounded
                : Symbols.navigate_before_rounded,
            _text(context, '이전 페이지', 'Previous page'),
            _controlsBlocked ||
                    !c.comicHasPrevious && c.content!.previousChapter == null
                ? null
                : () => c.run(() => c.comicStep(-1)),
          ),
          _remoteButton(
            c.content!.rightToLeft
                ? Symbols.navigate_before_rounded
                : Symbols.navigate_next_rounded,
            _text(context, '다음 페이지', 'Next page'),
            _controlsBlocked ||
                    !c.comicHasNext && c.content!.nextChapter == null
                ? null
                : () => c.run(() => c.comicStep(1)),
          ),
        ],
      ),
  ];

  List<Widget> _comicOptions(BuildContext context) => [
    if (c.content!.pages.length > 1)
      Slider(
        value: (_pageDrag ?? c.page.toDouble()).clamp(
          0,
          (c.content!.pages.length - 1).toDouble(),
        ),
        min: 0,
        max: (c.content!.pages.length - 1).toDouble(),
        divisions: c.content!.pages.length - 1,
        label: '${(_pageDrag ?? c.page.toDouble()).round() + 1}',
        onChanged: _controlsBlocked
            ? null
            : (value) => setState(() => _pageDrag = value),
        onChangeEnd: (value) async {
          await c.run(() => c.comicPage(value.round()));
          if (mounted) setState(() => _pageDrag = null);
        },
      ),
    if (c.content!.webtoon) ...[
      Text(
        '${_text(context, '보기 너비', 'Reading width')} ${(_widthDrag ?? c.comicWidth).round()}%',
      ),
      Slider(
        value: _widthDrag ?? c.comicWidth,
        min: 35,
        max: 100,
        divisions: 13,
        label: '${(_widthDrag ?? c.comicWidth).round()}%',
        onChanged: _controlsBlocked
            ? null
            : (value) => setState(() => _widthDrag = value),
        onChangeEnd: (value) async {
          await c.run(() => c.setComicWidth(value));
          if (mounted) setState(() => _widthDrag = null);
        },
      ),
    ] else
      TextButton(
        onPressed: _controlsBlocked ? null : () => c.run(c.comicFit),
        child: Text(
          c.fitWidth
              ? _text(context, '페이지 맞춤', 'Fit page')
              : _text(context, '너비 맞춤', 'Fit width'),
        ),
      ),
    if (c.fitWidth && !c.content!.webtoon)
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          IconButton(
            tooltip: _text(context, '위로', 'Scroll up'),
            onPressed: () => c.run(() => c.comicScroll(-1)),
            icon: const Icon(Symbols.arrow_upward_rounded),
          ),
          IconButton(
            tooltip: _text(context, '아래로', 'Scroll down'),
            onPressed: () => c.run(() => c.comicScroll(1)),
            icon: const Icon(Symbols.arrow_downward_rounded),
          ),
        ],
      ),
  ];

  List<Widget> _videoControls(BuildContext context) => [
    Text(
      c.content!.title,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.titleMedium,
    ),
    const SizedBox(height: 12),
    Text('${_time(c.position)} / ${_time(c.duration)}'),
    if (c.videoRoute != null)
      Text(
        castRouteLabelGlitch(c.videoRoute!, context.koGlitch),
        style: Theme.of(context).textTheme.bodySmall,
      ),
    const SizedBox(height: 20),
    Row(
      children: [
        _remoteButton(
          Symbols.replay_10_rounded,
          _text(context, '10초 뒤로', 'Back 10 seconds'),
          _controlsBlocked
              ? null
              : () => c.run(
                  () => c.seek(c.position - const Duration(seconds: 10)),
                ),
        ),
        _remoteButton(
          c.playing ? Symbols.pause_rounded : Symbols.play_arrow_rounded,
          _text(
            context,
            c.playing ? '일시정지' : '재생',
            c.playing ? 'Pause' : 'Play',
          ),
          _controlsBlocked ? null : () => c.run(c.playPause),
        ),
        _remoteButton(
          Symbols.forward_10_rounded,
          _text(context, '10초 앞으로', 'Forward 10 seconds'),
          _controlsBlocked
              ? null
              : () => c.run(
                  () => c.seek(c.position + const Duration(seconds: 10)),
                ),
        ),
      ],
    ),
  ];

  List<Widget> _videoOptions(BuildContext context) => [
    if (c.duration > Duration.zero)
      Slider(
        value: (_seekDrag ?? c.position.inMilliseconds.toDouble()).clamp(
          0,
          c.duration.inMilliseconds.toDouble(),
        ),
        min: 0,
        max: c.duration.inMilliseconds.toDouble(),
        onChanged: _controlsBlocked
            ? null
            : (value) => setState(() => _seekDrag = value),
        onChangeEnd: (value) async {
          await c.run(() => c.seek(Duration(milliseconds: value.round())));
          if (mounted) setState(() => _seekDrag = null);
        },
      ),
    Row(
      children: [
        const Icon(Symbols.volume_up_rounded),
        Expanded(
          child: Slider(
            value: c.volume,
            onChanged: _controlsBlocked ? null : c.setVolume,
          ),
        ),
      ],
    ),
  ];

  String _time(Duration value) =>
      '${value.inMinutes}:${(value.inSeconds % 60).toString().padLeft(2, '0')}';
}
