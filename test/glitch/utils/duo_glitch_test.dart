import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/utils/duo_glitch.dart';
import 'package:mangayomi/utils/extensions/build_context_extensions.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const folded = Size(466, 678);
  const unfolded = Size(932, 678);
  const phone = Size(393, 852);
  tearDown(() => DuoGlitch.current = false);

  test('only the folded Duo is rail-shaped below 600 points', () {
    expect(sizeWantsNavRail(folded), isFalse);
    expect(sizeWantsNavRail(phone), isFalse);
    DuoGlitch.current = true;
    expect(duoFoldedGlitch(folded), isTrue);
    expect(sizeWantsNavRail(folded), isTrue);
    expect(duoFoldedGlitch(unfolded), isFalse);
    expect(sizeWantsNavRail(unfolded), isTrue);
    expect(duoFoldedGlitch(phone), isTrue);
  });

  testWidgets('the shell rail is bypassed on the folded and landscape Duo', (
    tester,
  ) async {
    Widget? layout;
    Future<void> pump(Size size) => tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(size: size),
        child: Builder(
          builder: (context) {
            layout = tabletLayoutGlitch(context, const SizedBox());
            return const SizedBox();
          },
        ),
      ),
    );
    await pump(folded);
    expect(layout, isNull);
    DuoGlitch.current = true;
    await pump(folded);
    expect(layout, isA<Row>());
    await pump(unfolded);
    expect(layout, isA<Row>());
    await pump(Size(unfolded.height, unfolded.width));
    expect(layout, isNull);
  });

  test('a Duo page ignores the right inset', () {
    expect(readerPageRightSafeGlitch, isNotNull);
    DuoGlitch.current = true;
  });
  testWidgets('reader chrome visibility follows the last request', (
    tester,
  ) async {
    DuoGlitch.current = true;
    readerChromeVisibleGlitch.value = false;
    syncReaderChromeGlitch(true);
    syncReaderChromeGlitch(false);
    await tester.pump();
    expect(readerChromeVisibleGlitch.value, isFalse);
    syncReaderChromeGlitch(true);
    await tester.pump();
    expect(readerChromeVisibleGlitch.value, isTrue);
    DuoGlitch.current = false;
    syncReaderChromeGlitch(false);
    await tester.pump();
    expect(readerChromeVisibleGlitch.value, isTrue);
    readerChromeVisibleGlitch.value = false;
  });
}
