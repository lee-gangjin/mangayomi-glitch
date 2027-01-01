import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/download_plan_glitch.dart';
import 'package:mangayomi/models/page.dart';
import 'package:mangayomi/services/download_manager/download_receipt_glitch.dart';

void main() {
  test(
    'plans round trip ordered URLs and headers; reject foreign or unsafe plans',
    () {
      final plan = DownloadPlan(
        identity: 'chapter',
        kind: 'images',
        pages: [
          PageUrl(
            'https://example.com/1',
            headers: {'Referer': 'https://example.com'},
          ),
          PageUrl('https://example.com/2'),
        ],
      );
      final restored = DownloadPlan.decode(plan.encode(), identity: 'chapter')!;
      expect(restored.pages.map((p) => p.url), plan.pages.map((p) => p.url));
      expect(restored.pages.first.headers, plan.pages.first.headers);
      expect(DownloadPlan.decode(plan.encode(), identity: 'other'), null);
      for (final bad in ['../outside', '/absolute']) {
        plan.pages.first.fileName = bad;
        expect(DownloadPlan.decode(plan.encode(), identity: 'chapter'), null);
      }
      plan.pages.first.fileName = null;
      plan.pages.first.url = 'file:///private/data';
      expect(DownloadPlan.decode(plan.encode(), identity: 'chapter'), null);
      expect(DownloadPlan.decode('{broken', identity: 'chapter'), null);
    },
  );

  test(
    'receipts reject partial, changed URL, missing and truncated files',
    () async {
      final dir = await Directory.systemTemp.createTemp('download-receipt');
      addTearDown(() => dir.delete(recursive: true));
      final page = PageUrl(
        'https://example.com/1',
        fileName: '${dir.path}/0001',
      );
      final file = await File('${page.fileName}.png')
          .writeAsBytes([1, 2, 3, 4]);
      expect(verifiedDownloadFile(page, file), false);
      await writeDownloadReceipt(page, file, extension: '.png');
      expect(verifiedDownloadFile(page, file), true);
      page.url = 'https://example.com/reordered';
      expect(verifiedDownloadFile(page, file), false);
      page.url = 'https://example.com/1';
      await file.writeAsBytes([1]);
      expect(verifiedDownloadFile(page, file), false);
      await file.delete();
      expect(verifiedDownloadFile(page, file), false);
      expect(
        validDownloadImage(Uint8List.fromList('<html>denied</html>'.codeUnits)),
        false,
      );
    },
  );
}
