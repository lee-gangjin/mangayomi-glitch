import 'package:flutter/widgets.dart';

Widget novelPageTextScaleGlitch({
  required BuildContext context,
  required double fontSize,
  required bool paged,
  double? pageHeight,
  required Widget Function(double fontSize) builder,
}) {
  if (!paged) return builder(fontSize);
  final child = MediaQuery.withNoTextScaling(
    child: builder(MediaQuery.textScalerOf(context).scale(fontSize)),
  );
  if (pageHeight == null) return child;
  return SizedBox(
    height: pageHeight,
    child: LayoutBuilder(
      builder: (context, constraints) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.topLeft,
        child: SizedBox(width: constraints.maxWidth, child: child),
      ),
    ),
  );
}
