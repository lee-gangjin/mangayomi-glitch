import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'package:html/parser.dart' as html;

enum SubtitleTranslationModeGlitch { off, translated, bilingual }

class SubtitleCueGlitch {
  SubtitleCueGlitch(
    this.id,
    this.start,
    this.end,
    this.text,
    this.line,
    this.last, {
    this.prefix = '',
    required this.ass,
  });

  final String id, text, prefix;
  final Duration start, end;
  final int line, last;
  final bool ass;

  late final List<String> _tokens = _split();
  late final List<int> _positions = [
    for (var i = 0; i < _tokens.length; i++)
      if (i.isEven && _tokens[i].trim().isNotEmpty) i,
  ];

  List<String> _split() {
    if (ass && RegExp(r'\\p[1-9]').hasMatch(text)) return ['', text];
    final pattern = ass
        ? RegExp(r'\{[^}]*\}|\\[Nnh]|\n')
        : RegExp(r'<[^>]*>|\n');
    final tokens = <String>[];
    var offset = 0;
    for (final match in pattern.allMatches(text)) {
      tokens.add(text.substring(offset, match.start));
      tokens.add(match.group(0)!);
      offset = match.end;
    }
    tokens.add(text.substring(offset));
    return tokens;
  }

  List<String> get segments => [
    for (final i in _positions)
      ass
          ? _tokens[i].trim()
          : html.parseFragment(_tokens[i].trim()).text ?? '',
  ];

  String translated(List<String> segments) {
    if (segments.length != _positions.length) {
      throw const FormatException('subtitle_segments');
    }
    final tokens = List.of(_tokens);
    for (var i = 0; i < segments.length; i++) {
      final original = tokens[_positions[i]];
      var value = segments[i].trim();
      if (value.isEmpty || value.length > 16384) {
        throw const FormatException('subtitle_segments');
      }
      value = ass
          ? value
                .replaceAll(r'\', '＼')
                .replaceAll('{', '｛')
                .replaceAll('}', '｝')
                .replaceAll('\n', r'\N')
                .replaceAll('\r', '')
          : const HtmlEscape(HtmlEscapeMode.element)
                .convert(value)
                .replaceAll('\n', ' ')
                .replaceAll('\r', ' ');
      tokens[_positions[i]] =
          '${RegExp(r"^\s*").stringMatch(original)!}$value${RegExp(r"\s*$").stringMatch(original)!}';
    }
    return tokens.join();
  }
}

class SubtitleDocumentGlitch {
  SubtitleDocumentGlitch._(this.lines, this.cues, this.extension);
  final List<String> lines;
  final List<SubtitleCueGlitch> cues;
  final String extension;
  late final _ordered = List<SubtitleCueGlitch>.of(cues)
    ..sort((a, b) => a.start.compareTo(b.start));

  factory SubtitleDocumentGlitch.decoded(List<dynamic> rows) {
    final cues = <SubtitleCueGlitch>[];
    for (final row in rows) {
      if (row is! Map || row['text'] is! String) continue;
      final start = row['start'], end = row['end'];
      final text = row['text'] as String;
      if (start is! num ||
          end is! num ||
          !start.isFinite ||
          !end.isFinite ||
          start < 0 ||
          end <= start ||
          text.trim().isEmpty ||
          text.length > 16384) {
        continue;
      }
      final begin = Duration(microseconds: (start * 1000000).round());
      final finish = Duration(microseconds: (end * 1000000).round());
      cues.add(
        SubtitleCueGlitch(
          sha256
              .convert(
                utf8.encode(
                  jsonEncode([
                    begin.inMicroseconds,
                    finish.inMicroseconds,
                    text,
                  ]),
                ),
              )
              .toString(),
          begin,
          finish,
          const HtmlEscape(HtmlEscapeMode.element).convert(text),
          cues.length,
          cues.length,
          ass: false,
        ),
      );
    }
    return SubtitleDocumentGlitch._([], cues, 'srt');
  }

  String renderDecoded(Map<String, String> translations) {
    String time(Duration value) =>
        '${value.inHours.toString().padLeft(2, '0')}:'
        '${(value.inMinutes % 60).toString().padLeft(2, '0')}:'
        '${(value.inSeconds % 60).toString().padLeft(2, '0')},'
        '${(value.inMilliseconds % 1000).toString().padLeft(3, '0')}';
    return [
      for (final (index, cue) in cues.indexed)
        if (translations[cue.id] case final text?)
          '${index + 1}\n${time(cue.start)} --> ${time(cue.end)}\n$text\n',
    ].join('\n');
  }

  factory SubtitleDocumentGlitch.parse(String source) {
    if (utf8.encode(source).length > 4 * 1024 * 1024) {
      throw const FormatException('subtitle_too_large');
    }
    final lines = source
        .replaceFirst('\ufeff', '')
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .split('\n');
    final ass = lines.any((line) => line.trim().toLowerCase() == '[events]');
    final cues = <SubtitleCueGlitch>[];
    if (ass) {
      var events = false;
      List<String> fields = [];
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        if (line.trim().startsWith('[')) {
          events = line.trim().toLowerCase() == '[events]';
        }
        if (!events) continue;
        if (line.toLowerCase().startsWith('format:')) {
          fields = line
              .substring(line.indexOf(':') + 1)
              .split(',')
              .map((v) => v.trim().toLowerCase())
              .toList();
        }
        if (!line.toLowerCase().startsWith('dialogue:')) continue;
        if (fields.isEmpty ||
            fields.last != 'text' ||
            !fields.contains('start') ||
            !fields.contains('end')) {
          throw const FormatException('subtitle_format');
        }
        final start = line.indexOf(':') + 1;
        var end = start;
        final values = <String>[];
        for (var field = 0; field < fields.length - 1; field++) {
          final comma = line.indexOf(',', end);
          if (comma < 0) throw const FormatException('subtitle_format');
          values.add(line.substring(end, comma));
          end = comma + 1;
        }
        final begin = subtitleTimeGlitch(values[fields.indexOf('start')]);
        final finish = subtitleTimeGlitch(values[fields.indexOf('end')]);
        if (finish < begin) throw const FormatException('subtitle_time');
        if (finish == begin) continue;
        cues.add(
          SubtitleCueGlitch(
            'ass:$i',
            begin,
            finish,
            line.substring(end),
            i,
            i,
            prefix: line.substring(0, end),
            ass: true,
          ),
        );
      }
    } else {
      final time = RegExp(
        r'^\s*((?:\d+:)?\d{2}:\d{2}[.,]\d{3})\s+-->\s+((?:\d+:)?\d{2}:\d{2}[.,]\d{3})(?:\s.*)?$',
      );
      for (var i = 0; i < lines.length; i++) {
        if (lines[i].startsWith('NOTE') ||
            lines[i] == 'STYLE' ||
            lines[i] == 'REGION') {
          while (i < lines.length && lines[i].trim().isNotEmpty) {
            i++;
          }
          continue;
        }
        final match = time.firstMatch(lines[i]);
        if (match == null) continue;
        final begin = subtitleTimeGlitch(match[1]!);
        final end = subtitleTimeGlitch(match[2]!);
        if (end <= begin) throw const FormatException('subtitle_time');
        final first = i + 1;
        var last = first;
        while (last < lines.length && lines[last].trim().isNotEmpty) {
          last++;
        }
        if (last == first) continue;
        final id = i > 0 && lines[i - 1].trim().isNotEmpty
            ? lines[i - 1]
            : '$i';
        cues.add(
          SubtitleCueGlitch(
            '$id:$i',
            begin,
            end,
            lines.sublist(first, last).join('\n'),
            first,
            last - 1,
            ass: false,
          ),
        );
        i = last;
      }
    }
    if (cues.isEmpty || cues.length > 10000) {
      throw const FormatException('subtitle_format');
    }
    return SubtitleDocumentGlitch._(
      lines,
      cues,
      ass
          ? 'ass'
          : lines.first.trim().startsWith('WEBVTT')
          ? 'vtt'
          : 'srt',
    );
  }

  List<SubtitleCueGlitch> window(Duration position, {int ahead = 8}) {
    final ordered = _ordered.where((cue) => cue.end > position);
    final active = ordered
        .where((cue) => cue.start <= position)
        .take(32)
        .toList();
    return [
      ...active,
      ...ordered.where((cue) => cue.start > position).take(ahead),
    ];
  }

  String render(
    Map<String, String> translations,
    SubtitleTranslationModeGlitch mode,
  ) {
    if (mode == SubtitleTranslationModeGlitch.off) return lines.join('\n');
    final byLine = {for (final cue in cues) cue.line: cue};
    final output = <String>[];
    for (var i = 0; i < lines.length; i++) {
      final cue = byLine[i];
      final translated = cue == null ? null : translations[cue.id];
      if (cue == null || translated == null || translated == cue.text) {
        output.add(lines[i]);
        continue;
      }
      final text = mode == SubtitleTranslationModeGlitch.bilingual
          ? '${cue.text}${cue.ass ? r"\N{\r}" : "\n"}$translated'
          : translated;
      output.add('${cue.prefix}$text');
      i = cue.last;
    }
    return output.join('\n');
  }
}

Duration subtitleTimeGlitch(String value) {
  final parts = value.trim().replaceAll(',', '.').split(':');
  if (parts.length < 2 || parts.length > 3) {
    throw const FormatException('subtitle_time');
  }
  final seconds = double.tryParse(parts.last);
  final minutes = int.tryParse(parts[parts.length - 2]);
  final hours = parts.length == 3 ? int.tryParse(parts.first) : 0;
  if (seconds == null ||
      !seconds.isFinite ||
      seconds < 0 ||
      seconds >= 60 ||
      minutes == null ||
      minutes < 0 ||
      minutes >= 60 ||
      hours == null ||
      hours < 0) {
    throw const FormatException('subtitle_time');
  }
  return Duration(
    milliseconds: ((hours * 3600 + minutes * 60 + seconds) * 1000).round(),
  );
}
