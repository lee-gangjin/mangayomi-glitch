part of '../../../../modules/manga/home/manga_home_screen.dart';

mixin _BrowseMetadataStateGlitch on ConsumerState<MangaHomeScreen> {
  _MangaHomeScreenState get _stateGlitch => this as _MangaHomeScreenState;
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
  }

  @override
  void initState() {
    super.initState();
    final state = _stateGlitch;
    state.filters = [];
    state._isFiltering =
        widget.genre != null || widget.initialFiltersGlitch != null;
    if (widget.isSearch || state._isFiltering) state._selectedIndex = 2;
    unawaited(prepareMetadataGlitch());
  }

  Future<void> prepareMetadataGlitch({bool force = false}) async {
    final target = _stateGlitch.source;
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
      if (_stateGlitch.isLocal) {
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
        final updatedKey = headersKeyGlitch(target);
        if (updatedKey != headerKey) {
          headerKey = updatedKey;
          key = headerKey;
          metadata = await getIsolateService.get<BrowseMetadataGlitch>(
            source: target,
            serviceType: 'getBrowseMetadataGlitch',
            cancellation: cancellation,
          );
        }
        defaults = metadata.filters;
        latest = metadata.supportsLatest;
        if (!mounted || generation != _metadataGeneration) return;
        if (headersKeyGlitch(target) == headerKey) {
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
        _stateGlitch.filters =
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
        if (!latest && _stateGlitch._selectedIndex == 1) {
          _stateGlitch._selectedIndex = 0;
        }
        metadataReadyGlitch = true;
        _metadataKey = key;
        _stateGlitch.applyGenreGlitch();
      });
    } catch (error) {
      if (mounted && generation == _metadataGeneration) {
        setState(() => _metadataError = error);
      }
    }
  }

  VoidCallback? resetFiltersCallbackGlitch(
    BuildContext context,
    StateSetter update,
  ) =>
      () => resetFiltersGlitch(context, update);

  Future<void> resetFiltersGlitch(
    BuildContext context,
    StateSetter update,
  ) async {
    final state = _stateGlitch;
    final source = state.source;
    try {
      final defaults = glitchRunsInWorker(source)
          ? await getIsolateService.get<List<dynamic>>(
              source: source,
              serviceType: 'getFiltersGlitch',
              cancellation: _metadataCancellation,
            )
          : getFilterList(source: source);
      if (context.mounted) update(() => state.filters = defaults);
    } catch (error) {
      if (context.mounted) toastError(error, source: 'browse filters');
    }
  }

  Widget metadataLoadingGlitch(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(_stateGlitch.source.name ?? '')),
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

  @override
  void dispose() {
    listingCancellationGlitch.cancel();
    _metadataCancellation?.cancel();
    super.dispose();
  }
}

extension _BrowsePagingGlitch on _MangaHomeScreenState {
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

  bool Function(MPages?) listingGuardGlitch() {
    final key = listingKeyGlitch;
    final cancellation = listingCancellationGlitch;
    return (pages) =>
        pages == null ||
        !mounted ||
        key != listingKeyGlitch ||
        !identical(cancellation, listingCancellationGlitch);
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
      update(() {
        _mangaList.clear();
        _page = 1;
        _hasNextPage = true;
        _isLoading = false;
      });
    }
  }

  Future<MPages?> _reloadListingGlitch() {
    if (usesFiltersGlitch) {
      final provider = searchProvider(
        cancellation: listingCancellationGlitch,
        source: source,
        query: _query,
        page: 1,
        filterList: filters,
      );
      return ref.read(provider.future);
    }
    if (_selectedIndex == 1) {
      final provider = getLatestUpdatesProvider(
        source: source,
        cancellation: listingCancellationGlitch,
        page: 1,
      );
      return ref.read(provider.future);
    }
    final provider = getPopularProvider(
      source: source,
      cancellation: listingCancellationGlitch,
      page: 1,
    );
    return ref.read(provider.future);
  }

  Future<void> refreshListingGlitch(StateSetter update) async {
    _mangaList.clear();
    update(() {
      _page = 1;
      _hasNextPage = true;
      _isLoading = false;
    });
    prepareListingGlitch(listingKeyGlitch, force: true);
    // The widget subscribes to the new cancellation key before its auto-disposed future is read, even when a cached result completes at once.
    final request = listingCancellationGlitch;
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || !identical(request, listingCancellationGlitch)) return;
    try {
      await _reloadListingGlitch();
    } catch (_) {}
  }

  Future<void> loadMoreGlitch(StateSetter update, BuildContext context) async {
    final key = listingKeyGlitch;
    final cancellation = listingCancellationGlitch;
    bool current() =>
        mounted &&
        key == listingKeyGlitch &&
        identical(cancellation, listingCancellationGlitch);
    try {
      final value = await _loadMore();
      if (current() && value != null) {
        update(() => _mangaList.addAll(value.list));
      }
    } catch (error) {
      if (context.mounted && current() && error is! GlitchRequestCancelled) {
        toastError(error, source: 'browse list');
      }
    } finally {
      if (current()) update(() => _isLoading = false);
    }
  }
}
