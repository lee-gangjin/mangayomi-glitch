import 'package:material_ui/material_ui.dart';

import '../tokens.dart';
import 'loading.dart';

class ShioriReaderBoundary extends StatelessWidget {
  const ShioriReaderBoundary({
    super.key,
    required this.label,
    this.loading = false,
    this.error,
    this.retryLabel,
    this.onRetry,
    this.child,
  }) : assert(onRetry == null || retryLabel != null);

  final String label;
  final bool loading;
  final String? error, retryLabel;
  final VoidCallback? onRetry;
  final Widget? child;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.all(ShioriSpace.s24),
        child: Semantics(
          liveRegion: loading || error != null,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                textAlign: TextAlign.center,
                style: context.shiori.text.section,
              ),
              if (loading) ...[
                const SizedBox(height: ShioriSpace.s16),
                const ShioriLoading(),
              ],
              if (error != null) ...[
                const SizedBox(height: ShioriSpace.s16),
                Text(
                  error!,
                  textAlign: TextAlign.center,
                  style: context.shiori.text.meta.copyWith(
                    color: context.shiori.color.error.foreground,
                  ),
                ),
                if (onRetry != null)
                  TextButton(onPressed: onRetry, child: Text(retryLabel!)),
              ],
              ?child,
            ],
          ),
        ),
      ),
    ),
  );
}
