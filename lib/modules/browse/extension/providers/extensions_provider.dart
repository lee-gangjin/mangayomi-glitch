import 'package:mangayomi/repositories/source_size_glitch.dart'; // GLITCH
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
part 'extensions_provider.g.dart';

@riverpod
Stream<List<Source>> getExtensionsStream(Ref ref, ItemType itemType) async* {
  yield* repairSourcesGlitch(() => sourceRepository.watchActiveVisibleByItemType(itemType)); // GLITCH
}
