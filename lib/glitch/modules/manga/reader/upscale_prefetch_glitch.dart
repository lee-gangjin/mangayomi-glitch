import 'package:mangayomi/glitch/utils/locale_glitch.dart';
import 'package:mangayomi/glitch/providers/upscale_prefetch_glitch.dart';
export 'package:mangayomi/glitch/providers/upscale_prefetch_glitch.dart';

export 'package:mangayomi/modules/manga/reader/mixins/reader_prefetch_mixin.dart'
    show UpscalePrefetchGlitch;

import 'package:material_ui/material_ui.dart';

import 'prefetch_amount_glitch.dart';

class UpscalePrefetchAmountTileGlitch extends StatelessWidget {
  const UpscalePrefetchAmountTileGlitch({super.key});

  @override
  Widget build(BuildContext context) => PrefetchAmountTileGlitch(
    provider: upscalePrefetchAmountProviderGlitch,
    title: context.koGlitch ? '미리 업스케일할 수량' : 'Upscale ahead',
    fallback: 3,
  );
}
