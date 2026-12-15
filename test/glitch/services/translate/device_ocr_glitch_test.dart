import 'dart:io';
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/services/isolate_service_glitch.dart';
import 'package:mangayomi/glitch/services/translate/device_ocr_glitch.dart';

import 'device_ocr_fake_glitch.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('naflex target sizes match the Nova reference', () {
    expect(naflexTargetGlitch(40, 300), (th: 96, tw: 672, nh: 6, nw: 42));
    expect(naflexTargetGlitch(300, 40), (th: 672, tw: 96, nh: 42, nw: 6));
    expect(naflexTargetGlitch(100, 100), (th: 256, tw: 256, nh: 16, nw: 16));
    expect(naflexTargetGlitch(20, 600), (th: 48, tw: 1360, nh: 3, nw: 85));
    expect(naflexTargetGlitch(16, 16), (th: 128, tw: 128, nh: 8, nw: 8));
  });

  test('prefill inputs reproduce the reference index tables and masks', () {
    const nh = 3, nw = 5;
    final rgb = Uint8List(nw * 16 * nh * 16 * 3);
    final grid = Float32List(256 * 768);
    final inputs = prefillInputsGlitch((rgb, nh, nw, grid));
    final unshuffle = inputs['unshuffle_idx'] as Int32List;
    expect(unshuffle.sublist(0, 12), [0, 1, 5, 6, 2, 3, 7, 8, 4, 4, 9, 9]);
    final dw9 = inputs['dw_idx9'] as Int32List;
    expect(dw9.sublist(0, 18), [
      0,
      0,
      1,
      0,
      0,
      1,
      3,
      3,
      4,
      0,
      1,
      2,
      0,
      1,
      2,
      3,
      4,
      5,
    ]);
    final cf = inputs['cf_mask'] as Float32List;
    const l = deviceOcrVisTokensGlitch;
    int zeros(int head) => cf
        .sublist(head * l * l, (head + 1) * l * l)
        .where((v) => v == 0)
        .length;
    expect(
      [for (var h = 0; h < 8; h++) zeros(h)],
      [753, 753, 753, 753, 748, 748, 748, 748],
    );
    List<int> row(int head, int q) => [
      for (var k = 0; k < l; k++)
        if (cf[(head * l + q) * l + k] == 0) k,
    ];
    expect(row(0, 1), [0, 1]);
    expect(row(4, 1), [1, 2, 5]);
    expect(row(0, 100), [0, 1, 2, 3, 4, 5]);
    final decMask = inputs['dec_vis_mask'] as Float32List;
    expect(decMask.where((v) => v == 0).length, 6);
    expect((inputs['bos_mask'] as Float32List).where((v) => v == 0).length, 7);
    expect(
      (inputs['vis_attn_mask'] as Float32List).where((v) => v == 0).length,
      15,
    );
    final cos = inputs['cos_vis'] as Float32List;
    expect(cos.sublist(32, 36), [1.0, 1.0, 1.0, 1.0]);
    expect(cos[32 + 16], closeTo(0.5403, 1e-4));
    expect(cos[32 + 17], closeTo(0.8460, 1e-4));
    expect((inputs['pixel_values'] as Float32List).length, 256 * 768);
    expect((inputs['pixel_values'] as Float32List)[0], -1);
  });

  test('db post-process expands and rescales text regions', () {
    const w = 64, h = 64;
    final prob = Float32List(w * h);
    for (var y = 10; y < 20; y++) {
      for (var x = 8; x < 40; x++) {
        prob[y * w + x] = 0.9;
      }
    }
    for (var y = 40; y < 41; y++) {
      for (var x = 50; x < 60; x++) {
        prob[y * w + x] = 0.9;
      }
    }
    final boxes = dbBoxesGlitch((prob, w, h, 128, 128));
    expect(boxes, hasLength(1));
    final box = boxes.single;
    expect(box[0], lessThan(8 * 2));
    expect(box[1], lessThan(10 * 2));
    expect(box[2], greaterThan(40 * 2));
    expect(box[3], greaterThan(20 * 2));
    expect(box[2], lessThan(64 * 2));
  });

  test('neighbouring text regions stop at the midpoint between them', () {
    const w = 64, h = 64;
    final prob = Float32List(w * h);
    for (var y = 5; y < 56; y++) {
      for (var x = 10; x < 18; x++) {
        prob[y * w + x] = 0.9;
      }
      for (var x = 22; x < 30; x++) {
        prob[y * w + x] = 0.9;
      }
    }
    final boxes = dbBoxesGlitch((prob, w, h, 128, 128))
      ..sort((a, b) => a[0].compareTo(b[0]));
    expect(boxes, hasLength(2));
    expect(boxes[0][2], closeTo(41, 1e-6));
    expect(boxes[1][0], closeTo(41, 1e-6));
    expect(boxes[0][0], lessThan(20));
    expect(boxes[1][2], greaterThan(60));
    expect(boxes[0][1], lessThan(10));
  });

  test(
    'vertical columns group right to left and horizontal lines top down',
    () {
      final groups = groupOcrRectsGlitch(
        [
          [100.0, 10.0, 120.0, 200.0],
          [76.0, 12.0, 96.0, 198.0],
          [400.0, 400.0, 600.0, 420.0],
          [402.0, 424.0, 598.0, 444.0],
          [700.0, 700.0, 720.0, 710.0],
        ],
        1000,
        1000,
      );
      expect(groups, hasLength(3));
      expect(groups[0].$2, isTrue);
      expect(groups[0].$3, [0, 1]);
      expect(groups[0].$1[0], 76.0);
      expect(groups[1].$2, isFalse);
      expect(groups[1].$3, [2, 3]);
      expect(groups[2].$3, [4]);
    },
  );

  test('a block is read at once unless it is too long for one decode', () {
    final columns = [
      [100.0, 10.0, 140.0, 400.0],
      [50.0, 10.0, 90.0, 400.0],
    ];
    expect(blockReadableGlitch(true, columns), isTrue);
    final tall = [
      for (var i = 0; i < 12; i++)
        [1000.0 - i * 40, 0.0, 1030.0 - i * 40, 1400.0],
    ];
    expect(blockReadableGlitch(true, tall), isFalse);
    final rows = [
      for (var i = 0; i < 5; i++) [0.0, i * 30.0, 500.0, i * 30.0 + 20],
    ];
    expect(blockReadableGlitch(false, rows), isFalse);
    expect(blockReadableGlitch(false, rows.sublist(0, 3)), isTrue);
  });

  test(
    'grouped regions are read with one prefill, lines with one each',
    () async {
      final fake = await DeviceOcrFakeGlitch.install();
      addTearDown(fake.uninstall);
      fake.regions = 2;
      fake.size = 1024;
      final blocks = await deviceRecognizePageGlitch(
        '${fake.root.path}/p0.png',
      );
      expect(blocks.single.text, 'p0');
      expect(fake.calls.where((c) => c == 'prefill').length, 1);
      deviceOcrBlockMaxCharsGlitch = 0;
      addTearDown(() => deviceOcrBlockMaxCharsGlitch = 96);
      fake.calls.clear();
      final lines = await deviceRecognizePageGlitch('${fake.root.path}/p0.png');
      expect(lines.single.text, 'p0\np0');
      expect(lines.single.rect, blocks.single.rect);
      expect(fake.calls.where((c) => c == 'prefill').length, 2);
    },
  );

  test('byte-level tokens decode to text and skip special ids', () {
    final vocab = List<String>.filled(16003, '');
    vocab[10] = 'ã';
    vocab[11] = 'ģ';
    vocab[12] = 'Ĥ';
    vocab[13] = 'Ġhi';
    final bundle = DeviceOcrBundleGlitch('', vocab, Float32List(0), {
      'bos': 16001,
      'eos': 16002,
      'pad': 16000,
      'text_rope_offset': 64.0,
    });
    expect(decodeTokensGlitch(bundle, [2, 10, 11, 12, 13, 16002]), 'あ hi');
    expect(jsonEncode(decodeTokensGlitch(bundle, [16001, 3])), '""');
  });

  test(
    'pages are recognized one at a time and a cancelled wait never starts',
    () async {
      final fake = await DeviceOcrFakeGlitch.install();
      addTearDown(fake.uninstall);
      fake.gates['p0.png'] = Completer<void>();
      final first = deviceRecognizePageGlitch('${fake.root.path}/p0.png');
      final cancellation = GlitchRequestCancellation();
      final second = deviceRecognizePageGlitch(
        '${fake.root.path}/p1.png',
        cancellation: cancellation,
      );
      final third = deviceRecognizePageGlitch('${fake.root.path}/p2.png');
      for (var i = 0; i < 500 && fake.detected.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(fake.detected, ['p0.png']);
      cancellation.cancel();
      fake.gates['p0.png']!.complete();
      expect((await first).single.text, 'p0');
      await expectLater(second, throwsA(isA<GlitchRequestCancelled>()));
      expect((await third).single.text, 'p2');
      expect(fake.detected, ['p0.png', 'p2.png']);
      expect(fake.interleaved, 0);
    },
  );

  test(
    'a stalled prefill rejects waiting and new pages until it returns',
    () async {
      final fake = await DeviceOcrFakeGlitch.install();
      addTearDown(fake.uninstall);
      final gate = fake.gates['prefill'] = Completer<void>();
      final cancellation = GlitchRequestCancellation();
      void Function()? expire;
      final failed = <int>[];
      Future<void> read(int i) async {
        try {
          await deviceRecognizePageGlitch(
            '${fake.root.path}/p$i.png',
            cancellation: i == 0 ? cancellation : null,
          );
        } on HttpException catch (error) {
          expect(error.message, 'timeout');
          failed.add(i);
        } on GlitchRequestCancelled {
          expect(i, 0);
        }
      }

      await runZoned(
        () async {
          final first = read(0);
          while (!fake.calls.contains('prefill')) {
            await Future<void>.delayed(const Duration(milliseconds: 5));
          }
          final second = read(1);
          cancellation.cancel();
          expire?.call();
          await Future<void>.delayed(Duration.zero);
          final third = read(2);
          await Future<void>.delayed(Duration.zero);
          final stalled = List.of(failed);
          gate.complete();
          await Future.wait([first, second, third]);
          expect(stalled, unorderedEquals([0, 1, 2]));
          expect(fake.detected, ['p0.png']);
          expect(fake.calls, isNot(contains('decode')));
          await Future<void>.delayed(Duration.zero);
          await read(3);
          expect(fake.detected, ['p0.png', 'p3.png']);
        },
        zoneSpecification: ZoneSpecification(
          createTimer: (self, parent, zone, duration, callback) {
            final timer = parent.createTimer(zone, duration, callback);
            if (duration == const Duration(minutes: 3)) {
              expire = () {
                timer.cancel();
                zone.run(callback);
              };
            }
            return timer;
          },
        ),
      );
    },
  );

  group('Android HTP self-check', () {
    late DeviceOcrFakeGlitch fake;
    setUp(() async {
      fake = await DeviceOcrFakeGlitch.install();
      fake.backend = 'det=qnn nova_prefill=qnn nova_decode=qnn';
      deviceOcrChecksGlitch = const [
        DeviceOcrCheckGlitch('c.png', 32, 32, 'p3'),
      ];
      deviceOcrCheckBytesGlitch = (_) async => Uint8List(0);
      File('${fake.root.path}/p0.png').writeAsBytesSync([]);
    });
    tearDown(() async {
      deviceOcrChecksGlitch = const [
        DeviceOcrCheckGlitch('vertical.png', 64, 244, '大丈夫だよ'),
        DeviceOcrCheckGlitch('horizontal.png', 268, 64, '今から行くね'),
      ];
      await fake.uninstall();
    });

    test('a matching check keeps Nova on the NPU and runs once', () async {
      fake.checkToken = 17;
      await deviceOcrWarmUpGlitch();
      expect(fake.calls, [
        'load',
        'crops glitch_ocr_c.png',
        'prefill',
        'decode',
      ]);
      fake.calls.clear();
      final blocks = await deviceRecognizePageGlitch(
        '${fake.root.path}/p0.png',
      );
      expect(blocks.single.text, 'p0');
      expect(fake.loads, [true, true]);
      expect(fake.calls.where((c) => c.contains('glitch_ocr_')), isEmpty);
    });

    test(
      'a mismatching check moves Nova to the CPU and is remembered',
      () async {
        fake.checkToken = 19;
        final blocks = await deviceRecognizePageGlitch(
          '${fake.root.path}/p0.png',
        );
        expect(blocks.single.text, 'p0');
        expect(fake.calls.take(5), [
          'load',
          'crops glitch_ocr_c.png',
          'prefill',
          'decode',
          'load',
        ]);
        expect(fake.loads, [true, false]);
        fake.calls.clear();
        await deviceRecognizePageGlitch('${fake.root.path}/p0.png');
        expect(fake.loads, [true, false, false]);
        expect(fake.calls.where((c) => c.contains('glitch_ocr_')), isEmpty);
      },
    );

    test('a failing check also moves Nova to the CPU', () async {
      fake.checkError = true;
      final blocks = await deviceRecognizePageGlitch(
        '${fake.root.path}/p0.png',
      );
      expect(blocks.single.text, 'p0');
      expect(fake.loads, [true, false]);
    });
  });
}
