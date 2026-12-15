import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/eval/mihon/listing_page_glitch.dart';

void main() {
  test('the first listing page of a Mihon source is page 1', () {
    expect(mihonListingPageGlitch(1), 1);
    expect(mihonListingPageGlitch(2), 2);
    expect(mihonListingPageGlitch(0), 1);
  });

  test('popular and latest send the listing page unshifted', () {
    final service = File('lib/eval/mihon/service.dart').readAsStringSync();
    expect(service, isNot(contains('page + 1')));
    expect(
      '"page": mihonListingPageGlitch(page),'.allMatches(service).length,
      2,
    );
  });
}
