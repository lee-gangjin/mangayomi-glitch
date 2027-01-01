import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/providers/prefetch_amount_glitch.dart';

final upscalePrefetchAmountProviderGlitch =
    AsyncNotifierProvider<UpscalePrefetchAmountGlitch, int>(
      UpscalePrefetchAmountGlitch.new,
    );

class UpscalePrefetchAmountGlitch extends PrefetchAmountNotifierGlitch {
  UpscalePrefetchAmountGlitch() : super('glitch_upscale_prefetch', 3);
}
