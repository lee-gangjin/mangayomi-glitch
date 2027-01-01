import 'package:flutter/foundation.dart';

final readingSessionGlitch = ValueNotifier(false);
bool get readingSessionActiveGlitch => readingSessionGlitch.value;
set readingSessionActiveGlitch(bool active) =>
    readingSessionGlitch.value = active;
