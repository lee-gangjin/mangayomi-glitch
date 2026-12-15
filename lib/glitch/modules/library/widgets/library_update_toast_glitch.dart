import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/eval/model/m_bridge.dart';
import 'package:mangayomi/glitch/services/library_update_concurrency_glitch.dart';
import 'package:material_ui/material_ui.dart';

void Function() _none(
  String _, {
  int second = 0,
  double? fontSize,
  double alignY = 0,
  int animationDuration = 0,
  List<DismissDirection> dismissDirections = const [],
  bool onlyOne = true,
}) => () {};

extension LibraryUpdateToastGlitch on WidgetRef {
  void Function() Function(
    String title, {
    int second,
    double? fontSize,
    double alignY,
    int animationDuration,
    List<DismissDirection> dismissDirections,
    bool onlyOne,
  })
  get libraryUpdateToastGlitch =>
      read(libraryUpdateConfigGlitchProvider).hideToast ? _none : botToast;

  bool get libraryUpdateDialogGlitch =>
      !read(libraryUpdateConfigGlitchProvider).hideToast;
}
