import 'package:photo_view/photo_view.dart';

extension DoublePageZoomGlitch on PhotoViewControllerValue {
  double get doublePageScaleGlitch => scale ?? 1.0;
}
