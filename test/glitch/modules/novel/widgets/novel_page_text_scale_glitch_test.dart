import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/modules/novel/widgets/novel_page_text_scale_glitch.dart';

void main() {
  testWidgets('continuous mode retains its original text scaling', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
          child: Builder(
            builder: (context) => novelPageTextScaleGlitch(
              context: context,
              fontSize: 18,
              paged: false,
              builder: (size) {
                expect(size, 18);
                return Builder(
                  builder: (context) {
                    expect(
                      MediaQuery.textScalerOf(context).scale(18),
                      closeTo(23.4, .001),
                    );
                    return const SizedBox();
                  },
                );
              },
            ),
          ),
        ),
      ),
    );
  });
}
