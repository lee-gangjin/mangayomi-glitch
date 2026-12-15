import 'package:mangayomi/services/http/custom_extended_image_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as parser;
import 'package:mangayomi/glitch/modules/novel/widgets/novel_remote_image_glitch.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final remote = parser
      .parse(
        '<p><img src="https://komga.test/api/v1/books/1/resource/a.jpg"></p>',
      )
      .querySelector('img')!;
  final local = parser.parse('<img src="images/a.jpg">').querySelector('img')!;

  test('only absolute http(s) and base64 data sources are drawn', () {
    expect(novelRemoteImageSrcGlitch(local), isNull);
    final data = parser
        .parse('<img src="data:image/png;base64,iVBORw0KGgo=">')
        .querySelector('img')!;
    expect(novelRemoteImageSrcGlitch(data), startsWith('data:image/png'));
    final inline =
        (novelRemoteImageGlitch(data, headers: const {}) as Padding).child
            as Image;
    expect((inline.image as MemoryImage).bytes.length, 8);
    final broken = parser
        .parse('<img src="data:image/png;base64,***">')
        .querySelector('img')!;
    expect(novelRemoteImageGlitch(broken, headers: const {}), isNull);
    expect(
      novelRemoteImageSrcGlitch(remote),
      'https://komga.test/api/v1/books/1/resource/a.jpg',
    );
    expect(novelRemoteImageGlitch(local, headers: const {}), isNull);
  });

  test(
    'inline measurement agrees with decoding for padding and invalid bytes',
    () {
      const valid = ['AQ==', 'AQ%3d=', 'AQI=', '-_8=', 'AAAB'];
      for (final payload in [
        ...valid,
        '***',
        'AB==',
        'AAB=',
        'A=',
        'AA',
        'AAA=A',
      ]) {
        final data = parser
            .parse('<img src="DATA:image/png;BASE64,$payload">')
            .querySelector('img')!;
        final measured = novelRemoteImageGlitch(
          data,
          headers: const {},
          pageHeight: 500,
          measureOnly: true,
        ) as SizedBox?;
        final shown = novelRemoteImageGlitch(
          data,
          headers: const {},
          pageHeight: 500,
        ) as SizedBox?;
        expect(
          shown?.height,
          valid.contains(payload) ? 500 : null,
          reason: payload,
        );
        expect(measured?.height, shown?.height, reason: payload);
        expect(measured?.child, isNull);
        if (shown != null) {
          expect((shown.child as Image).image, isA<MemoryImage>());
        }
      }
    },
  );

  test('a paged illustration fills its page and measures without loading', () {
    final measured = novelRemoteImageGlitch(
      remote,
      headers: const {},
      pageHeight: 500,
      measureOnly: true,
    ) as SizedBox;
    expect(measured.height, 500);
    expect(measured.child, isNull);
    final shown = novelRemoteImageGlitch(
      remote,
      headers: const {'X-API-Key': 'k'},
      pageHeight: 500,
    ) as SizedBox;
    final image = shown.child as Image;
    expect(image.fit, BoxFit.contain);
    expect((image.image as CustomExtendedNetworkImageProvider).headers, {
      'X-API-Key': 'k',
    });
    final flowing =
        (novelRemoteImageGlitch(remote, headers: const {}) as Padding).child
            as Image;
    expect(flowing.fit, BoxFit.fitWidth);
  });

  testWidgets('the shared widget draws remote images only inside a scope', (
    tester,
  ) async {
    Widget? inside;
    Widget? outside;
    await tester.pumpWidget(
      Column(
        children: [
          Builder(
            builder: (context) {
              outside = novelScopedRemoteImageGlitch(context, remote);
              return const SizedBox();
            },
          ),
          NovelImageScopeGlitch(
            headers: const {'Authorization': 'Basic x'},
            child: Builder(
              builder: (context) {
                inside = novelScopedRemoteImageGlitch(context, remote);
                return const SizedBox();
              },
            ),
          ),
        ],
      ),
    );
    expect(outside, isNull);
    expect(
      (((inside as Padding).child as Image).image
              as CustomExtendedNetworkImageProvider)
          .headers,
      {'Authorization': 'Basic x'},
    );
  });
}
