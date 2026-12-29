import 'package:d4rt/d4rt.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/eval/dart/bridge/m_chapter.dart';
import 'package:mangayomi/eval/model/m_chapter.dart';

void main() {
  test('Dart chapter bridge exposes the common optional receive contract', () {
    final interpreter = D4rt();
    MChapterBridge().registerBridgedClasses(interpreter);
    final chapter = interpreter.execute(
      source: '''
import 'package:mangayomi/bridge_lib.dart';
main() {
  final chapter = MChapter(name: '1', isRead: false, lastPageRead: '3', readAt: '1798524000000');
  chapter.lastPageRead = '4';
  return chapter;
}
''',
    ) as MChapter;
    expect(chapter.isRead, false);
    expect(chapter.lastPageRead, '4');
    expect(chapter.readAt, '1798524000000');
  });
}
