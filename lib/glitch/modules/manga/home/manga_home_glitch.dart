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
    _stateGlitch
      .._mangaList.clear()
      .._page = 1
      .._hasNextPage = true
      .._isLoading = false;
  }

  @override
  void initState() {
    super.initState();
    final state = _stateGlitch;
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
