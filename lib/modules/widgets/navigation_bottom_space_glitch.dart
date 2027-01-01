import 'package:flutter/widgets.dart';
import 'package:mangayomi/utils/platform_utils.dart';

class NavigationBottomSpaceGlitch extends StatelessWidget {
  const NavigationBottomSpaceGlitch({super.key});

  @override
  Widget build(BuildContext context) => SliverToBoxAdapter(
    child: SizedBox(height: pageBottomInsets(context).bottom),
  );
}
