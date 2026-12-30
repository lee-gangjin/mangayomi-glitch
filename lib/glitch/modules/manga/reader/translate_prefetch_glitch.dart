import 'package:mangayomi/glitch/utils/locale_glitch.dart';

export 'package:mangayomi/modules/manga/reader/mixins/reader_prefetch_mixin.dart'
    show TranslatePageGlitch, TranslatePrefetchGlitch;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'prefetch_amount_glitch.dart';

final translatePrefetchAmountProviderGlitch =
    AsyncNotifierProvider<TranslatePrefetchAmountGlitch, int>(
      TranslatePrefetchAmountGlitch.new,
    );

class TranslatePrefetchAmountGlitch extends PrefetchAmountNotifierGlitch {
  TranslatePrefetchAmountGlitch() : super('glitch_translate_prefetch', 10);
}

class TranslatePrefetchAmountTileGlitch extends StatelessWidget {
  const TranslatePrefetchAmountTileGlitch({super.key});

  @override
  Widget build(BuildContext context) {
    final ko = context.koGlitch;
    return PrefetchAmountTileGlitch(
      provider: translatePrefetchAmountProviderGlitch,
      title: ko ? '미리 번역할 수량' : 'Translate ahead',
      fallback: 10,
    );
  }
}
