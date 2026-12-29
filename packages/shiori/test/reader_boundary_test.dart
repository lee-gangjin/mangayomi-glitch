import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

void main() {
  testWidgets('chapter loading and retry fit narrow large text boundaries', (
    tester,
  ) async {
    var retries = 0;
    Future<void> mount({bool loading = false}) => tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Scaffold(
            body: SizedBox(
              width: 240,
              height: 240,
              child: ShioriReaderBoundary(
                label: 'Chapter 2',
                loading: loading,
                error: loading ? null : 'Unavailable',
                retryLabel: 'Retry',
                onRetry: () => retries++,
              ),
            ),
          ),
        ),
      ),
    );
    await mount(loading: true);
    expect(find.byType(ShioriLoading), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
    await mount();
    await tester.ensureVisible(find.text('Retry'));
    await tester.tap(find.text('Retry'));
    expect(retries, 1);
    expect(tester.takeException(), isNull);
  });
}
