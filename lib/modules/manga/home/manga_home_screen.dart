import 'package:flutter_riverpod/misc.dart' show AsyncProviderListenable; // GLITCH
import 'package:mangayomi/utils/error_toast.dart'; // GLITCH
import 'package:mangayomi/services/isolate_service.dart'; // GLITCH
import 'package:mangayomi/utils/headers.dart'; // GLITCH
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/eval/model/filter.dart';
import 'package:mangayomi/modules/widgets/error_state.dart';
import 'package:mangayomi/modules/browse/widgets/source_code_error_banner.dart';
import 'package:mangayomi/modules/more/settings/browse/providers/browse_state_provider.dart';
import 'package:shiori/shiori.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/eval/model/m_pages.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/modules/library/providers/library_state_provider.dart';
import 'package:mangayomi/modules/manga/home/providers/state_provider.dart';
import 'package:mangayomi/modules/manga/home/widget/filter_widget.dart';
import 'package:mangayomi/modules/widgets/listview_widget.dart';
import 'package:mangayomi/modules/widgets/progress_center.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/services/get_filter_list.dart';
import 'package:mangayomi/services/get_latest_updates.dart';
import 'package:mangayomi/services/get_popular.dart';
import 'package:mangayomi/services/get_source_baseurl.dart';
import 'package:mangayomi/services/search.dart';
import 'package:mangayomi/services/supports_latest.dart';
import 'package:mangayomi/utils/extensions/build_context_extensions.dart';
import 'package:mangayomi/modules/library/widgets/search_text_form_field.dart';
import 'package:mangayomi/modules/manga/home/widget/manga_home_image_card.dart';
import 'package:mangayomi/modules/manga/home/widget/mangas_card_selector.dart';
import 'package:mangayomi/modules/manga/home/widget/saved_searches_sheet.dart';
import 'package:mangayomi/modules/widgets/cover_grid_skeleton.dart';
import 'package:mangayomi/modules/widgets/gridview_widget.dart';
import 'package:mangayomi/utils/item_type_localization.dart';
import 'package:marquee/marquee.dart';
import 'package:super_sliver_list/super_sliver_list.dart';
import 'package:mangayomi/modules/widgets/tv_menu.dart';
import 'package:mangayomi/utils/platform_utils.dart';


class MangaHomeScreen extends ConsumerStatefulWidget {
  final Source source;
  final bool isSearch;
  final bool isLatest;
  final String query;
  final List<dynamic>? initialFiltersGlitch; // GLITCH

  /// A genre to browse: picked in the source's filters when it has that one,
  /// searched for as text otherwise.
  final String? genre;
  const MangaHomeScreen({
    required this.source,
    this.query = "",
    this.isSearch = false,
    this.isLatest = false,
    this.genre,
    this.initialFiltersGlitch, // GLITCH
    super.key,
  });

  @override
  ConsumerState<MangaHomeScreen> createState() => _MangaHomeScreenState();
}

class TypeMangaSelector {
  final IconData icon;
  final String title;
  TypeMangaSelector(this.icon, this.title);
}

class _MangaHomeScreenState extends ConsumerState<MangaHomeScreen> { // GLITCH
  bool _isLoading = false;
  final ScrollController _scrollController = ScrollController();
  int _page = 1;
  bool _hasNextPage = true;
  late int _selectedIndex = widget.isLatest
      ? 1
      : widget.isSearch
      ? 2
      : 0;
  late Source source = widget.source;
  late bool isLocal = source.name == "local" && source.lang == "";
  List<dynamic> filters = []; // GLITCH
  final List<MManga> _mangaList = [];
  late StreamSubscription<List<Manga>> _mangaStreamSub;
  Map<String, Manga> _libraryIndex = {};
  List<TypeMangaSelector> _types(BuildContext context) {
    final l10n = l10nLocalizations(context)!;
    return [
      TypeMangaSelector(Symbols.local_fire_department_rounded, l10n.popular),
      TypeMangaSelector(Symbols.new_releases_rounded, l10n.latest),
      TypeMangaSelector(Symbols.filter_list_rounded, l10n.filter),
    ];
  }

  // GLITCH
  AsyncProviderListenable<MPages?> _listing(int page) {
    if (usesFiltersGlitch) {
      return searchProvider(
        source: source,
        cancellation: listingCancellationGlitch,
        query: _query,
        page: page,
        filterList: filters,
      );
    }
    return _selectedIndex == 1
        ? getLatestUpdatesProvider(
            source: source,
            cancellation: listingCancellationGlitch,
            page: page,
          )
        : getPopularProvider(
            source: source,
            cancellation: listingCancellationGlitch,
            page: page,
          );
  }

  Future<void> _loadMore() async {
    if (_isLoading || !_hasNextPage || _getManga.isLoading) return;
    final cancellation = listingCancellationGlitch;
    final key = listingKeyGlitch;
    bool current() =>
        mounted &&
        identical(cancellation, listingCancellationGlitch) &&
        key == listingKeyGlitch;
    setState(() => _isLoading = true);
    try {
      final next = await ref.read(_listing(_page + 1).future);
      if (!current()) return;
      _hasNextPage = next != null && next.list.isNotEmpty && next.hasNextPage;
      if (next != null && next.list.isNotEmpty) {
        _page++;
        _mangaList.addAll(next.list);
      }
    } catch (error) {
      if (current() && error is! GlitchRequestCancelled) {
        toastError(error, source: 'browse list');
      }
    } finally {
      if (current()) setState(() => _isLoading = false);
    }
  }

  @override
  void initState() {
    super.initState();
    // GLITCH
    _isFiltering = widget.genre != null || widget.initialFiltersGlitch != null;
    if (widget.isSearch || _isFiltering) _selectedIndex = 2;
    unawaited(prepareMetadataGlitch());
    _scrollController.addListener(_onScroll);
    _mangaStreamSub = mangaRepository
        .watchBySourceAndLang(source.name, source.lang)
        .listen((mangas) {
          if (mounted) {
            setState(() {
              _libraryIndex = {};
              for (final m in mangas.where(
                (e) => e.sourceId == null || e.sourceId == source.id,
              )) {
                if (m.name == null) continue;
                final existing = _libraryIndex[m.name!];
                // Prefer the record with the lower id (first inserted = real entry).
                // Guards against pre-existing duplicate records in the DB.
                if (existing == null || m.id! < existing.id!) {
                  _libraryIndex[m.name!] = m;
                }
              }
            });
          }
        });
  }

  @override
  void dispose() {
    _mangaStreamSub.cancel();
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _textEditingController.dispose();
    _searchFieldFocus.dispose();
    _postSearchFocus.dispose();
    listingCancellationGlitch.cancel(); // GLITCH
    _metadataCancellation?.cancel();
    super.dispose();
  }

  /// How far from the end the next page starts loading, so it is there by
  /// the time the reader reaches it. Waiting for the exact end made a fling
  /// stop short of it and left the reader on a "Load more" button.
  static const _prefetchDistance = 600.0;

  void _onScroll() {
    final position = _scrollController.position;
    if (_mangaList.isNotEmpty && // GLITCH
        position.pixels >= position.maxScrollExtent - _prefetchDistance) {
      unawaited(_loadMore());
    }
  }

  Future<void> _promptSaveSearch() async {
    await showSaveSearchPrompt(
      context: context,
      ref: ref,
      source: source,
      query: _query,
    );
  }

  void _showSavedSearches() {
    showSavedSearchesSheet(
      context: context,
      source: source,
      onSelect: _runSavedSearch,
    );
  }

  /// Fetches again whatever the screen shows: a search or filter, the
  /// latest, or the popular list.
  void _retry() { // GLITCH
    setState(() => prepareListingGlitch(listingKeyGlitch, force: true));
  }

  void _openOnGenre() {
    if (!openingGenreGlitch) return; // GLITCH
    final genre = widget.genre;
    if (genre == null) return;
    _selectedIndex = 2;
    if (selectGenreFilter(filters, genre)) {
      _isFiltering = true;
    } else {
      _isSearch = true;
      _query = genre;
      _textEditingController.text = genre;
    }
  }

  void _runSavedSearch(String query) {
    _textEditingController.text = query; // GLITCH
    setState(() {
      _isSearch = true;
      _selectedIndex = 2;
      _query = query;
    });
  }

  late final _textEditingController = TextEditingController(text: widget.query);
  // TV search focus flow: opening search puts focus on the field; submitting
  // hands focus to the next button in the row, so it never reverts to Popular /
  // Latest (which, on revert, would re-select and close the search field).
  final _searchFieldFocus = FocusNode();
  final _postSearchFocus = FocusNode();
  late String _query = widget.query;
  late bool _isSearch = widget.isSearch;
  late AsyncValue<MPages?> _getManga; // GLITCH
  bool _isFiltering = false;
  Future<void> _onSourceOverflow(int value) async {
    if (value == 0) {
      final baseUrl = ref.refresh(sourceBaseUrlProvider(source: source)); // GLITCH
      final data = {
        'url': baseUrl,
        'sourceId': source.id.toString(),
        'title': '',
      };
      if (mounted) context.push("/mangawebview", extra: data);
    } else {
      final res = await context.push('/extension_detail', extra: source);
      if (res != null && mounted) setState(() => source = res as Source);
      if (mounted) await onSourceChangedGlitch(setState); // GLITCH
    }
  }

  @override
  Widget build(BuildContext context) {
    if (prepareBuildGlitch(context) case final loading?) return loading; // GLITCH
    _getManga = ref.watch(_listing(1)); // GLITCH
    final l10n = context.l10n;
    final displayType = ref.watch(mangaHomeDisplayTypeStateProvider);
    final types = _types(context); // GLITCH
    final displayTypeIcon = switch (displayType) {
      DisplayType.comfortableGrid ||
      DisplayType.compactGrid => Symbols.view_module_rounded,
      _ => Symbols.view_list_rounded,
    };
    return Scaffold(
      appBar: AppBar(
        title: _isSearch
            ? null
            : Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    !isLocal
                        ? "${source.name}"
                        : "${context.l10n.local_source} ${source.itemType.localized(context.l10n)}",
                  ),
                  source.notes != null && source.notes!.isNotEmpty
                      ? SizedBox(
                          height: 20,
                          child: Marquee(
                            text: l10n.extension_notes(source.notes!),
                            style: context.shiori.text.meta,
                            blankSpace: 40.0,
                            velocity: 30.0,
                            pauseAfterRound: const Duration(seconds: 1),
                            startPadding: 10.0,
                          ),
                        )
                      : Container(),
                ],
              ),
        leading: !_isSearch ? null : Container(),
        actions: [
          _isSearch
              ? SeachFormTextField(
                  onFieldSubmitted: (submit) {
                    setState(() {
                      _query = submit; // GLITCH
                      _selectedIndex = submit.isNotEmpty ? 2 : 0;
                      if (submit.isEmpty) _isFiltering = false;
                    });
                    // Hand focus to the next button in the row so it never
                    // reverts to Popular / Latest.
                    if (isTv) {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) _postSearchFocus.requestFocus();
                      });
                    }
                  },
                  onChanged: (value) {},
                  onSuffixPressed: () {
                    _textEditingController.clear();
                    setState(() { // GLITCH
                      _query = "";
                      _selectedIndex = 0;
                      _isFiltering = false;
                    });
                  },
                  onPressed: () {
                    setState(() {
                      if (_textEditingController.text.isEmpty) {
                        _isSearch = false;
                        _query = "";
                        _isFiltering = false;
                        _selectedIndex = 0;
                        _textEditingController.clear(); // GLITCH
                      } else {
                        Navigator.pop(context);
                      }
                    });
                  },
                  controller: _textEditingController,
                  focusNode: _searchFieldFocus,
                )
              : IconButton(
                  tooltip: MaterialLocalizations.of(context).searchFieldLabel,
                  splashRadius: 20,
                  onPressed: () {
                    setState(() {
                      _isSearch = true;
                    });
                    // Force focus onto the field so it doesn't revert to the
                    // previously focused pill while the search button unmounts.
                    if (isTv) {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) _searchFieldFocus.requestFocus();
                      });
                    }
                  },
                  icon: Icon(
                    Symbols.search_rounded,
                    fill: 1,
                    color: context.shiori.color.fgMuted,
                  ),
                ),
          if (isTv)
            IconButton(
              tooltip: context.l10n.change_display_mode,
              focusNode: _postSearchFocus,
              icon: Icon(displayTypeIcon),
              onPressed: () async {
                const order = [
                  DisplayType.comfortableGrid,
                  DisplayType.compactGrid,
                  DisplayType.list,
                ];
                final current = ref.read(mangaHomeDisplayTypeStateProvider);
                final picked = await showTvMenu(
                  context,
                  title: context.l10n.display_mode,
                  options: [
                    TvMenuOption(
                      context.l10n.comfortable_grid,
                      selected: current == DisplayType.comfortableGrid,
                    ),
                    TvMenuOption(
                      context.l10n.compact_grid,
                      selected: current == DisplayType.compactGrid,
                    ),
                    TvMenuOption(
                      context.l10n.list,
                      selected: current == DisplayType.list,
                    ),
                  ],
                );
                if (picked != null) {
                  ref
                      .read(mangaHomeDisplayTypeStateProvider.notifier)
                      .setMangaHomeDisplayType(order[picked]);
                }
              },
            )
          else
            ShioriMenuButton(
              icon: displayTypeIcon,
              tooltip: l10n.display_mode,
              items: [
                for (final (type, label) in [
                  (DisplayType.comfortableGrid, l10n.comfortable_grid),
                  (DisplayType.compactGrid, l10n.compact_grid),
                  (DisplayType.list, l10n.list),
                ])
                  ShioriMenuItem(
                    label: label,
                    checked: displayType == type,
                    onSelected: () => ref
                        .read(mangaHomeDisplayTypeStateProvider.notifier)
                        .setMangaHomeDisplayType(type),
                  ),
                null,
                ShioriMenuItem(
                  label: l10n.save_search,
                  icon: Symbols.bookmark_add_rounded,
                  onSelected: _promptSaveSearch,
                ),
                ShioriMenuItem(
                  label: l10n.saved_searches,
                  icon: Symbols.bookmarks_rounded,
                  onSelected: _showSavedSearches,
                ),
              ],
            ),
          if (!isLocal)
            if (isTv)
              IconButton(
                tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
                icon: const Icon(Symbols.more_vert_rounded, fill: 1),
                onPressed: () async {
                  final picked = await showTvMenu(
                    context,
                    title: source.name ?? '',
                    options: [
                      TvMenuOption(context.l10n.open_in_browser),
                      TvMenuOption(context.l10n.settings),
                    ],
                  );
                  if (picked != null && mounted) _onSourceOverflow(picked);
                },
              )
            else
              ShioriMenuButton(
                tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
                items: [
                  ShioriMenuItem(
                    label: l10n.open_in_browser,
                    icon: Symbols.public_rounded,
                    onSelected: () => _onSourceOverflow(0),
                  ),
                  ShioriMenuItem(
                    label: l10n.settings,
                    icon: Symbols.settings_rounded,
                    onSelected: () => _onSourceOverflow(1),
                  ),
                ],
              ),
        ],
        bottom: PreferredSize(
          preferredSize: Size.fromHeight(AppBar().preferredSize.height * 0.8),
          child: Column(
            children: [
              SizedBox(
                width: context.width(1),
                height: 45,
                child: SuperListView.builder(
                  scrollDirection: Axis.horizontal,
                  shrinkWrap: true,
                  itemCount: types.length, // GLITCH
                  itemBuilder: (context, index) {
                    if (filterListGlitch.isEmpty && index == 2) { // GLITCH
                      return const SizedBox.shrink();
                    }
                    if (!latestSupportedGlitch && index == 1) { // GLITCH
                      return const SizedBox.shrink();
                    }
                    return MangasCardSelector(
                      icon: types[index].icon, // GLITCH
                      selected: _selectedIndex == index,
                      text: types[index].title,
                      onPressed: () async {
                        if (filters.isEmpty) {
                          filters = filterListGlitch; // GLITCH
                        }
                        if (index == 2) {
                          final result = await showShioriSheet<String>(
                            context,
                            title: l10n.filter,
                            builder: (context) => StatefulBuilder(
                              builder: (context, setState) {
                                return FilterSheetBody(
                                  filters: filters,
                                  onChanged: (values) =>
                                      setState(() => filters = values),
                                  onReset: () => resetFiltersGlitch(context, setState), // GLITCH
                                  onApply: () =>
                                      Navigator.pop(context, 'filter'),
                                  resetLabel: l10n.reset,
                                  applyLabel: l10n.filter,
                                );
                              },
                            ),
                          );
                          if (mounted && result == 'filter') { // GLITCH
                            setState(() {
                              _selectedIndex = 2;
                              _isFiltering = true;
                              prepareListingGlitch(listingKeyGlitch, force: true);
                            });
                          }
                        } else {
                          setState(() {
                            _selectedIndex = index;
                            _isFiltering = false;
                            _isSearch = false;
                            _query = "";
                            _textEditingController.clear(); // GLITCH
                          });
                        }
                      },
                    );
                  },
                ),
              ),
              Container(
                color: context.shiori.color.accentInk,
                height: 0.3,
                width: context.width(1),
              ),
            ],
          ),
        ),
      ),
      // In developer mode, what failed in the source's code, on the page.
      body: RefreshIndicator(onRefresh: () => refreshListingGlitch(setState), child: Column( // GLITCH
        children: [
          SourceCodeErrorBanner(source: source),
          Expanded(
            child: _getManga.isLoading
                // Fetching a source page is the app's longest routine wait. Lay out
                // the grid the covers will land in rather than a centred spinner;
                // the list mode has no fixed cell shape to stand in for, so it keeps
                // the spinner.
                ? (displayType == DisplayType.list
                      ? const ProgressCenter()
                      : Consumer(
                          builder: (context, ref, child) => CoverGridSkeleton(
                            gridSize: ref.watch(
                              libraryGridSizeStateProvider(
                                itemType: source.itemType,
                              ),
                            ),
                            childAspectRatio:
                                displayType == DisplayType.comfortableGrid
                                ? 0.642
                                : 0.69,
                          ),
                        ))
                : _getManga.when(
                    data: (data) {
                      // GLITCH
                      if (data == null || data.list.isEmpty) {
                        return ShioriEmptyState(
                          icon: Symbols.search_off_rounded,
                          title: l10n.no_result,
                          compact: true,
                        );
                      }
                      if (_mangaList.isEmpty) {
                        _mangaList.addAll(data.list);
                        _hasNextPage = source.isFullData != true && data.hasNextPage;
                      }
                      Widget buildProgressIndicator() {
                        return _isLoading
                            ? const Center(
                                child: SizedBox(
                                  height: 100,
                                  width: 200,
                                  child: Center(child: ShioriLoading.inline()),
                                ),
                              )
                            : Padding(
                                padding: const EdgeInsets.all(ShioriSpace.s16),
                                child: Center(
                                  child: ShioriButton.secondary(
                                    label: l10n.load_more,
                                    icon: Symbols.expand_more_rounded,
                                    onPressed: _loadMore, // GLITCH
                                  ),
                                ),
                              );
                      }

                      final length = _mangaList.length; // GLITCH
                      final isComfortableGrid =
                          displayType == DisplayType.comfortableGrid;
                      return Padding(
                        padding: const EdgeInsets.only(top: ShioriSpace.s12),
                        child: Column(
                          children: [
                            Flexible(
                              child: displayType == DisplayType.list
                                  ? SuperListViewWidget(
                                      controller: _scrollController,
                                      itemCount: length + (_hasNextPage ? 1 : 0), // GLITCH
                                      itemBuilder: (context, index) {
                                        if (index == length) {
                                          return buildProgressIndicator();
                                        }
                                        return MangaHomeImageCardListTile(
                                          itemType: source.itemType,
                                          manga: _mangaList[index],
                                          source: source,
                                          libraryManga:
                                              _libraryIndex[_mangaList[index]
                                                  .name],
                                        );
                                      },
                                    )
                                  : Consumer(
                                      builder: (context, ref, child) {
                                        final gridSize = ref.watch(
                                          libraryGridSizeStateProvider(
                                            itemType: source.itemType,
                                          ),
                                        );

                                        return GridViewWidget(
                                          gridSize: gridSize,
                                          controller: _scrollController,
                                          itemCount: length + (_hasNextPage ? 1 : 0), // GLITCH
                                          childAspectRatio: isComfortableGrid
                                              ? 0.642
                                              : 0.69,
                                          itemBuilder: (context, index) {
                                            if (index == length) {
                                              return buildProgressIndicator();
                                            }
                                            return MangaHomeImageCard(
                                              autofocus:
                                                  isTv &&
                                                  index == 0 &&
                                                  !_isSearch,
                                              itemType: source.itemType,
                                              manga: _mangaList[index],
                                              source: source,
                                              isComfortableGrid:
                                                  isComfortableGrid,
                                              libraryManga:
                                                  _libraryIndex[_mangaList[index]
                                                      .name],
                                            );
                                          },
                                        );
                                      },
                                    ),
                            ),
                          ],
                        ),
                      );
                    },
                    // Retry with the provider this view reads, or open the
                    // source in the browser, the way past a Cloudflare check.
                    error: (error, stackTrace) => ErrorState(
                      // The stack too in developer mode, to see where it broke.
                      detail: ref.watch(developerModeStateProvider)
                          ? '$error\n\n$stackTrace'
                          : error.toString(),
                      onRetry: _retry,
                      secondaryLabel: l10n.webview,
                      secondaryIcon: Symbols.public_rounded,
                      onSecondary: () {
                        final baseUrl = ref.refresh( // GLITCH
                          sourceBaseUrlProvider(source: source),
                        );
                        context.push(
                          "/mangawebview",
                          extra: {
                            'url': baseUrl,
                            'sourceId': source.id.toString(),
                            'title': '',
                            "hasCloudFlare": source.hasCloudflare ?? false,
                          },
                        );
                      },
                    ),
                    loading: () => const ShioriLoading(),
                  ),
          ),
        ],
      )), // GLITCH
    );
  }

  // GLITCH
  List<dynamic> filterListGlitch = [];
  bool openingGenreGlitch = false;
  bool latestSupportedGlitch = false;
  bool metadataReadyGlitch = false;
  bool genreAppliedGlitch = false;
  bool _initialFiltersApplied = false;
  Object? _metadataKey;
  Object? _metadataError;
  int _metadataGeneration = 0;
  GlitchRequestCancellation? _metadataCancellation;
  GlitchRequestCancellation listingCancellationGlitch =
      GlitchRequestCancellation();
  Object? _listingKey;

  void prepareListingGlitch(Object key, {bool force = false}) {
    if (!force && key == _listingKey) return;
    listingCancellationGlitch.cancel();
    listingCancellationGlitch = GlitchRequestCancellation();
    _listingKey = key;
    this
      .._mangaList.clear()
      .._page = 1
      .._hasNextPage = true
      .._isLoading = false;
  }

  Future<void> prepareMetadataGlitch({bool force = false}) async {
    final target = source;
    var headerKey = headersKeyGlitch(target);
    var key = headerKey;
    if (!force && metadataReadyGlitch && key == _metadataKey) return;
    final generation = ++_metadataGeneration;
    _metadataCancellation?.cancel();
    final cancellation = _metadataCancellation = GlitchRequestCancellation();
    setState(() {
      metadataReadyGlitch = false;
      latestSupportedGlitch = false;
      _metadataError = null;
    });
    try {
      late final List<dynamic> defaults;
      late final bool latest;
      if (isLocal) {
        defaults = [];
        latest = true;
      } else if (!glitchRunsInWorker(target)) {
        defaults = getFilterList(source: target);
        latest = ref.read(supportsLatestProvider(source: target));
      } else {
        var metadata = await getIsolateService.get<BrowseMetadataGlitch>(
          source: target,
          serviceType: 'getBrowseMetadataGlitch',
          cancellation: cancellation,
        );
        if (!mounted || generation != _metadataGeneration) return;
        var updatedKey = headersKeyGlitch(target);
        if (updatedKey != headerKey) {
          headerKey = updatedKey;
          key = headerKey;
          metadata = await getIsolateService.get<BrowseMetadataGlitch>(
            source: target,
            serviceType: 'getBrowseMetadataGlitch',
            cancellation: cancellation,
          );
          if (!mounted || generation != _metadataGeneration) return;
          updatedKey = headersKeyGlitch(target);
        }
        defaults = metadata.filters;
        latest = metadata.supportsLatest;
        if (updatedKey == headerKey) {
          primeHeadersGlitch(headerKey, target, metadata.headers);
        }
        ref.invalidate(
          headersProvider(
            source: target.name!,
            lang: target.lang!,
            sourceId: target.id,
          ),
        );
      }
      if (!mounted || generation != _metadataGeneration) return;
      setState(() {
        filters =
            !_initialFiltersApplied && widget.initialFiltersGlitch != null
            ? FilterList.fromJson(
                FilterList(widget.initialFiltersGlitch!).toJson(),
              ).filters
            : defaults;
        _initialFiltersApplied = true;
        filterListGlitch = FilterList.fromJson(FilterList(defaults).toJson())
            .filters;
        latestSupportedGlitch = latest;
        // Resolve the requested tab before the listing key or any provider is read.
        if (!latest && _selectedIndex == 1) {
          _selectedIndex = 0;
        }
        metadataReadyGlitch = true;
        _metadataKey = key;
        applyGenreGlitch();
      });
    } catch (error) {
      if (mounted && generation == _metadataGeneration) {
        setState(() => _metadataError = error);
      }
    }
  }

  Future<void> resetFiltersGlitch(
    BuildContext context,
    StateSetter update,
  ) async {
    try {
      final defaults = glitchRunsInWorker(source)
          ? await getIsolateService.get<List<dynamic>>(
              source: source,
              serviceType: 'getFiltersGlitch',
              cancellation: _metadataCancellation,
            )
          : getFilterList(source: source);
      if (context.mounted) update(() => filters = defaults);
    } catch (error) {
      if (context.mounted) toastError(error, source: 'browse filters');
    }
  }

  Widget metadataLoadingGlitch(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(source.name ?? '')),
    body: _metadataError == null
        ? const ProgressCenter()
        : Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(_metadataError.toString(), textAlign: TextAlign.center),
                TextButton(
                  onPressed: () => prepareMetadataGlitch(force: true),
                  child: Text(context.l10n.retry),
                ),
              ],
            ),
          ),
  );

  bool get usesFiltersGlitch =>
      (_selectedIndex == 2 && _isSearch && _query.isNotEmpty) || _isFiltering;

  bool get needsMetadataGlitch => _selectedIndex == 1 || usesFiltersGlitch;

  Object get listingKeyGlitch => (
    source,
    _selectedIndex,
    _query,
    _isFiltering,
    usesFiltersGlitch ? filters : null,
  );

  void applyGenreGlitch() {
    if (widget.genre == null || genreAppliedGlitch) return;
    genreAppliedGlitch = true;
    _isFiltering = false;
    openingGenreGlitch = true;
    _openOnGenre();
    openingGenreGlitch = false;
  }

  Widget? prepareBuildGlitch(BuildContext context) {
    if (!metadataReadyGlitch && needsMetadataGlitch) {
      return metadataLoadingGlitch(context);
    }
    prepareListingGlitch(listingKeyGlitch);
    return null;
  }

  Future<void> onSourceChangedGlitch(StateSetter update) async {
    final previousMetadata = _metadataKey;
    await prepareMetadataGlitch();
    if (mounted && previousMetadata != _metadataKey) {
      update(() => prepareListingGlitch(listingKeyGlitch, force: true));
    }
  }

  Future<void> refreshListingGlitch(StateSetter update) async {
    update(() => prepareListingGlitch(listingKeyGlitch, force: true));
    // The widget subscribes to the new cancellation key before its auto-disposed future is read, even when a cached result completes at once.
    final request = listingCancellationGlitch;
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || !identical(request, listingCancellationGlitch)) return;
    try {
      await ref.read(_listing(1).future);
    } catch (_) {}
  }
}
