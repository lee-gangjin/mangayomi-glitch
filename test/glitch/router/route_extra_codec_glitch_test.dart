import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/router/route_extra_codec_glitch.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/library/library_screen.dart';

void main() {
  const codec = RouteExtraCodecGlitch();
  final source = Source(name: 'Src')..id = 7;
  setUp(
    () => RouteExtraCodecGlitch.sourceById = (id) => id == 7 ? source : null,
  );

  Object? roundTrip(Object? extra) =>
      codec.decode(jsonDecode(jsonEncode(codec.encode(extra))));

  test('route extras survive the JSON round trip go_router uses', () {
    final home = roundTrip((source, false)) as (Source?, bool);
    expect(home.$1?.id, 7);
    expect(home.$2, isFalse);
    final genre = roundTrip((source, 'Action')) as (Source?, String);
    expect((genre.$1?.id, genre.$2), (7, 'Action'));
    expect((roundTrip(source) as Source).id, 7);
    expect(roundTrip(ItemType.novel), ItemType.novel);
    expect(roundTrip(('q', ItemType.anime)), ('q', ItemType.anime));
    expect(roundTrip((true, 3)), (true, 3));
    expect((roundTrip(const LibrarySearch('x')) as LibrarySearch).query, 'x');
    expect(roundTrip(42), 42);
    expect(roundTrip({'k': 'v'}), {'k': 'v'});
    expect(roundTrip(null), isNull);
  });

  test('a source that is gone leaves the extra empty', () {
    final gone = Source(name: 'Gone')..id = 99;
    final home = roundTrip((gone, false)) as (Source?, bool);
    expect(home.$1, isNull);
    expect(roundTrip(Object()), isNull);
  });
}
