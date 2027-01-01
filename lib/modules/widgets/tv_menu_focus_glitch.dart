import 'package:flutter/widgets.dart';

int tvMenuFocusGlitch(List<FocusNode> nodes, int fallback) {
  final focused = nodes.indexWhere((node) => node.hasFocus);
  return focused < 0 ? fallback : focused;
}
