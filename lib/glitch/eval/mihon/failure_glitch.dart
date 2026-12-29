import 'package:mangayomi/glitch/utils/locale_glitch.dart';

enum MihonFailureKindGlitch {
  connection,
  tls,
  dns,
  mixed,
  private,
  http,
  challenge,
  large,
  selection,
  extension,
  thrown,
  unsupported,
}

class MihonFailureGlitch implements Exception {
  const MihonFailureGlitch(this.kind, [this.detail]) : status = null;
  const MihonFailureGlitch.http(this.status)
    : kind = MihonFailureKindGlitch.http,
      detail = null;

  final MihonFailureKindGlitch kind;
  final int? status;
  final String? detail;

  String? get cause =>
      kind == MihonFailureKindGlitch.connection ? detail : null;

  static final _diagnosis = RegExp(
    r'\[(\d+) c(\d) u(\d) p(\d) v(\d) r(\d) w(\d) m(\d)\]',
  );

  static final _stage = RegExp(r'^([a-z]+[A-Z]\w*): ');

  static Object fromRuntime(Object? error, [String? method]) {
    var text = error is String ? error : '';
    if (method != null && text.isNotEmpty && !_stage.hasMatch(text)) {
      text = '$method: $text';
    }
    if (text.contains('isolated WebView host unavailable')) {
      return const MihonFailureGlitch(
        MihonFailureKindGlitch.unsupported,
        'WebView',
      );
    }
    final http = RegExp(r'(?:^|: )HTTP ([45]\d\d)$').firstMatch(text);
    if (http != null) return MihonFailureGlitch.http(int.parse(http[1]!));
    if (text.contains('mixed Mihon DNS')) {
      return const MihonFailureGlitch(MihonFailureKindGlitch.mixed);
    }
    if (text.contains('nonpublic Mihon destination')) {
      return const MihonFailureGlitch(MihonFailureKindGlitch.private);
    }
    if (text.contains('Mihon DNS')) {
      return const MihonFailureGlitch(MihonFailureKindGlitch.dns);
    }
    if (text.contains('certificate') || text.contains('InvalidCertificate')) {
      return const MihonFailureGlitch(MihonFailureKindGlitch.tls);
    }
    if (text.contains('error sending request') ||
        text.contains('client error (Connect)') ||
        text.contains('Connection reset by peer') ||
        text.contains('Mihon HTTP timeout') ||
        text.contains('error decoding response body')) {
      final cause = text
          .replaceAll(
            RegExp(r'[a-z][a-z0-9+.-]*://\S+', caseSensitive: false),
            '…',
          )
          .replaceAll(RegExp(r'\[[0-9a-fA-F:.]+\]|\d+(\.\d+){3}'), '…');
      return MihonFailureGlitch(
        MihonFailureKindGlitch.connection,
        cause.length > 200 ? cause.substring(0, 200) : cause,
      );
    }
    if (text.contains('Mihon challenge page')) {
      return MihonFailureGlitch(
        MihonFailureKindGlitch.challenge,
        _diagnosis.firstMatch(text)?[0],
      );
    }
    if (text.contains('HTTP body limit') ||
        text.contains('response limit') ||
        text.contains('memory limit')) {
      return const MihonFailureGlitch(MihonFailureKindGlitch.large);
    }
    if (text.contains('no matching installed Mihon source') ||
        text.contains('unknown source ID') ||
        text.contains('ambiguous installed Mihon source')) {
      return const MihonFailureGlitch(MihonFailureKindGlitch.selection);
    }
    final reason = text
        .replaceAll(
          RegExp(r'[a-z][a-z0-9+.-]*://\S+', caseSensitive: false),
          '…',
        )
        .trim();
    if (text.contains('unsupported ') || text.contains('not implemented')) {
      final call = RegExp(
        r'unsupported (?:host call|static field) L([\w/$]+);\.([\w$<>-]+)',
      ).firstMatch(text);
      final stage = _stage.firstMatch(text)?[0] ?? '';
      final detail = call == null
          ? reason.replaceFirst(': exception: ', ': ')
          : '$stage${call[1]!.split('/').last}.${call[2]}';
      return MihonFailureGlitch(
        MihonFailureKindGlitch.unsupported,
        detail.isEmpty
            ? null
            : detail.length > 200
            ? detail.substring(0, 200)
            : detail,
      );
    }
    final thrown = RegExp(
      r'(?:^|: )exception: (.+)$',
      dotAll: true,
    ).firstMatch(reason);
    final detail = (thrown?[1] ?? reason).trim();
    if (detail.isEmpty) {
      return const MihonFailureGlitch(MihonFailureKindGlitch.extension);
    }
    return MihonFailureGlitch(
      thrown == null
          ? MihonFailureKindGlitch.extension
          : MihonFailureKindGlitch.thrown,
      detail.length > 200 ? detail.substring(0, 200) : detail,
    );
  }

  String message(bool ko) => switch (kind) {
    MihonFailureKindGlitch.connection =>
      ko
          ? '서버에 연결할 수 없습니다. 네트워크 상태를 확인하세요.'
          : 'Could not connect to the server. Check your connection.',
    MihonFailureKindGlitch.tls =>
      ko ? '서버 인증서를 확인할 수 없습니다.' : 'Could not verify the server certificate.',
    MihonFailureKindGlitch.dns =>
      ko ? '서버 주소를 찾을 수 없습니다.' : 'Could not resolve the server address.',
    MihonFailureKindGlitch.mixed =>
      ko ? 'DNS 응답에 공인 주소와 허용되지 않은 주소가 섞여 있어 연결을 차단했습니다.' : 'Connection blocked because DNS returned both public and restricted addresses.',
    MihonFailureKindGlitch.private =>
      ko
          ? '허용되지 않은 네트워크 주소로 연결을 차단했습니다.'
          : 'Connection to a restricted network address was blocked.',
    MihonFailureKindGlitch.http =>
      'Mihon HTTP $status · ${ko ? '서버가 요청을 거부했습니다.' : 'The server rejected the request.'}',
    MihonFailureKindGlitch.challenge =>
      (ko
              ? '사이트가 접속 확인 페이지를 보냈습니다.'
              : 'The site returned an access check page.') +
          _challenge(ko),
    MihonFailureKindGlitch.large =>
      ko ? '응답이 너무 큽니다.' : 'The response is too large.',
    MihonFailureKindGlitch.selection =>
      ko
          ? '설치한 확장에서 일치하는 소스를 찾을 수 없습니다.'
          : 'No matching installed Mihon source.',
    MihonFailureKindGlitch.unsupported =>
      (ko
              ? '이 확장에서 지원하지 않는 기능입니다.'
              : 'This extension operation is not supported.') +
          (detail == null ? '' : ' ($detail)'),
    MihonFailureKindGlitch.extension =>
      (ko
              ? '확장이 요청을 처리하지 못했습니다.'
              : 'The extension could not process this request.') +
          (detail == null ? '' : ' ($detail)'),
    MihonFailureKindGlitch.thrown => detail!,
  };

  String _challenge(bool ko) {
    final m = _diagnosis.firstMatch(detail ?? '');
    if (m == null) return '';
    final yes = [for (var i = 2; i <= 4; i++) m[i] == '1'];
    final carried = ko
        ? '통과 쿠키 ${yes[0] ? '있음' : '없음'} · 웹뷰 UA ${yes[1] ? '일치' : '불일치'} · 프록시 ${yes[2] ? '사용' : '미사용'}'
        : 'clearance cookie ${yes[0] ? 'sent' : 'missing'} · WebView UA ${yes[1] ? 'matched' : 'different'} · proxy ${yes[2] ? 'on' : 'off'}';
    final web = switch (m[7]) {
      '1' => ko ? '웹뷰 재요청도 거부' : 'WebView retry refused',
      '2' => ko ? '웹뷰 재요청 실패' : 'WebView retry failed',
      _ => '',
    };
    return ' (${['HTTP ${m[1]}', if (m[8] == '0') ko ? '차단 응답' : 'blocked', carried, if (m[5] != '0') '${ko ? '확장' : 'extension'} IPv${m[5]}', if (m[6] != '0') '${ko ? '웹뷰' : 'WebView'} IPv${m[6]}', if (web.isNotEmpty) web].join(' · ')})';
  }

  @override
  String toString() => message(appKoGlitch);
}
