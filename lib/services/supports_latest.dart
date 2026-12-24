import 'package:mangayomi/eval/lib.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/services/source_code_errors.dart';
// GLITCH
import 'package:riverpod_annotation/riverpod_annotation.dart';
part 'supports_latest.g.dart';

@riverpod
bool supportsLatest(Ref ref, {required Source source}) {
  // Code that will not run has no Latest to offer; the source's home still
  // opens, rather than showing an error where its tabs go.
  try {
    return getCachedExtensionService(source).supportsLatest;
  } catch (e, stack) {
    SourceCodeErrors.report(source, 'Latest', e, stack);
    return false;
  }
}
