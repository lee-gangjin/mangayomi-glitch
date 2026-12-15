import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mangayomi/glitch/providers/ocr_compute_units_glitch.dart';
import 'package:mangayomi/glitch/services/isolate_service_glitch.dart';
import 'package:mangayomi/glitch/services/translate/page_translate_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/model_store_glitch.dart';
import 'package:mangayomi/glitch/services/upscale/npu_prepare_glitch.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/utils/log/logger.dart';

const deviceOcrRevisionGlitch = 2;
double deviceOcrBlockMaxCharsGlitch = 96;
final deviceOcrModelModeGlitch = Platform.isAndroid ? 21 : 20;

bool deviceOcrMissingToldGlitch = false;
const deviceOcrPatchGlitch = 16;
const deviceOcrPatchesGlitch = 256;
const deviceOcrVisTokensGlitch = 128;
const deviceOcrCacheGlitch = 256;
const deviceOcrMaxTokensGlitch = 128;
const deviceOcrDetSizeGlitch = (width: 1088, height: 1536);

MethodChannel deviceOcrChannelGlitch = const MethodChannel('glitch/page_ocr');

bool deviceOcrPlatformGlitch =
    Platform.isIOS || Platform.isAndroid || Platform.isMacOS;

Future<bool>? _supported;

UpscaleModelStoreGlitch deviceOcrStoreGlitch = UpscaleModelStoreGlitch.instance;

DbWriteQueue deviceOcrTurnGlitch = DbWriteQueue();

bool _runningGlitch = false;

Future<T> _ocrTurnGlitch<T>(Future<T> Function() body, T Function() stalled) =>
    deviceOcrTurnGlitch.run(() {
      if (_runningGlitch) return stalled();
      _runningGlitch = true;
      return Future.sync(body)
          .whenComplete(() => _runningGlitch = false)
          .timeout(pageTranslationTimeoutGlitch, onTimeout: stalled);
    });

final deviceOcrBackendGlitch = ValueNotifier<String?>(null);

void Function(String line) deviceOcrLogGlitch = AppLogger.log;

Future<void> deviceOcrReportGlitch = Future.value();

class DeviceOcrCheckGlitch {
  const DeviceOcrCheckGlitch(this.asset, this.width, this.height, this.text);
  final String asset;
  final int width;
  final int height;
  final String text;
}

List<DeviceOcrCheckGlitch> deviceOcrChecksGlitch = const [
  DeviceOcrCheckGlitch('vertical.png', 64, 244, '大丈夫だよ'),
  DeviceOcrCheckGlitch('horizontal.png', 268, 64, '今から行くね'),
];

Future<Uint8List> Function(String asset) deviceOcrCheckBytesGlitch =
    (asset) async =>
        (await rootBundle.load('assets/ocr_check_glitch/$asset')).buffer
            .asUint8List();

final _htpGlitch = <String, bool>{};

Future<String> _loadGlitch(
  MethodChannel channel,
  DeviceOcrBundleGlitch bundle,
  String npu,
) async {
  final dir = bundle.dir;
  final backend = await _invokeLoadGlitch(
    channel,
    dir,
    npu,
    _htpGlitch[dir] ?? true,
  );
  final nova = RegExp(r'nova_prefill=(\w+)').firstMatch(backend)?.group(1);
  if (_htpGlitch.containsKey(dir) || nova == null || nova == 'cpu') {
    return backend;
  }
  final started = DateTime.now();
  final stages = <String, int>{};
  final got = <String>[];
  try {
    for (final check in deviceOcrChecksGlitch) {
      final file = File(
        '${Directory.systemTemp.path}/glitch_ocr_${check.asset}',
      );
      if (!await file.exists()) {
        await file.writeAsBytes(await deviceOcrCheckBytesGlitch(check.asset));
      }
      final lines = await _readCropsGlitch(
        channel,
        bundle,
        file.path,
        [
          [0, 0, check.width.toDouble(), check.height.toDouble()],
        ],
        stages,
        null,
      );
      got.add(lines.single.$1);
    }
  } catch (error) {
    got.add('$error');
  }
  final ok = listEquals(got, [for (final c in deviceOcrChecksGlitch) c.text]);
  final report =
      'check ${ok ? 'ok' : 'mismatch'} ${_sinceGlitch(started)} ms ${jsonEncode(got)} $stages';
  deviceOcrLogGlitch('[GlitchOcr] $backend $report');
  _htpGlitch[dir] = ok;
  if (ok) return backend;
  recordError(StateError('[GlitchOcr] $backend $report'), source: 'translate');
  return _invokeLoadGlitch(channel, dir, npu, false);
}

final _loadFailuresGlitch =
    <(String, String, bool, String, String), PlatformException>{};

Future<String> _invokeLoadGlitch(
  MethodChannel channel,
  String dir,
  String npu,
  bool htp,
) async {
  await OcrComputeUnitsGlitch.load();
  final units = OcrComputeUnitsGlitch.current;
  final decode = OcrComputeUnitsGlitch.decode;
  final key = (dir, npu, htp, units, decode);
  final failure = _loadFailuresGlitch[key];
  if (failure != null) throw failure;
  final args = {
    'dir': dir,
    'npu': npu,
    'htp': htp,
    'units': units,
    'decode': decode,
  };
  String backend;
  for (var attempt = 0; ; attempt++) {
    try {
      backend = await channel.invokeMethod<String?>('load', args) ?? 'coreml';
      break;
    } on PlatformException catch (error) {
      if (error.code != 'load') rethrow;
      if (attempt == 1) {
        _loadFailuresGlitch[key] = error;
        rethrow;
      }
      await Future<void>.delayed(const Duration(seconds: 5));
    }
  }
  deviceOcrBackendGlitch.value = backend;
  deviceOcrReportGlitch = _reportGlitch(channel);
  return backend;
}

Future<void> _reportGlitch(MethodChannel channel) async {
  if (deviceOcrLogGlitch == AppLogger.log && !AppLogger.enabledGlitch) return;
  try {
    final lines = await channel.invokeMethod<List>('report') ?? const [];
    for (final line in lines.cast<String>()) {
      deviceOcrLogGlitch('[GlitchOcr] $line');
    }
  } on MissingPluginException {
    return;
  } on PlatformException catch (error) {
    deviceOcrLogGlitch('[GlitchOcr] report ${error.message}');
  }
}

Future<bool> deviceOcrSupportedGlitch() => _supported ??= () async {
  if (!deviceOcrPlatformGlitch) return false;
  try {
    return await deviceOcrChannelGlitch.invokeMethod<bool>('supported') ??
        false;
  } on MissingPluginException {
    return false;
  } on PlatformException {
    return false;
  }
}();

Future<String?> _npuDirGlitch() async =>
    Platform.isAndroid ? await NpuPrepareGlitch.ready() : '';

Future<bool> deviceOcrReadyGlitch() async =>
    await deviceOcrSupportedGlitch() &&
    await _npuDirGlitch() != null &&
    await deviceOcrStoreGlitch.pathFor(deviceOcrModelModeGlitch) != null;

class DeviceOcrBundleGlitch {
  DeviceOcrBundleGlitch(this.dir, this.vocab, this.posGrid, this.config);
  final String dir;
  final List<String> vocab;
  final Float32List posGrid;
  final Map<String, dynamic> config;
  int get bos => config['bos'] as int;
  int get eos => config['eos'] as int;
  int get pad => config['pad'] as int;
  double get ropeOffset => (config['text_rope_offset'] as num).toDouble();

  static final _loaded = <String, DeviceOcrBundleGlitch>{};

  static Future<DeviceOcrBundleGlitch> load(String dir) async =>
      _loaded[dir] ??= DeviceOcrBundleGlitch(
        dir,
        (jsonDecode(await File('$dir/vocab.json').readAsString()) as List)
            .cast<String>(),
        (await File(
          '$dir/pos_embedding.bin',
        ).readAsBytes()).buffer.asFloat32List(),
        jsonDecode(await File('$dir/config.json').readAsString())
            as Map<String, dynamic>,
      );
}

Future<void> deviceOcrWarmUpGlitch() => _ocrTurnGlitch<void>(() async {
  if (!await deviceOcrSupportedGlitch()) return;
  final store = deviceOcrStoreGlitch;
  final dir = await store.acquire(deviceOcrModelModeGlitch);
  if (dir == null) return;
  try {
    final npu = await _npuDirGlitch();
    if (npu == null) return;
    await _loadGlitch(
      deviceOcrChannelGlitch,
      await DeviceOcrBundleGlitch.load(dir),
      npu,
    );
  } on PlatformException {
    return;
  } finally {
    store.release(deviceOcrModelModeGlitch);
  }
}, () {});

Future<List<TextBlockGlitch>> deviceRecognizePageGlitch(
  String path, {
  GlitchRequestCancellation? cancellation,
}) => _ocrTurnGlitch(() {
  cancellation?.throwIfCancelled();
  return _recognizePageGlitch(path, cancellation);
}, () => throw const HttpException('timeout'));

Future<List<TextBlockGlitch>> _recognizePageGlitch(
  String path,
  GlitchRequestCancellation? cancellation,
) async {
  final store = deviceOcrStoreGlitch;
  final dir = await store.acquire(deviceOcrModelModeGlitch);
  if (dir == null) throw const HttpException('ocr_model_missing');
  try {
    final bundle = await DeviceOcrBundleGlitch.load(dir);
    final channel = deviceOcrChannelGlitch;
    final npu = await _npuDirGlitch();
    if (npu == null) throw const HttpException('npu_not_prepared');
    final started = DateTime.now();
    final backend = await _loadGlitch(channel, bundle, npu);
    cancellation?.throwIfCancelled();
    final stages = <String, int>{'load': _sinceGlitch(started)};
    final mark = DateTime.now();
    final det = (await channel.invokeMethod<Map>('detect', {
      'source': path,
      'width': deviceOcrDetSizeGlitch.width,
      'height': deviceOcrDetSizeGlitch.height,
    }))!;
    cancellation?.throwIfCancelled();
    final width = det['width'] as int;
    final height = det['height'] as int;
    final rects = await compute(dbBoxesGlitch, (
      det['prob'] as Float32List,
      det['rw'] as int,
      det['rh'] as int,
      width,
      height,
    ));
    if (rects.length > 256) throw const HttpException('too_many_text_regions');
    stages['detect'] = _sinceGlitch(mark);
    final groups = groupOcrRectsGlitch(rects, width, height);
    final units = <(int, List<double>)>[];
    for (var g = 0; g < groups.length; g++) {
      final (rect, vertical, members) = groups[g];
      if (members.length == 1 ||
          blockReadableGlitch(vertical, [for (final m in members) rects[m]])) {
        units.add((g, rect));
      } else {
        for (final m in members) {
          units.add((g, rects[m]));
        }
      }
    }
    var steps = 0;
    final texts = List.generate(groups.length, (_) => <String>[]);
    for (var start = 0; start < units.length; start += 16) {
      cancellation?.throwIfCancelled();
      final batch = units.sublist(start, math.min(start + 16, units.length));
      final crops = <List<double>>[];
      for (final (_, r) in batch) {
        final pad = math.max(2.0, math.min(r[2] - r[0], r[3] - r[1]) * 0.08);
        crops.add([
          math.max(0, (r[0] - pad).floorToDouble()),
          math.max(0, (r[1] - pad).floorToDouble()),
          math.min(width.toDouble(), (r[2] + pad).ceilToDouble()),
          math.min(height.toDouble(), (r[3] + pad).ceilToDouble()),
        ]);
      }
      final read = await _readCropsGlitch(
        channel,
        bundle,
        path,
        crops,
        stages,
        cancellation,
      );
      for (var i = 0; i < batch.length; i++) {
        steps += read[i].$2;
        texts[batch[i].$1].add(read[i].$1);
      }
    }
    final blocks = <TextBlockGlitch>[
      for (var g = 0; g < groups.length; g++)
        if (texts[g].any((t) => t.trim().isNotEmpty))
          TextBlockGlitch(
            _normalizedGlitch(groups[g].$1, width, height),
            [
              for (final t in texts[g])
                if (t.trim().isNotEmpty) t.trim(),
            ].join('\n'),
            groups[g].$2,
          ),
    ];
    deviceOcrLogGlitch(
      '[GlitchOcr] $backend ${DateTime.now().difference(started).inMilliseconds} ms, ${rects.length} regions, ${blocks.length} blocks, ${units.length} prefills, $steps steps, $stages',
    );
    if (blocks.isEmpty) return const [];
    final plain = (await channel.invokeMethod<List>('plain', {
      'source': path,
      'rects': [
        for (final b in blocks)
          [
            (b.rect.left * width).floorToDouble(),
            (b.rect.top * height).floorToDouble(),
            (b.rect.right * width).ceilToDouble(),
            (b.rect.bottom * height).ceilToDouble(),
          ],
      ],
    }))!.cast<bool>();
    return [
      for (var i = 0; i < blocks.length; i++)
        TextBlockGlitch(
          blocks[i].rect,
          blocks[i].text,
          blocks[i].vertical,
          plain: plain[i],
        ),
    ];
  } finally {
    store.release(deviceOcrModelModeGlitch);
  }
}

Future<List<(String, int)>> _readCropsGlitch(
  MethodChannel channel,
  DeviceOcrBundleGlitch bundle,
  String path,
  List<List<double>> crops,
  Map<String, int> stages,
  GlitchRequestCancellation? cancellation,
) async {
  final sizes = <List<int>>[];
  final shapes = <(int, int)>[];
  for (final crop in crops) {
    final t = naflexTargetGlitch(
      (crop[3] - crop[1]).round(),
      (crop[2] - crop[0]).round(),
    );
    sizes.add([t.tw, t.th]);
    shapes.add((t.nh, t.nw));
  }
  var mark = DateTime.now();
  final pixels = (await channel.invokeMethod<List>('crops', {
    'source': path,
    'rects': crops,
    'sizes': sizes,
  }))!.cast<Uint8List>();
  stages['crops'] = (stages['crops'] ?? 0) + _sinceGlitch(mark);
  final out = <(String, int)>[];
  for (var i = 0; i < crops.length; i++) {
    cancellation?.throwIfCancelled();
    final (nh, nw) = shapes[i];
    mark = DateTime.now();
    final inputs = await compute(prefillInputsGlitch, (
      pixels[i],
      nh,
      nw,
      bundle.posGrid,
    ));
    stages['inputs'] = (stages['inputs'] ?? 0) + _sinceGlitch(mark);
    mark = DateTime.now();
    cancellation?.throwIfCancelled();
    var token = await channel.invokeMethod<int>('prefill', {
      ...inputs,
      'bos': bundle.bos,
    });
    stages['prefill'] = (stages['prefill'] ?? 0) + _sinceGlitch(mark);
    mark = DateTime.now();
    final tokens = <int>[];
    final valid = (nh + 1) ~/ 2 * ((nw + 1) ~/ 2);
    final mask = Float32List(deviceOcrCacheGlitch);
    for (var s = 0; s < valid; s++) {
      mask[s] = 1;
    }
    mask[deviceOcrVisTokensGlitch] = 1;
    var steps = 0;
    for (var step = 1; step < deviceOcrMaxTokensGlitch; step++) {
      cancellation?.throwIfCancelled();
      if (token == null || token == bundle.eos || token == bundle.pad) {
        break;
      }
      tokens.add(token);
      final slot = deviceOcrVisTokensGlitch + step;
      if (slot >= deviceOcrCacheGlitch) break;
      mask[slot] = 1;
      final (cos, sin) = ropeStepGlitch(step + bundle.ropeOffset);
      token = await channel.invokeMethod<int>('decode', {
        'token': token,
        'cos': cos,
        'sin': sin,
        'mask': mask,
        'slot': slot,
      });
      steps++;
    }
    stages['decode'] = (stages['decode'] ?? 0) + _sinceGlitch(mark);
    out.add((decodeTokensGlitch(bundle, tokens), steps));
  }
  return out;
}

int _sinceGlitch(DateTime mark) =>
    DateTime.now().difference(mark).inMilliseconds;

List<List<double>> dbBoxesGlitch(
  (Float32List, int, int, int, int) args, {
  double thresh = 0.3,
  double boxThresh = 0.5,
  double unclip = 1.6,
}) {
  final (prob, w, h, width, height) = args;
  final mask = Uint8List(w * h);
  for (var i = 0; i < w * h; i++) {
    if (prob[i] > thresh) mask[i] = 1;
  }
  final dilated = Uint8List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (mask[y * w + x] == 1 ||
          (x > 0 && mask[y * w + x - 1] == 1) ||
          (y > 0 && mask[(y - 1) * w + x] == 1) ||
          (x > 0 && y > 0 && mask[(y - 1) * w + x - 1] == 1)) {
        dilated[y * w + x] = 1;
      }
    }
  }
  final seen = Uint8List(w * h);
  final stack = Int32List(w * h);
  final cores = <List<double>>[];
  final boxes = <List<double>>[];
  for (var start = 0; start < w * h; start++) {
    if (dilated[start] == 0 || seen[start] == 1) continue;
    var top = 0;
    stack[top++] = start;
    seen[start] = 1;
    var x0 = w, y0 = h, x1 = -1, y1 = -1;
    while (top > 0) {
      final p = stack[--top];
      final px = p % w, py = p ~/ w;
      if (px < x0) x0 = px;
      if (px > x1) x1 = px;
      if (py < y0) y0 = py;
      if (py > y1) y1 = py;
      for (var dy = -1; dy <= 1; dy++) {
        for (var dx = -1; dx <= 1; dx++) {
          final nx = px + dx, ny = py + dy;
          if (nx < 0 || ny < 0 || nx >= w || ny >= h) continue;
          final n = ny * w + nx;
          if (dilated[n] == 1 && seen[n] == 0) {
            seen[n] = 1;
            stack[top++] = n;
          }
        }
      }
    }
    final bw = x1 - x0 + 1.0, bh = y1 - y0 + 1.0;
    if (math.min(bw, bh) < 3) continue;
    var sum = 0.0;
    for (var y = y0; y <= y1; y++) {
      for (var x = x0; x <= x1; x++) {
        sum += prob[y * w + x];
      }
    }
    final score = sum / (bw * bh);
    if (score < boxThresh) continue;
    final d = bw * bh * unclip / (2 * (bw + bh));
    final ex0 = x0 - d, ey0 = y0 - d, ex1 = x1 + 1 + d, ey1 = y1 + 1 + d;
    if (math.min(ex1 - ex0, ey1 - ey0) < 5) continue;
    cores.add([x0.toDouble(), y0.toDouble(), x1 + 1.0, y1 + 1.0]);
    boxes.add([ex0, ey0, ex1, ey1]);
    if (boxes.length > 1000) break;
  }
  for (var i = 0; i < boxes.length; i++) {
    for (var j = i + 1; j < boxes.length; j++) {
      final a = boxes[i], b = boxes[j], ca = cores[i], cb = cores[j];
      if (a[0] >= b[2] || b[0] >= a[2] || a[1] >= b[3] || b[1] >= a[3]) {
        continue;
      }
      for (var k = 0; k < 2; k++) {
        final o = 1 - k;
        if (ca[o] >= cb[o + 2] || cb[o] >= ca[o + 2]) continue;
        if (ca[k + 2] <= cb[k]) {
          final mid = (ca[k + 2] + cb[k]) / 2;
          a[k + 2] = math.min(a[k + 2], mid);
          b[k] = math.max(b[k], mid);
        } else if (cb[k + 2] <= ca[k]) {
          final mid = (cb[k + 2] + ca[k]) / 2;
          b[k + 2] = math.min(b[k + 2], mid);
          a[k] = math.max(a[k], mid);
        }
      }
    }
  }
  final sx = width / w, sy = height / h;
  return [
    for (final [ex0, ey0, ex1, ey1] in boxes)
      <double>[
        (ex0 * sx).clamp(0, width.toDouble()),
        (ey0 * sy).clamp(0, height.toDouble()),
        (ex1 * sx).clamp(0, width.toDouble()),
        (ey1 * sy).clamp(0, height.toDouble()),
      ],
  ].where((r) => r[2] - r[0] >= 3 && r[3] - r[1] >= 3).toList();
}

({int th, int tw, int nh, int nw}) naflexTargetGlitch(
  int height,
  int width, {
  int maxPatches = deviceOcrPatchesGlitch,
  int patch = deviceOcrPatchGlitch,
  int minPatches = 64,
  double maxScale = 4.0,
}) {
  (int, int) size(double scale) => (
    math.max(patch, (height * scale / patch).ceil() * patch),
    math.max(patch, (width * scale / patch).ceil() * patch),
  );
  double search(double lo, double hi, int limit) {
    while (hi - lo >= 1e-5) {
      final mid = 0.5 * (lo + hi);
      final (th, tw) = size(mid);
      if ((th ~/ patch) * (tw ~/ patch) <= limit) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  var scale = search(1e-5, maxScale, maxPatches);
  var (th, tw) = size(scale);
  if ((th ~/ patch) * (tw ~/ patch) < minPatches) {
    scale = search(scale, 100.0, math.min(minPatches, maxPatches));
    (th, tw) = size(scale);
  }
  return (th: th, tw: tw, nh: th ~/ patch, nw: tw ~/ patch);
}

Float32List _antialias(int out, int inSize) {
  final scale = inSize / out;
  final inv = scale > 1 ? 1 / scale : 1.0;
  final weights = Float32List(out * inSize);
  for (var i = 0; i < out; i++) {
    final center = scale * (i + 0.5);
    var sum = 0.0;
    for (var j = 0; j < inSize; j++) {
      final w = math.max(0.0, 1 - (j + 0.5 - center).abs() * inv);
      weights[i * inSize + j] = w;
      sum += w;
    }
    for (var j = 0; j < inSize; j++) {
      weights[i * inSize + j] /= math.max(sum, 1e-12);
    }
  }
  return weights;
}

Float32List posEmbedsGlitch(Float32List grid, int nh, int nw) {
  const d = 768;
  final side = math.sqrt(grid.length / d).round();
  final wh = _antialias(nh, side);
  final ww = _antialias(nw, side);
  final tmp = Float32List(nh * side * d);
  for (var i = 0; i < nh; i++) {
    for (var h = 0; h < side; h++) {
      final a = wh[i * side + h];
      if (a == 0) continue;
      for (var w = 0; w < side; w++) {
        final src = (h * side + w) * d;
        final dst = (i * side + w) * d;
        for (var k = 0; k < d; k++) {
          tmp[dst + k] += a * grid[src + k];
        }
      }
    }
  }
  final out = Float32List(deviceOcrPatchesGlitch * d);
  for (var i = 0; i < nh; i++) {
    for (var j = 0; j < nw; j++) {
      final dst = (i * nw + j) * d;
      for (var w = 0; w < side; w++) {
        final b = ww[j * side + w];
        if (b == 0) continue;
        final src = (i * side + w) * d;
        for (var k = 0; k < d; k++) {
          out[dst + k] += b * tmp[src + k];
        }
      }
    }
  }
  return out;
}

Map<String, Object> prefillInputsGlitch(
  (Uint8List, int, int, Float32List) args,
) {
  final (rgb, nh, nw, grid) = args;
  const p = deviceOcrPatchGlitch;
  const l = deviceOcrVisTokensGlitch;
  const n = deviceOcrPatchesGlitch;
  final pixels = Float32List(n * p * p * 3);
  final tw = nw * p;
  for (var i = 0; i < nh; i++) {
    for (var j = 0; j < nw; j++) {
      final base = (i * nw + j) * p * p * 3;
      for (var y = 0; y < p; y++) {
        for (var x = 0; x < p; x++) {
          final src = ((i * p + y) * tw + (j * p + x)) * 3;
          final dst = base + (y * p + x) * 3;
          for (var c = 0; c < 3; c++) {
            pixels[dst + c] = rgb[src + c] * (2 / 255) - 1;
          }
        }
      }
    }
  }
  final ho = (nh + 1) ~/ 2, wo = (nw + 1) ~/ 2;
  final lens = ho * wo;
  final unshuffle = Int32List(l * 4);
  final dw9 = Int32List(l * 9);
  final cf = Float32List(8 * l * l);
  final decMask = Float32List(l);
  final cos = Float32List(l * 32);
  final sin = Float32List(l * 32);
  final freqs = _ropeFreqs;
  final oy = List<int>.generate(l, (q) => q ~/ math.max(wo, 1));
  final ox = List<int>.generate(l, (q) => q % math.max(wo, 1));
  final rank = List<int>.generate(
    l,
    (q) => math.max(wo - 1 - ox[q], 0) * ho + oy[q],
  );
  for (var q = 0; q < l; q++) {
    final y0 = math.min(oy[q] * 2, nh - 1),
        y1 = math.min(oy[q] * 2 + 1, nh - 1);
    final x0 = math.min(ox[q] * 2, nw - 1),
        x1 = math.min(ox[q] * 2 + 1, nw - 1);
    unshuffle[q * 4] = y0 * nw + x0;
    unshuffle[q * 4 + 1] = y0 * nw + x1;
    unshuffle[q * 4 + 2] = y1 * nw + x0;
    unshuffle[q * 4 + 3] = y1 * nw + x1;
    final sy = [
      math.max(oy[q] - 1, 0),
      math.min(oy[q], ho - 1),
      math.min(oy[q] + 1, ho - 1),
    ];
    final sx = [
      math.max(ox[q] - 1, 0),
      math.min(ox[q], wo - 1),
      math.min(ox[q] + 1, wo - 1),
    ];
    for (var a = 0; a < 3; a++) {
      for (var b = 0; b < 3; b++) {
        dw9[q * 9 + a * 3 + b] = (sy[a] * math.max(wo, 1) + sx[b])
            .clamp(0, l - 1)
            .toInt();
      }
    }
    final valid = q < lens;
    decMask[q] = valid ? 0 : -10000;
    for (var k = 0; k < 16; k++) {
      final ay = valid ? oy[q] * freqs[k] : 0.0;
      final ax = valid ? ox[q] * freqs[k] : 0.0;
      cos[q * 32 + k] = math.cos(ay);
      sin[q * 32 + k] = math.sin(ay);
      cos[q * 32 + 16 + k] = math.cos(ax);
      sin[q * 32 + 16 + k] = math.sin(ax);
    }
  }
  for (var q = 0; q < l; q++) {
    final validQ = q < lens;
    for (var k = 0; k < l; k++) {
      final validK = k < lens;
      final horiz = (q >= k && validK) || (!validQ && k == 0);
      final vert = (rank[q] >= rank[k] && validK) || (!validQ && k == 0);
      for (var head = 0; head < 8; head++) {
        cf[(head * l + q) * l + k] = (head < 4 ? horiz : vert) ? 0 : -10000;
      }
    }
  }
  final visMask = Float32List(n);
  for (var i = nh * nw; i < n; i++) {
    visMask[i] = -10000;
  }
  return {
    'pixel_values': pixels,
    'pos_embeds': posEmbedsGlitch(grid, nh, nw),
    'vis_attn_mask': visMask,
    'unshuffle_idx': unshuffle,
    'dw_idx9': dw9,
    'cf_mask': cf,
    'dec_vis_mask': decMask,
    'bos_mask': Float32List(l + 1)..setRange(0, l, decMask),
    'cos_vis': cos,
    'sin_vis': sin,
  };
}

final _ropeFreqs = List<double>.generate(
  16,
  (i) => 1 / math.pow(10000, (2 * i) / 32),
);

(Float32List, Float32List) ropeStepGlitch(double t) {
  final cos = Float32List(32), sin = Float32List(32);
  for (var k = 0; k < 16; k++) {
    cos[k] = cos[16 + k] = math.cos(t * _ropeFreqs[k]);
    sin[k] = sin[16 + k] = math.sin(t * _ropeFreqs[k]);
  }
  return (cos, sin);
}

final _byteOfChar = () {
  final bytes = <int>[
    for (var b = '!'.codeUnitAt(0); b <= '~'.codeUnitAt(0); b++) b,
    for (var b = 0xA1; b <= 0xAC; b++) b,
    for (var b = 0xAE; b <= 0xFF; b++) b,
  ];
  final chars = [...bytes];
  var n = 0;
  for (var b = 0; b < 256; b++) {
    if (!bytes.contains(b)) {
      bytes.add(b);
      chars.add(256 + n++);
    }
  }
  return {for (var i = 0; i < bytes.length; i++) chars[i]: bytes[i]};
}();

String decodeTokensGlitch(DeviceOcrBundleGlitch bundle, List<int> tokens) {
  final bytes = <int>[];
  for (final id in tokens) {
    if (id < 4 || id >= bundle.vocab.length || id >= bundle.pad) continue;
    for (final rune in bundle.vocab[id].runes) {
      bytes.add(_byteOfChar[rune] ?? rune);
    }
  }
  return utf8.decode(bytes, allowMalformed: true).trim();
}

Rect _normalizedGlitch(List<double> r, int width, int height) => Rect.fromLTWH(
  r[0] / width,
  r[1] / height,
  (r[2] - r[0]) / width,
  (r[3] - r[1]) / height,
);

bool blockReadableGlitch(bool vertical, List<List<double>> members) {
  var chars = 0.0;
  for (final m in members) {
    final cross = vertical ? m[2] - m[0] : m[3] - m[1];
    final along = vertical ? m[3] - m[1] : m[2] - m[0];
    chars += along / cross;
  }
  return chars <= deviceOcrBlockMaxCharsGlitch;
}

List<(List<double>, bool, List<int>)> groupOcrRectsGlitch(
  List<List<double>> rects,
  int width,
  int height,
) {
  final groups = <(List<double>, bool, List<int>)>[
    for (var i = 0; i < rects.length; i++)
      (
        rects[i],
        rects[i][3] - rects[i][1] > (rects[i][2] - rects[i][0]) * 1.5,
        [i],
      ),
  ];
  groups.sort((a, b) {
    final c = (a.$2 ? 0 : 1).compareTo(b.$2 ? 0 : 1);
    if (c != 0) return c;
    return (a.$2 ? -a.$1[0] : a.$1[1]).compareTo(b.$2 ? -b.$1[0] : b.$1[1]);
  });
  var changed = true;
  while (changed) {
    changed = false;
    outer:
    for (var i = 0; i < groups.length; i++) {
      final (a, vertical, items) = groups[i];
      for (var j = i + 1; j < groups.length; j++) {
        final (b, otherVertical, otherItems) = groups[j];
        if (vertical != otherVertical) continue;
        final axis = vertical ? 1 : 0, cross = vertical ? 0 : 1;
        final overlap =
            math.min(a[axis + 2], b[axis + 2]) - math.max(a[axis], b[axis]);
        final length = math.min(a[axis + 2] - a[axis], b[axis + 2] - b[axis]);
        var thickness = double.infinity;
        for (final k in [...items, ...otherItems]) {
          thickness = math.min(
            thickness,
            rects[k][cross + 2] - rects[k][cross],
          );
        }
        final gap =
            math.max(a[cross], b[cross]) - math.min(a[cross + 2], b[cross + 2]);
        if (overlap < length * 0.6 ||
            gap > thickness * 0.6 ||
            gap < -thickness * 0.5) {
          continue;
        }
        final merged = [
          math.min(a[0], b[0]),
          math.min(a[1], b[1]),
          math.max(a[2], b[2]),
          math.max(a[3], b[3]),
        ];
        if ((merged[2] - merged[0]) * (merged[3] - merged[1]) >
            width * height * 0.12) {
          continue;
        }
        groups[i] = (merged, vertical, [...items, ...otherItems]);
        groups.removeAt(j);
        changed = true;
        break outer;
      }
    }
  }
  return [
    for (final (r, vertical, items) in groups)
      (
        r,
        vertical,
        [...items]..sort((p, q) {
          final a = rects[p], b = rects[q];
          final c = vertical ? (-a[0]).compareTo(-b[0]) : a[1].compareTo(b[1]);
          return c != 0
              ? c
              : vertical
              ? a[1].compareTo(b[1])
              : a[0].compareTo(b[0]);
        }),
      ),
  ];
}
