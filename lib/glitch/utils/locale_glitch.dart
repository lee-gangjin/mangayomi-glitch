import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:mangayomi/repositories/settings_repository.dart';

bool get appKoGlitch {
  String? app;
  try {
    app = settingsRepository.current.locale?.languageCode;
  } catch (_) {}
  return (app ?? PlatformDispatcher.instance.locale.languageCode) == 'ko';
}

extension LocaleContextGlitch on BuildContext {
  String get translationLabelGlitch => koGlitch ? '번역' : 'Translation';
  bool get koGlitch => Localizations.localeOf(this).languageCode == 'ko';
}
