import 'package:material_ui/material_ui.dart';

class ShellBranchGlitch extends InheritedWidget {
  const ShellBranchGlitch({
    super.key,
    required this.shown,
    required super.child,
  });
  final bool shown;

  static bool hidden(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ShellBranchGlitch>()?.shown ==
      false;

  @override
  bool updateShouldNotify(ShellBranchGlitch oldWidget) =>
      shown != oldWidget.shown;
}

List<Widget> shellHeroChildrenGlitch(List<Widget> children, int index) => [
  for (final (i, child) in children.indexed)
    ShellBranchGlitch(shown: i == index, child: child),
];
