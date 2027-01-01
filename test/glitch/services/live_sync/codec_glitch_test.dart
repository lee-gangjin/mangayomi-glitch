import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/live_sync/account_glitch.dart';
import 'package:mangayomi/services/live_sync/codec_glitch.dart';

void main() {
  final file = File(
    'test/glitch/services/live_sync/identity_vectors_glitch.json',
  );
  final cases = (jsonDecode(file.readAsStringSync())['cases'] as List)
      .cast<Map<String, dynamic>>();
  final refused = throwsA(
    isA<LiveSyncErrorGlitch>().having(
      (error) => error.code,
      'code',
      'invalid_identity',
    ),
  );

  test('the vectors are the copy the server tests pin', () {
    expect(
      sha256.convert(file.readAsBytesSync()).toString(),
      '79371a19080ea61c6c7fab9e97a2032c45a8bf68dcd3af7493245206f3279bc5',
    );
  });

  test('server strict and lenient forms equal the server vectors', () {
    expect(cases.length, greaterThan(400));
    for (final item in cases) {
      final raw = item['raw'] as String;
      final lenient = item['lenient'] as String?;
      expect(serverLiveSyncURLGlitch(raw), item['strict'], reason: raw);
      expect(lenientLiveSyncURLGlitch(raw), lenient, reason: raw);
      if (lenient != null) {
        expect(lenientLiveSyncURLGlitch(lenient), lenient, reason: raw);
      }
    }
  });

  test('an address app 0.9.445 accepted keeps its key in both modes', () {
    var kept = 0;
    var admitted = 0;
    for (final item in cases) {
      final raw = item['raw'] as String;
      final before = item['app_0_9_445'] as String?;
      final lenient = item['lenient'] as String?;
      expect(legacyLiveSyncURLGlitch(raw), before, reason: raw);
      if (before != null) {
        kept++;
        expect(normalizeLiveSyncURLGlitch(raw), before, reason: raw);
        expect(
          normalizeLiveSyncURLGlitch(raw, lenient: true),
          before,
          reason: raw,
        );
        continue;
      }
      expect(() => normalizeLiveSyncURLGlitch(raw), refused, reason: raw);
      if (lenient == null) {
        expect(
          () => normalizeLiveSyncURLGlitch(raw, lenient: true),
          refused,
          reason: raw,
        );
        continue;
      }
      admitted++;
      expect(
        normalizeLiveSyncURLGlitch(raw, lenient: true),
        lenient,
        reason: raw,
      );
      expect(
        normalizeLiveSyncURLGlitch(lenient, lenient: true),
        lenient,
        reason: raw,
      );
    }
    expect(kept, greaterThan(340));
    expect(admitted, greaterThan(130));
  });

  test('an entity sent to a device without support is one it accepts', () {
    var hidden = 0;
    for (final item in cases) {
      final lenient = item['lenient'] as String?;
      if (lenient == null) continue;
      if (item['hidden'] == true) {
        hidden++;
      } else {
        expect(legacyLiveSyncURLGlitch(lenient), isNotNull, reason: lenient);
      }
    }
    expect(hidden, greaterThan(40));
  });

  test('empty and over-long addresses are still refused', () {
    for (final raw in ['', 'a' * 4097, 'x${'%' * 2000}']) {
      expect(lenientLiveSyncURLGlitch(raw), isNull);
      expect(() => normalizeLiveSyncURLGlitch(raw, lenient: true), refused);
    }
  });
}
