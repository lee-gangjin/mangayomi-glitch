import 'package:mangayomi/utils/locale_glitch.dart';
import 'package:material_ui/material_ui.dart';

const bothEdgesNavigationGlitch = 6;

String bothEdgesNavigationLabelGlitch(BuildContext context) =>
    context.koGlitch ? '양쪽 가장자리' : 'Both edges';

class BothEdgesNavigationGlitch extends StatelessWidget {
  const BothEdgesNavigationGlitch({
    super.key,
    required this.next,
    required this.previous,
    required this.menu,
    required this.invertVertical,
  });

  final Widget next;
  final Widget previous;
  final Widget menu;
  final bool invertVertical;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Expanded(child: next),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (invertVertical) Expanded(child: previous),
            Expanded(flex: 2, child: SizedBox.expand(child: menu)),
            if (!invertVertical) Expanded(child: previous),
          ],
        ),
      ),
      Expanded(child: next),
    ],
  );
}
