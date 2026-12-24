import 'package:flutter/widgets.dart';
import 'package:mangayomi/glitch/utils/locale_glitch.dart';

export 'package:mangayomi/glitch/services/update_manga_detail_glitch.dart'
    show chapterAccessGlitch;

String? chapterAccessLabelGlitch(BuildContext context, int? status) =>
    switch (status) {
      401 => context.koGlitch ? '로그인 필요' : 'Sign in required',
      403 => context.koGlitch ? '접근 제한' : 'Access denied',
      _ => null,
    };
