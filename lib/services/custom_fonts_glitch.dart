import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/utils/atomic_json.dart';
import 'package:path_provider/path_provider.dart';

class CustomFontGlitch {
  const CustomFontGlitch({
    required this.id,
    required this.label,
    required this.file,
  });

  final String id;
  final String label;
  final String file;

  String get family => 'GlitchFont-$id';
  String get key => 'glitch:$id';

  Map<String, Object> toJson() => {'id': id, 'label': label, 'file': file};

  static CustomFontGlitch? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final label = json['label'];
    final file = json['file'];
    if (id is! String || label is! String || file is! String) return null;
    if (id.isEmpty || file.isEmpty) return null;
    return CustomFontGlitch(id: id, label: label, file: file);
  }
}

class CustomFontsGlitch {
  CustomFontsGlitch._();

  static const extensions = ['ttf', 'otf', 'ttc'];
  static List<CustomFontGlitch> current = const [];
  static Future<void>? _loading;
  static Future<Directory> Function() dir = () async => Directory(
    '${(await getApplicationSupportDirectory()).path}/glitch_fonts',
  );
  static Future<void> Function(String family, Uint8List bytes) register =
      (family, bytes) => (FontLoader(
        family,
      )..addFont(Future.value(ByteData.sublistView(bytes)))).load();

  static Future<File> _index() async =>
      File('${(await dir()).path}/fonts.json');

  static Future<List<CustomFontGlitch>> read() async {
    try {
      final json = jsonDecode(await (await _index()).readAsString());
      if (json is! List) return const [];
      return json.map(CustomFontGlitch.fromJson).nonNulls.toList();
    } on FileSystemException {
      return const [];
    } on FormatException {
      return const [];
    }
  }

  static Future<void> load() => _loading ??= read().then((fonts) async {
    current = fonts;
    for (final font in fonts) {
      try {
        await _register(font);
      } on FileSystemException {
        continue;
      }
    }
  });

  static Future<void> _register(CustomFontGlitch font) async {
    final bytes = await File('${(await dir()).path}/${font.file}')
        .readAsBytes();
    await register(font.family, bytes);
  }

  static Future<void> _save(List<CustomFontGlitch> fonts) async {
    await writeJsonFileGlitch(
      await _index(),
      fonts.map((f) => f.toJson()).toList(),
    );
    current = fonts;
  }

  static Future<CustomFontGlitch> add(String sourcePath) async {
    final name = sourcePath.split(Platform.pathSeparator).last;
    final dot = name.lastIndexOf('.');
    final ext = dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
    if (!extensions.contains(ext)) {
      throw ArgumentError.value(sourcePath, 'sourcePath', 'not a font file');
    }
    final id = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    final font = CustomFontGlitch(
      id: id,
      label: dot < 0 ? name : name.substring(0, dot),
      file: '$id.$ext',
    );
    final target = await dir();
    await target.create(recursive: true);
    await File(sourcePath).copy('${target.path}/${font.file}');
    await _register(font);
    await _save([...current, font]);
    return font;
  }

  static Future<void> remove(String id) async {
    final gone = current.where((f) => f.id == id).toList();
    await _save(current.where((f) => f.id != id).toList());
    for (final font in gone) {
      try {
        await File('${(await dir()).path}/${font.file}').delete();
      } on FileSystemException {
        continue;
      }
    }
  }

  static String? familyFor(String? key) {
    if (key == null || !key.startsWith('glitch:')) return null;
    for (final font in current) {
      if (font.key == key) return font.family;
    }
    return null;
  }
}

final customFontsProviderGlitch =
    AsyncNotifierProvider<CustomFontsNotifierGlitch, List<CustomFontGlitch>>(
      CustomFontsNotifierGlitch.new,
    );

class CustomFontsNotifierGlitch extends AsyncNotifier<List<CustomFontGlitch>> {
  @override
  Future<List<CustomFontGlitch>> build() async {
    await CustomFontsGlitch.load();
    return CustomFontsGlitch.current;
  }

  Future<CustomFontGlitch> add(String sourcePath) async {
    await future;
    final font = await CustomFontsGlitch.add(sourcePath);
    if (ref.mounted) state = AsyncData(CustomFontsGlitch.current);
    return font;
  }

  Future<void> remove(String id) async {
    await future;
    await CustomFontsGlitch.remove(id);
    if (ref.mounted) state = AsyncData(CustomFontsGlitch.current);
  }
}
