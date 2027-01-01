import 'dart:convert';

import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/library/library_screen.dart';
import 'package:mangayomi/repositories/source_repository.dart';

const _tag = '_glitch';

class RouteExtraCodecGlitch extends Codec<Object?, Object?> {
  const RouteExtraCodecGlitch();

  static Source? Function(int id) sourceById = sourceRepository.getById;

  @override
  Converter<Object?, Object?> get encoder => const _EncoderGlitch();

  @override
  Converter<Object?, Object?> get decoder => const _DecoderGlitch();
}

class _EncoderGlitch extends Converter<Object?, Object?> {
  const _EncoderGlitch();

  @override
  Object? convert(Object? input) => switch (input) {
    null || int() || String() || bool() || double() => input,
    (Source? s, bool b) => {_tag: 'sb', 's': s?.id, 'b': b},
    (Source? s, String t) => {_tag: 'st', 's': s?.id, 't': t},
    Source s => {_tag: 's', 's': s.id},
    ItemType t => {_tag: 'i', 'i': t.index},
    (String? t, ItemType i) => {_tag: 'ti', 't': t, 'i': i.index},
    (bool b, int i) => {_tag: 'bi', 'b': b, 'i': i},
    LibrarySearch s => {_tag: 'ls', 'q': s.query},
    Map<String, dynamic> m => m,
    _ => null,
  };
}

class _DecoderGlitch extends Converter<Object?, Object?> {
  const _DecoderGlitch();

  @override
  Object? convert(Object? input) {
    if (input is! Map || input[_tag] == null) return input;
    Source? source() {
      final id = input['s'];
      return id is int ? RouteExtraCodecGlitch.sourceById(id) : null;
    }

    return switch (input[_tag]) {
      'sb' => (source(), input['b'] as bool),
      'st' => (source(), input['t'] as String),
      's' => source(),
      'i' => ItemType.values[input['i'] as int],
      'ti' => (input['t'] as String?, ItemType.values[input['i'] as int]),
      'bi' => (input['b'] as bool, input['i'] as int),
      'ls' => LibrarySearch(input['q'] as String),
      _ => null,
    };
  }
}
