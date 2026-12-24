import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/main.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';

Future<void> settleDatabaseGlitch(WidgetTester tester) async {
  final deadline = DateTime.now().add(const Duration(seconds: 30));
  for (var round = 0; round < 8; round++) {
    var settled = false;
    await tester.runAsync(() async {
      unawaited(
        dbWriteQueue
            .run(() => isar.txn(() async {}))
            .then((_) => settled = true),
      );
    });
    while (!settled) {
      if (DateTime.now().isAfter(deadline)) {
        fail('The database is still busy after 30 seconds');
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 1)),
      );
      await tester.pump(const Duration(milliseconds: 10));
    }
  }
}
