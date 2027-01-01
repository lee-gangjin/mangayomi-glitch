import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/custom_fonts_glitch.dart';

void main() {
  late Directory temp;
  late List<String> registered;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('glitch-fonts');
    registered = [];
    CustomFontsGlitch.dir = () async => Directory('${temp.path}/fonts');
    CustomFontsGlitch.register = (family, bytes) async =>
        registered.add('$family:${bytes.length}');
    CustomFontsGlitch.current = const [];
  });

  tearDown(() async {
    CustomFontsGlitch.current = const [];
    await temp.delete(recursive: true);
  });

  test(
    'adding copies the file, registers it and lists it under its key',
    () async {
      final source = File('${temp.path}/My Font.ttf')
        ..writeAsBytesSync([1, 2, 3]);
      final font = await CustomFontsGlitch.add(source.path);
      expect(font.label, 'My Font');
      expect(registered, ['${font.family}:3']);
      expect(File('${temp.path}/fonts/${font.file}').existsSync(), isTrue);
      expect(CustomFontsGlitch.familyFor(font.key), font.family);
      expect(CustomFontsGlitch.familyFor('OpenDyslexic'), isNull);
      expect(await CustomFontsGlitch.read(), hasLength(1));
    },
  );

  test('a non-font file is refused', () async {
    final source = File('${temp.path}/notes.txt')..writeAsStringSync('x');
    expect(() => CustomFontsGlitch.add(source.path), throwsArgumentError);
    expect(CustomFontsGlitch.current, isEmpty);
  });

  test(
    'removing forgets the font and an unknown key resolves to nothing',
    () async {
      final source = File('${temp.path}/a.otf')..writeAsBytesSync([9]);
      final font = await CustomFontsGlitch.add(source.path);
      await CustomFontsGlitch.remove(font.id);
      expect(CustomFontsGlitch.current, isEmpty);
      expect(File('${temp.path}/fonts/${font.file}').existsSync(), isFalse);
      expect(CustomFontsGlitch.familyFor(font.key), isNull);
      expect(await CustomFontsGlitch.read(), isEmpty);
    },
  );

  test('a corrupt index reads as empty', () async {
    await Directory('${temp.path}/fonts').create();
    File('${temp.path}/fonts/fonts.json').writeAsStringSync('{');
    expect(await CustomFontsGlitch.read(), isEmpty);
  });
}
