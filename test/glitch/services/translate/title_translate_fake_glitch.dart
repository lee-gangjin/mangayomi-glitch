import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/services/translate/page_translate_glitch.dart';

class TitleTranslateFakeGlitch extends PageTranslateOverrideGlitch {
  TitleTranslateFakeGlitch(super.mangaId, this.value);
  final PageTranslateSettingGlitch? value;
  @override
  Future<PageTranslateSettingGlitch?> build() async => value;
  @override
  Future<void> set(PageTranslateSettingGlitch? value) async =>
      state = AsyncData(value);
}
