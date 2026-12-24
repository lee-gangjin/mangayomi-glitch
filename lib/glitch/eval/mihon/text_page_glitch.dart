import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'drawing_glitch.dart';

bool isMihonTextPageGlitch(String url) =>
    url.startsWith('mihon-drawing:') ||
    url.startsWith('http://tachiyomi-lib-textinterceptor/');

Future<Uint8List> mihonTextPageGlitch(String url) async {
  if (url.startsWith('mihon-drawing:')) return drawMihonPageGlitch(url);
  if (!isMihonTextPageGlitch(url) || url.length > 24576) {
    throw const FormatException('Invalid Mihon text page');
  }
  final parts = Uri.parse(url).pathSegments;
  if (parts.length != 2 || parts.last.trim().isEmpty) {
    throw const FormatException('Missing Mihon text');
  }
  const width = 1000;
  const margin = 60.0;
  final text = TextPainter(
    textDirection: TextDirection.ltr,
    text: TextSpan(
      style: const TextStyle(
        fontSize: width / 28,
        height: 1.4,
        color: Colors.black,
      ),
      children: [
        if (parts.first.isNotEmpty)
          TextSpan(
            text: '${parts.first}\n\n',
            style: const TextStyle(
              fontSize: width / 22,
              fontWeight: FontWeight.bold,
            ),
          ),
        TextSpan(text: parts.last),
      ],
    ),
  );
  try {
    text.layout(maxWidth: width - 2 * margin);
    final height = (text.height + 2 * margin).ceil();
    if (height > 4096) throw const FormatException('Mihon text page too long');
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..drawColor(Colors.white, BlendMode.src);
    text.paint(canvas, const Offset(margin, margin));
    return await encodeMihonPictureGlitch(
      recorder.endRecording(),
      width,
      height,
    );
  } finally {
    text.dispose();
  }
}
