import 'package:material_ui/material_ui.dart';

class LShapedNavigationGlitch extends StatelessWidget {
  const LShapedNavigationGlitch({
    super.key,
    required this.leading,
    required this.trailing,
    required this.menu,
  });
  final Widget leading, trailing, menu;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(
        child: Row(
          children: [
            Expanded(child: leading),
            Expanded(flex: 2, child: menu),
          ],
        ),
      ),
      Expanded(flex: 2, child: menu),
      Expanded(
        child: Row(
          children: [
            Expanded(flex: 2, child: menu),
            Expanded(child: trailing),
          ],
        ),
      ),
    ],
  );
}
