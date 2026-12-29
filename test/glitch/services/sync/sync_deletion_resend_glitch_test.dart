import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi_sync/mangayomi_sync.dart';

void main() {
  late int now;
  late SyncEngine engine;

  setUp(() {
    now = 1000000;
    engine = SyncEngine(MemorySyncStore(), clock: () => now);
  });

  Map<String, dynamic> manga(int updatedAt) => {
    'clientId': 1,
    'source': 'Demo',
    'link': '/title',
    'itemType': 'MANGA',
    'name': 'Title',
    'updatedAt': updatedAt,
  };

  const deletion = {
    'deleted': {
      'manga': [1],
    },
  };

  test('a deletion sent again changes nothing and is not announced twice', () {
    engine.handle({
      'manga': [manga(10)],
    });
    now += 10;
    engine.handle(deletion);
    final other = engine.handle({});
    expect((other['tombstones'] as Map)['manga'], [1]);

    now += 10;
    engine.handle(deletion);
    final later = engine.handle({'since': other['syncedAt']});
    expect((later['tombstones'] as Map)['manga'], isEmpty);
    expect(later['manga'], isEmpty);
  });

  test('a deletion sent again after another device brought the row back '
      'deletes it again', () {
    engine.handle({
      'manga': [manga(10)],
    });
    now += 10;
    engine.handle(deletion);

    now += 10;
    engine.handle({
      'manga': [manga(now)],
    });
    final other = engine.handle({});
    expect((other['manga'] as List).single['clientId'], 1);

    now += 10;
    engine.handle(deletion);
    final later = engine.handle({'since': other['syncedAt']});
    expect((later['tombstones'] as Map)['manga'], [1]);
    expect(engine.handle({})['manga'], isEmpty);
  });
}
