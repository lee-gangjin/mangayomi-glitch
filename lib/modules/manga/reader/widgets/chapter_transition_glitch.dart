import 'package:mangayomi/utils/locale_glitch.dart';
import 'package:flutter/widgets.dart';

const showChapterEndHeadingGlitch = false;
String previousChapterLabelGlitch(BuildContext context) =>
    context.koGlitch ? '이전 화' : 'Previous chapter';
