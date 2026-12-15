import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/models/settings.dart';

/// Page navigation of the manga reader: the view shows the page at an index, or turns one item on or back.
class PageNavigationService {
  final void Function(int index) showPage;
  final void Function(bool forward) turnPage;

  const PageNavigationService({required this.showPage, required this.turnPage});

  void nextPage({
    required ReaderMode readerMode,
    required int currentIndex,
    required int maxPages,
    required bool animate,
  }) => turnPage(true);

  void previousPage({
    required ReaderMode readerMode,
    required int currentIndex,
    required bool animate,
  }) => turnPage(false);

  /// Jumps to a page without animation (for slider).
  void jumpToPage({required int index, required ReaderMode readerMode}) {
    if (index >= 0) showPage(index);
  }
}

/// Mixin to add page navigation capabilities to reader state.
mixin PageNavigationMixin<T extends StatefulWidget> on State<T> {
  PageNavigationService? _navigationService;

  /// Initializes the navigation service with the required controllers.
  void initPageNavigation({
    required void Function(int index) showPage,
    required void Function(bool forward) turnPage,
  }) {
    _navigationService = PageNavigationService(
      showPage: showPage,
      turnPage: turnPage,
    );
  }

  /// Gets the navigation service.
  PageNavigationService get navigationService {
    assert(
      _navigationService != null,
      'PageNavigationService not initialized. Call initPageNavigation first.',
    );
    return _navigationService!;
  }
}
