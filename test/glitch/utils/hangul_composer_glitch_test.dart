import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/utils/hangul_composer_glitch.dart';

String typed(String keys, {String committed = ''}) {
  final composer = HangulComposerGlitch()..committed = committed;
  for (final key in keys.split('')) {
    expect(composer.type(key), isTrue, reason: key);
  }
  return composer.text;
}

void main() {
  group('두벌식 조합', () {
    test('초성·중성·종성', () {
      expect(typed('rk'), '가');
      expect(typed('rkt'), '갓');
      expect(typed('gksrmf'), '한글');
      expect(typed('dkssudgktpdy'), '안녕하세요');
    });

    test('받침이 다음 글자 초성으로 넘어간다', () {
      expect(typed('rkt'), '갓');
      expect(typed('rktk'), '가사');
      expect(typed('dlfr'), '읽');
      expect(typed('dlfrl'), '일기');
    });

    test('겹받침과 복합 모음', () {
      expect(typed('dlfr'), '읽');
      expect(typed('djqt'), '없');
      expect(typed('dhk'), '와');
      expect(typed('rhkd'), '광');
      expect(typed('dml'), '의');
    });

    test('쌍자음과 홑자모', () {
      expect(typed('Rk'), '까');
      expect(typed('E'), 'ㄸ');
      expect(typed('Ek'), '따');
      expect(typed('k'), 'ㅏ');
      expect(typed('kr'), 'ㅏㄱ');
      expect(typed('rr'), 'ㄱㄱ');
      expect(typed('rkE'), '가ㄸ');
    });

    test('모음 뒤 모음은 새 글자', () {
      expect(typed('rkk'), '가ㅏ');
      expect(typed('rhkk'), '과ㅏ');
    });

    test('백스페이스는 자모 하나씩 지운다', () {
      final composer = HangulComposerGlitch();
      for (final key in 'rhkd'.split('')) {
        composer.type(key);
      }
      expect(composer.text, '광');
      expect(composer.backspace(), isTrue);
      expect(composer.text, '과');
      composer.backspace();
      expect(composer.text, '고');
      composer.backspace();
      expect(composer.text, 'ㄱ');
      composer.backspace();
      expect(composer.text, '');
      expect(composer.backspace(), isFalse);
      expect(composer.composing, isFalse);
    });

    test('확정된 글은 유지되고 영문 키가 아니면 거부한다', () {
      final composer = HangulComposerGlitch()..committed = '검색 ';
      composer.type('r');
      composer.type('k');
      expect(composer.text, '검색 가');
      expect(composer.type('1'), isFalse);
      expect(composer.type('ㄱ'), isFalse);
      composer.flush();
      expect(composer.composing, isFalse);
      expect(composer.text, '검색 가');
    });
  });
}
