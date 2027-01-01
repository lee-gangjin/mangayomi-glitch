import 'package:flutter/widgets.dart';
import 'package:shiori/shiori.dart';

const collapseRoomReserveGlitch = ShioriSpace.s24 * 4;

bool collapseRoomGlitch(
  bool collapsed,
  ScrollMetrics metrics,
  double threshold,
) =>
    metrics.pixels > threshold &&
    (collapsed ||
        metrics.maxScrollExtent > threshold + collapseRoomReserveGlitch);
