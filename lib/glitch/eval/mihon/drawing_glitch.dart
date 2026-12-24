import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

TextPainter _layout(Map row) {
  final width = (row['width'] as int).toDouble();
  final size = (row['size'] as num).toDouble();
  final height = (row['height'] as num).toDouble();
  final style = row['style'] as int;
  final text = row['text'] as String;
  if (!(width >= 1 &&
          width <= 4096 &&
          size >= 1 &&
          size <= 512 &&
          height >= .1 &&
          height <= 8) ||
      text.length > 16384) {
    throw const FormatException('Invalid Mihon layout');
  }
  final painter = TextPainter(
    textDirection: TextDirection.ltr,
    textAlign: switch (row['align']) {
      'ALIGN_CENTER' => TextAlign.center,
      'ALIGN_OPPOSITE' => TextAlign.end,
      _ => TextAlign.start,
    },
    textHeightBehavior: TextHeightBehavior(
      applyHeightToFirstAscent: row['pad'] == true,
      applyHeightToLastDescent: row['pad'] == true,
    ),
    text: TextSpan(
      text: text,
      style: TextStyle(
        fontSize: size,
        height: height,
        color: Color(row['color'] as int),
        fontFamily: switch (row['family']) {
          'SERIF' => 'serif',
          'MONOSPACE' => 'monospace',
          _ => null,
        },
        fontWeight: style.isOdd ? FontWeight.bold : FontWeight.normal,
        fontStyle: (style & 2) != 0 ? FontStyle.italic : FontStyle.normal,
      ),
    ),
  );
  try {
    painter.layout(minWidth: width, maxWidth: width);
    return painter;
  } catch (_) {
    painter.dispose();
    rethrow;
  }
}

Future<Uri> resolveDrawingGlitch(
  Uri original,
  Future<Map?> Function(List<int> heights, List<int>? background, Map? headers)
  evaluate,
) async {
  var first = await evaluate([], null, null);
  List<int>? dimensions;
  final background = first?['background'] as String?;
  final headers = first?["headers"] as Map?;
  if (background != null) {
    dimensions = await _bitmap(
      background,
      (descriptor) async => [descriptor.width, descriptor.height],
    );
    first = await evaluate([], dimensions, headers);
  }
  if (first == null) return original;
  final rows = first['layouts'] as List;
  if (rows.isEmpty || rows.length > 128) {
    throw const FormatException('Mihon layouts');
  }
  final heights = <int>[];
  for (final row in rows) {
    final painter = _layout(row);
    try {
      heights.add(painter.height.ceil());
    } finally {
      painter.dispose();
    }
  }
  final plan = await evaluate(heights, dimensions, headers);
  if (plan?['canvas'] == null ||
      jsonEncode(plan?['layouts']) != jsonEncode(rows)) {
    throw const FormatException('Mihon layout changed');
  }
  if (background != null) plan!['background'] = background;
  return Uri(
    scheme: 'mihon-drawing',
    path: base64Url.encode(utf8.encode(jsonEncode(plan))),
  );
}

Future<T> _bitmap<T>(
  String data,
  Future<T> Function(ui.ImageDescriptor) use,
) async {
  if (data.length > 2800000) throw const FormatException('Mihon image limit');
  final buffer = await ui.ImmutableBuffer.fromUint8List(base64Decode(data));
  try {
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    try {
      if (descriptor.width > 4096 ||
          descriptor.height > 12288 ||
          descriptor.width * descriptor.height > 16000000) {
        throw const FormatException('Mihon bitmap size');
      }
      return await use(descriptor);
    } finally {
      descriptor.dispose();
    }
  } finally {
    buffer.dispose();
  }
}

Future<Uint8List> drawMihonPageGlitch(String url) async {
  if (url.length > 4194304) throw const FormatException('Mihon drawing size');
  final plan =
      jsonDecode(utf8.decode(base64Url.decode(Uri.parse(url).path))) as Map;
  final data = plan['canvas'] as Map;
  final rows = plan['layouts'] as List;
  final width = data['width'] as int;
  final height = data['height'] as int;
  final commands = data['commands'] as List;
  if (rows.length > 128 ||
      commands.length > 128 ||
      width < 1 ||
      height < 1 ||
      width > 4096 ||
      height > 12288 ||
      width * height > 16000000) {
    throw const FormatException('Invalid Mihon drawing');
  }
  ui.Image? background;
  if (plan['background'] case final String data) {
    background = await _bitmap(data, (desc) async {
      final codec = await desc.instantiateCodec();
      try {
        return (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
    });
  }
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)
    ..drawColor(Color(data['color'] as int), BlendMode.src);
  try {
    for (final op in commands) {
      final x = (op[1] as num).toDouble();
      final y = (op[2] as num).toDouble();
      if (!(x.abs() <= 32768 && y.abs() <= 32768)) {
        throw const FormatException('Invalid Mihon position');
      }
      if (op[0] == null) {
        if (background == null) throw const FormatException('Mihon background');
        canvas.drawImage(background, Offset(x, y), Paint());
        continue;
      }
      final painter = _layout(rows[op[0] as int]);
      try {
        painter.paint(canvas, Offset(x, y));
      } finally {
        painter.dispose();
      }
    }
    return await encodeMihonPictureGlitch(
      recorder.endRecording(),
      width,
      height,
    );
  } finally {
    background?.dispose();
    if (recorder.isRecording) recorder.endRecording().dispose();
  }
}

Future<Uint8List> encodeMihonPictureGlitch(
  ui.Picture picture,
  int width,
  int height,
) async {
  try {
    final image = await picture.toImage(width, height);
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      if (bytes == null) throw StateError('Could not encode Mihon text');
      return Uint8List.sublistView(bytes);
    } finally {
      image.dispose();
    }
  } finally {
    picture.dispose();
  }
}
