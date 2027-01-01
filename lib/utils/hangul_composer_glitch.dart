class HangulComposerGlitch {
  static const cho = 'ㄱㄲㄴㄷㄸㄹㅁㅂㅃㅅㅆㅇㅈㅉㅊㅋㅌㅍㅎ';
  static const jung = 'ㅏㅐㅑㅒㅓㅔㅕㅖㅗㅘㅙㅚㅛㅜㅝㅞㅟㅠㅡㅢㅣ';
  static const jong = ' ㄱㄲㄳㄴㄵㄶㄷㄹㄺㄻㄼㄽㄾㄿㅀㅁㅂㅄㅅㅆㅇㅈㅊㅋㅌㅍㅎ';

  static const keys = {
    'r': 'ㄱ',
    'R': 'ㄲ',
    's': 'ㄴ',
    'e': 'ㄷ',
    'E': 'ㄸ',
    'f': 'ㄹ',
    'a': 'ㅁ',
    'q': 'ㅂ',
    'Q': 'ㅃ',
    't': 'ㅅ',
    'T': 'ㅆ',
    'd': 'ㅇ',
    'w': 'ㅈ',
    'W': 'ㅉ',
    'c': 'ㅊ',
    'z': 'ㅋ',
    'x': 'ㅌ',
    'v': 'ㅍ',
    'g': 'ㅎ',
    'k': 'ㅏ',
    'o': 'ㅐ',
    'i': 'ㅑ',
    'O': 'ㅒ',
    'j': 'ㅓ',
    'p': 'ㅔ',
    'u': 'ㅕ',
    'P': 'ㅖ',
    'h': 'ㅗ',
    'y': 'ㅛ',
    'n': 'ㅜ',
    'b': 'ㅠ',
    'm': 'ㅡ',
    'l': 'ㅣ',
  };

  static const _vowelPairs = {
    'ㅗㅏ': 'ㅘ',
    'ㅗㅐ': 'ㅙ',
    'ㅗㅣ': 'ㅚ',
    'ㅜㅓ': 'ㅝ',
    'ㅜㅔ': 'ㅞ',
    'ㅜㅣ': 'ㅟ',
    'ㅡㅣ': 'ㅢ',
  };

  static const _jongPairs = {
    'ㄱㅅ': 'ㄳ',
    'ㄴㅈ': 'ㄵ',
    'ㄴㅎ': 'ㄶ',
    'ㄹㄱ': 'ㄺ',
    'ㄹㅁ': 'ㄻ',
    'ㄹㅂ': 'ㄼ',
    'ㄹㅅ': 'ㄽ',
    'ㄹㅌ': 'ㄾ',
    'ㄹㅍ': 'ㄿ',
    'ㄹㅎ': 'ㅀ',
    'ㅂㅅ': 'ㅄ',
  };

  String committed = '';
  String? _cho;
  String? _jung;
  String? _jong;

  bool get composing => _cho != null || _jung != null;

  String get current => compose(_cho, _jung, _jong);

  String get text => committed + current;

  static String compose(String? c, String? v, String? t) {
    if (c != null && v != null) {
      return String.fromCharCode(
        0xAC00 +
            (cho.indexOf(c) * 21 + jung.indexOf(v)) * 28 +
            (t == null ? 0 : jong.indexOf(t)),
      );
    }
    return c ?? v ?? '';
  }

  void flush() {
    committed += current;
    _cho = null;
    _jung = null;
    _jong = null;
  }

  bool type(String key) {
    final j = keys[key];
    if (j == null) return false;
    if (cho.contains(j)) {
      _consonant(j);
    } else {
      _vowel(j);
    }
    return true;
  }

  void _consonant(String j) {
    if (_cho == null) {
      if (_jung != null) flush();
      _cho = j;
      return;
    }
    if (_jung == null) {
      flush();
      _cho = j;
      return;
    }
    if (_jong == null) {
      if (jong.indexOf(j) > 0) {
        _jong = j;
        return;
      }
      flush();
      _cho = j;
      return;
    }
    final pair = _jongPairs['$_jong$j'];
    if (pair != null) {
      _jong = pair;
      return;
    }
    flush();
    _cho = j;
  }

  void _vowel(String v) {
    if (_jung == null) {
      _jung = v;
      return;
    }
    if (_jong == null) {
      final pair = _vowelPairs['$_jung$v'];
      if (pair != null) {
        _jung = pair;
        return;
      }
      flush();
      _jung = v;
      return;
    }
    final (keep, carry) = _splitJong(_jong!);
    _jong = keep;
    flush();
    _cho = carry;
    _jung = v;
  }

  static (String?, String) _splitJong(String t) {
    for (final entry in _jongPairs.entries) {
      if (entry.value == t) return (entry.key[0], entry.key[1]);
    }
    return (null, t);
  }

  static String? _splitVowel(String v) {
    for (final entry in _vowelPairs.entries) {
      if (entry.value == v) return entry.key[0];
    }
    return null;
  }

  bool backspace() {
    if (_jong != null) {
      _jong = _splitJong(_jong!).$1;
      return true;
    }
    if (_jung != null) {
      _jung = _splitVowel(_jung!);
      if (_jung == null && _cho == null) return true;
      return true;
    }
    if (_cho != null) {
      _cho = null;
      return true;
    }
    return false;
  }
}
