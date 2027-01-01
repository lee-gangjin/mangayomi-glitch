import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/services/custom_fonts_glitch.dart';
import 'package:mangayomi/modules/novel/utils/novel_reader_fonts.dart';

List<NovelReaderFontOption> novelReaderFontOptionsGlitch(
  WidgetRef ref,
  List<NovelReaderFontOption> upstream,
) => [
  ...upstream,
  for (final font
      in ref.watch(customFontsProviderGlitch).asData?.value ??
          CustomFontsGlitch.current)
    NovelReaderFontOption(font.label, font.key),
];
