import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/services/isolate_service.dart';

void main() {
  Source withLang(SourceCodeLanguage lang) =>
      Source(name: 'x')..sourceCodeLanguage = lang;

  test('javascript, dart, mihon and lnreader go to the worker pool', () {
    for (final lang in [
      SourceCodeLanguage.javascript,
      SourceCodeLanguage.dart,
      SourceCodeLanguage.mihon,
      SourceCodeLanguage.lnreader,
    ]) {
      expect(glitchRunsInWorker(withLang(lang)), isTrue, reason: '$lang');
    }
  });

  test('aidoku and a missing source stay in-process', () {
    expect(glitchRunsInWorker(withLang(SourceCodeLanguage.aidoku)), isFalse);
    expect(glitchRunsInWorker(null), isFalse);
  });
}
