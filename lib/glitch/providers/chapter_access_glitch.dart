import 'package:flutter_riverpod/legacy.dart';

final chapterAccessGlitch = StateProvider.autoDispose.family<int?, int>(
  (ref, id) => null,
);
