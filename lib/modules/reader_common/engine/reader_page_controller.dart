import 'package:flutter/widgets.dart';

/// Pages count from the first page of the chapter being read; the list also holds its neighbours.
class ReaderPageController extends PageController {
  int lead = 0;

  @override
  int get initialPage => lead;

  @override
  double? get page {
    final raw = super.page;
    return raw == null ? null : raw - lead;
  }

  @override
  void jumpToPage(int page) => super.jumpToPage(page + lead);

  @override
  Future<void> animateToPage(
    int page, {
    required Duration duration,
    required Curve curve,
  }) => super.animateToPage(page + lead, duration: duration, curve: curve);
}
