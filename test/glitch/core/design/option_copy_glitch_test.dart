import 'dart:io';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

const _valuesAndStates = <String>{
  '준비 중',
  '불러오는 중',
  '자막 번역 실패',
  '선택한 자막 없음',
  '텍스트 자막 없음',
  '다운로드됨',
  '다운로드 필요',
  r'0 ~ ${DownloadAheadGlitch.max}, 0은 끄기',
  '꺼짐',
  r'실행 중 · $v · TV가 접근하는 주소 없음',
  r'실행 중 · $v · $v',
  r'실행 중 · UDP $v',
  r'오류 · $v',
  '없음',
  r'작품 ${_cache.length}개',
  r'${setting.outputTokens} 토큰',
  '추가 지침 없음',
  r'$count개 회차',
  '사용 안 함',
  '읽은 회차',
  '설정 없음',
  '확인 중',
  '제공함',
  '제공 안 함',
  '연결됨',
  '연결 대기',
  '최근 동기화',
  '현재 기기',
  r'가로 × 세로, ${formatPixelsGlitch(upscaleMaxPixelsMinGlitch)}',
  r'준비 안 됨 · $megabytes MB',
  r'내려받는 중 $percent%',
  '준비됨',
  '실패',
  r'$unit 실행 중 앱이 종료됨 (${NeuralEngineGlitch.npuStopped})',
};

void main() {
  test('Glitch options show a name and a value, never a description', () {
    final legacy = jsonDecode(
      File('test/core/design/legacy_option_copy.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final found = <String>{
      for (final entity in Directory('lib').listSync(recursive: true))
        if (entity is File && entity.path.endsWith('.dart'))
          ...optionCopyGlitch(entity.readAsStringSync()).difference(
            ((legacy[entity.path] as List?) ?? const []).cast<String>().toSet(),
          ),
    };
    expect(
      found.difference(_valuesAndStates),
      isEmpty,
      reason:
          'Name the option clearly instead of describing it. '
          'Only a current value, a state or an input range '
          'may be listed in _valuesAndStates.',
    );
    expect(_valuesAndStates.difference(found), isEmpty);
  });

  test('original option descriptions remain unchanged', () {
    final legacy = jsonDecode(
      File('test/core/design/legacy_option_copy.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    for (final entry in legacy.entries) {
      expect(
        optionCopyGlitch(File(entry.key).readAsStringSync()),
        containsAll((entry.value as List).cast<String>()),
        reason: entry.key,
      );
    }
  });

  test('a new description under an option is caught', () {
    expect(
      optionCopyGlitch(
        "Row(title: ko ? '이름' : 'Name', subtitle: a\n ? (ko ? '설명, 예)' : 'x')"
        " : l10n.some_info, value: '값')",
      ),
      {'설명, 예)', 'l10n.some_info'},
    );
  });
}

Set<String> optionCopyGlitch(String source) {
  final slot = RegExp(r'\b(?:subtitle|description|footer|helperText):');
  final copy = RegExp(r"'([^'\n]*[가-힣][^'\n]*)'|\bl10n!?\.\w+");
  source = source.replaceAll(RegExp(r"\$\{\w+!?\['\w+'\]\}"), r'$v');
  return {
    for (final match in slot.allMatches(source))
      for (final text in copy.allMatches(_argument(source, match.end)))
        text[1] ?? text[0]!,
  };
}

String _argument(String source, int start) {
  final string = RegExp(
    r"'(?:[^'\\$]|\\.|\$\{(?:[^}']|'[^']*')*\}|\$)*'|\x22[^\x22\n]*\x22",
  );
  var depth = 0;
  for (var i = start; i < source.length; i++) {
    final skipped = string.matchAsPrefix(source, i);
    if (skipped != null) {
      i = skipped.end - 1;
      continue;
    }
    final c = source[i];
    if ('([{'.contains(c)) depth++;
    if (')]}'.contains(c) && --depth < 0) return source.substring(start, i);
    if (c == ',' && depth == 0) return source.substring(start, i);
  }
  return source.substring(start);
}
