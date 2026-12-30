import 'dart:async';

import 'package:flutter_html/flutter_html.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/novel/utils/novel_paginator.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('requests measure one chapter at a time in request order', (
    tester,
  ) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      ),
    );
    final order = <String>[];
    final controllers = <NovelPaginationControllerGlitch>[];
    await tester.runAsync(() async {
      final done = {'A': Completer<void>(), 'B': Completer<void>()};
      for (final name in done.keys) {
        final controller = NovelPaginationControllerGlitch();
        controllers.add(controller);
        controller.request(
          context: context,
          html: '<p>${'$name text ' * 40}</p>',
          width: 200,
          height: 300,
          pageBuilder: (html) {
            order.add(name);
            return Html(data: html);
          },
          onComplete: (_) => done[name]!.complete(),
        );
      }
      await Future.wait(done.values.map((c) => c.future))
          .timeout(const Duration(seconds: 20));
    });
    for (final controller in controllers) {
      controller.dispose();
    }
    expect(order.where((n) => n == 'B').length, greaterThan(1));
    expect(order, [
      ...order.where((n) => n == 'A'),
      ...order.where((n) => n == 'B'),
    ]);
    expect(tester.takeException(), isNull);
  });
}
