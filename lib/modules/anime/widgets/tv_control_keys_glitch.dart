import 'package:flutter/services.dart';
import 'package:mangayomi/modules/anime/widgets/tv_player_focusable.dart';

bool tvControlKeyTailGlitch(KeyEvent event) =>
    event is! KeyDownEvent && isTvPlayerSelectKey(event.logicalKey);
