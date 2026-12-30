import 'package:flutter_test/flutter_test.dart';

import 'package:mangayomi/glitch/services/translate/subtitle_document_glitch.dart';

void main() {
  test('decoded cues keep stable identities, escape text and omit untranslated lines', () {
    final document = SubtitleDocumentGlitch.decoded([
      {'start': 1.25, 'end': 4.5, 'text': '<not markup> & dialogue'},
      {'start': 8, 'end': 9, 'text': 'Later'},
      {'start': 9, 'end': 9, 'text': 'Empty duration'},
      {'start': 10, 'text': 'Unknown duration'},
    ]);
    expect(document.cues.length, 2);
    final cue = document.cues.first;
    expect(cue.segments, ['<not markup> & dialogue']);
    final repeated = SubtitleDocumentGlitch.decoded([
      {'start': 1.25, 'end': 4.5, 'text': '<not markup> & dialogue'},
    ]);
    expect(repeated.cues.single.id, cue.id);
    final rendered = document.renderDecoded({
      cue.id: cue.translated(['안녕']),
    });
    expect(rendered, '1\n00:00:01,250 --> 00:00:04,500\n안녕\n');
    expect(SubtitleDocumentGlitch.parse(rendered).cues.single.text, '안녕');
  });
  const srt =
      '7\n00:00:01,000 --> 00:00:10,000\n<i>Hello</i> world\n\n9\n00:00:20,000 --> 00:00:21,000\nLater\n';
  test('SRT retains ids, timing, markup and untranslated fallback', () {
    final document = SubtitleDocumentGlitch.parse(srt);
    final cue = document.cues.first;
    expect(cue.segments, ['Hello', 'world']);
    final translated = cue.translated(['안녕', '세상']);
    expect(translated, '<i>안녕</i> 세상');
    final values = {cue.id: translated};
    expect(
      document.render(values, SubtitleTranslationModeGlitch.translated),
      srt.replaceFirst('<i>Hello</i> world', '<i>안녕</i> 세상'),
    );
    expect(
      document.render(values, SubtitleTranslationModeGlitch.bilingual),
      srt.replaceFirst(
        '<i>Hello</i> world',
        '<i>Hello</i> world\n<i>안녕</i> 세상',
      ),
    );
    expect(document.render(values, SubtitleTranslationModeGlitch.off), srt);
    expect(
      document.render({
        cue.id: cue.text,
      }, SubtitleTranslationModeGlitch.bilingual),
      srt,
    );
    expect(cue.translated(['<script>', 'x']), '<i>&lt;script&gt;</i> x');
  });

  test('ASS keeps event identity, timing, style and override tags', () {
    const ass =
        '[Script Info]\nPlayResX: 1920\n[V4+ Styles]\nFormat: Name, Fontname, Fontsize\nStyle: Main,Arial,42\n[Events]\nFormat: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\nDialogue: 0,0:00:01.00,0:00:04.00,Main,A,0010,0020,0030,,{\\i1}Hello{\\i0}\\NWorld\n';
    final document = SubtitleDocumentGlitch.parse(ass);
    final cue = document.cues.single;
    expect(cue.segments, ['Hello', 'World']);
    final translated = cue.translated(['안녕', '세상']);
    expect(translated, r'{\i1}안녕{\i0}\N세상');
    expect(
      document.render({
        cue.id: translated,
      }, SubtitleTranslationModeGlitch.translated),
      ass.replaceFirst(r'{\i1}Hello{\i0}\NWorld', translated),
    );
    expect(
      document.render({
        cue.id: translated,
      }, SubtitleTranslationModeGlitch.bilingual),
      contains(r'Hello{\i0}\NWorld\N{\r}{\i1}안녕'),
    );
    expect(cue.translated([r'{\pos(0,0)}', 'x']), isNot(contains(r'{\pos')));
  });

  test('VTT cue settings and header remain unchanged', () {
    const vtt =
        'WEBVTT\n\nSTYLE\n::cue { color: lime; }\n\nintro\n00:01.000 --> 00:04.000 align:start position:10%\n<v Alice>Hello &amp; hi</v>\n';
    final document = SubtitleDocumentGlitch.parse(vtt);
    expect(document.extension, 'vtt');
    expect(document.cues.single.segments, ['Hello & hi']);
    expect(
      document.render({
        document.cues.single.id: document.cues.single.translated(['안녕']),
      }, SubtitleTranslationModeGlitch.translated),
      vtt.replaceFirst('Hello &amp; hi', '안녕'),
    );
  });

  test('zero-duration ASS events stay in the file but are not translated', () {
    const source =
        '[Events]\nFormat: Layer, Start, End, Style, Text\n'
        'Dialogue: 0,0:00:01.00,0:00:04.00,Default,Visible\n'
        'Dialogue: 0,0:00:02.00,0:00:02.00,Hidden,Invisible\n'
        'Dialogue: 0,0:00:04.00,0:00:06.00,Default,Later\n';
    final document = SubtitleDocumentGlitch.parse(source);
    expect(document.cues.map((cue) => cue.text), ['Visible', 'Later']);
    expect(document.window(const Duration(seconds: 2)).map((cue) => cue.text), [
      'Visible',
      'Later',
    ]);
    for (final mode in SubtitleTranslationModeGlitch.values) {
      expect(
        document.render({document.cues.first.id: '번역'}, mode),
        contains('Dialogue: 0,0:00:02.00,0:00:02.00,Hidden,Invisible'),
      );
    }
    expect(document.render({}, SubtitleTranslationModeGlitch.off), source);
    expect(
      () => SubtitleDocumentGlitch.parse(
        source.replaceFirst('0:00:02.00,0:00:02.00', '0:00:03.00,0:00:02.00'),
      ),
      throwsFormatException,
    );
  });

  test('windows include long active cues and work in both seek directions', () {
    final document = SubtitleDocumentGlitch.parse(srt);
    expect(
      document.window(const Duration(seconds: 5), ahead: 0).map((c) => c.id),
      [document.cues.first.id],
    );
    expect(
      document.window(const Duration(seconds: 20), ahead: 0).single.id,
      document.cues.last.id,
    );
    expect(
      document.window(const Duration(seconds: 2), ahead: 0).single.id,
      document.cues.first.id,
    );
    expect(document.window(const Duration(seconds: 21), ahead: 0), isEmpty);
  });

  test('invalid timing and malformed files fail before translation', () {
    expect(
      () => SubtitleDocumentGlitch.parse('not subtitles'),
      throwsFormatException,
    );
    expect(
      () => SubtitleDocumentGlitch.parse(
        srt.replaceFirst('00:00:10,000', '00:00:00,000'),
      ),
      throwsFormatException,
    );
    expect(() => subtitleTimeGlitch('00:60:00.00'), throwsFormatException);
    expect(
      () => SubtitleDocumentGlitch.parse(
        srt.replaceFirst('00:00:10,000', '00:00:01,000'),
      ),
      throwsFormatException,
    );
    expect(
      () => SubtitleDocumentGlitch.parse(srt).cues.first.translated(['one']),
      throwsFormatException,
    );
  });
}
