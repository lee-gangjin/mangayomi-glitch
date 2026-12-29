import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/eval/mihon/detail_glitch.dart';
import 'package:mangayomi/glitch/eval/mihon/failure_glitch.dart';

void main() {
  test('an unavailable isolated engine stays explicitly unsupported', () {
    final failure = MihonFailureGlitch.fromRuntime(
      'exception: isolated WebView host unavailable https://private.invalid/?secret=abc',
      'getVideoList',
    ) as MihonFailureGlitch;
    expect(failure.kind, MihonFailureKindGlitch.unsupported);
    expect(failure.detail, 'WebView');
    expect(
      failure.message(false),
      'This extension operation is not supported. (WebView)',
    );
    expect(failure.message(true), '이 확장에서 지원하지 않는 기능입니다. (WebView)');
  });
  test('network causes survive the isolate without request data', () {
    for (final entry in {
      'error sending request: client error (Connect): Connection reset by peer (os error 54)':
          MihonFailureKindGlitch.connection,
      'Mihon HTTP timeout': MihonFailureKindGlitch.connection,
      'error sending request: invalid peer certificate':
          MihonFailureKindGlitch.tls,
      'empty Mihon DNS response': MihonFailureKindGlitch.dns,
      'mixed Mihon DNS response': MihonFailureKindGlitch.mixed,
      'nonpublic Mihon destination': MihonFailureKindGlitch.private,
      'unexpected failure': MihonFailureKindGlitch.extension,
    }.entries) {
      final error = MihonFailureGlitch.fromRuntime(
        'getLatestUpdates: ${entry.key} https://secret.invalid/?token=abc',
      ) as MihonFailureGlitch;
      expect(error.kind, entry.value);
      expect(error.message(true), isNot(error.message(false)));
      for (final ko in [true, false]) {
        expect(error.message(ko), isNot(contains('secret')));
        expect(error.message(ko), isNot(contains('abc')));
      }
    }
    final closed = MihonFailureGlitch.fromRuntime(
      'error sending request: client error (SendRequest): connection closed before message completed https://secret.invalid/?t=abc 203.0.113.7:443 [2001:db8::1]:443',
      'getChapterList',
    ) as MihonFailureGlitch;
    expect(
      closed.cause,
      'getChapterList: error sending request: client error (SendRequest): connection closed before message completed … …:443 …:443',
    );
    expect(closed.toString(), isNot(contains('closed')));
    expect(const MihonFailureGlitch.http(404).cause, isNull);
    expect(
      MihonFailureGlitch.fromRuntime(
        'getLatestUpdates: exception: unsupported operation',
      ),
      isA<MihonFailureGlitch>().having(
        (error) => error.kind,
        'kind',
        MihonFailureKindGlitch.unsupported,
      ),
    );
  });
  test('unsupported host call names the missing call only', () {
    final error = MihonFailureGlitch.fromRuntime(
      r'getPopularAnime: unsupported host call Lokhttp3/OkHttpClient$Builder;.cookieJar https://secret.invalid',
    ) as MihonFailureGlitch;
    expect(
      error.message(true),
      endsWith(r' (getPopularAnime: OkHttpClient$Builder.cookieJar)'),
    );
    expect(error.message(false), isNot(contains('secret')));
  });
  test(
    'an unsupported step names the step and the reason, never an address',
    () {
      for (final (text, method, detail) in [
        (
          'unsupported date format',
          'getEpisodeList',
          'getEpisodeList: unsupported date format',
        ),
        (
          'getMangaUpdate: unsupported selector p:eq(2) https://secret.invalid/?c=abc',
          'getDetailsManga',
          'getMangaUpdate: unsupported selector p:eq(2) …',
        ),
        (
          r'unsupported static field Lokhttp3/Headers;.EMPTY',
          'getVideoList',
          'getVideoList: Headers.EMPTY',
        ),
        (
          'getVideoList: exception: unsupported operation',
          'getVideoList',
          'getVideoList: unsupported operation',
        ),
      ]) {
        final error =
            MihonFailureGlitch.fromRuntime(text, method) as MihonFailureGlitch;
        expect(error.kind, MihonFailureKindGlitch.unsupported);
        expect(error.message(true), '이 확장에서 지원하지 않는 기능입니다. ($detail)');
      }
      final other = MihonFailureGlitch.fromRuntime(
        'null object',
        'getChapterList',
      ) as MihonFailureGlitch;
      expect(
        other.message(true),
        '확장이 요청을 처리하지 못했습니다. (getChapterList: null object)',
      );
    },
  );
  test('extension failures carry their reason without addresses', () {
    final thrown = MihonFailureGlitch.fromRuntime(
      'getPopularAnime: exception: Select library in extension settings',
    ) as MihonFailureGlitch;
    expect(thrown.message(true), 'Select library in extension settings');
    final native = MihonFailureGlitch.fromRuntime(
      'getEpisodeList: unexpected date https://secret.invalid/?token=abc',
    ) as MihonFailureGlitch;
    expect(
      native.message(false),
      endsWith('(getEpisodeList: unexpected date …)'),
    );
  });
  test('access check pages say so', () {
    final error = MihonFailureGlitch.fromRuntime(
      'getPopularAnime: Mihon challenge page',
    ) as MihonFailureGlitch;
    expect(error.message(true), '사이트가 접속 확인 페이지를 보냈습니다.');
  });
  test('a blocked check names what the request carried, never a value', () {
    final error = MihonFailureGlitch.fromRuntime(
      'getLatestUpdates: Mihon challenge page [403 c1 u0 p0 v6 r0 w0 m1]',
    ) as MihonFailureGlitch;
    expect(
      error.message(true),
      '사이트가 접속 확인 페이지를 보냈습니다. '
      '(HTTP 403 · 통과 쿠키 있음 · 웹뷰 UA 불일치 · 프록시 미사용 · 확장 IPv6)',
    );
    expect(
      error.message(false),
      'The site returned an access check page. '
      '(HTTP 403 · clearance cookie sent · WebView UA different · proxy off · extension IPv6)',
    );
    final retried = MihonFailureGlitch.fromRuntime(
      'getLatestUpdates: Mihon challenge page [403 c1 u1 p1 v4 r6 w1 m0]',
    ) as MihonFailureGlitch;
    expect(
      retried.message(true),
      '사이트가 접속 확인 페이지를 보냈습니다. '
      '(HTTP 403 · 차단 응답 · 통과 쿠키 있음 · 웹뷰 UA 일치 · 프록시 사용 · '
      '확장 IPv4 · 웹뷰 IPv6 · 웹뷰 재요청도 거부)',
    );
  });
  test('oversized responses say so', () {
    for (final text in [
      'getLatestUpdates: Mihon HTTP body limit',
      'getPopularAnime: HTTP body limit',
      'getLatestUpdates: memory limit',
    ]) {
      final error = MihonFailureGlitch.fromRuntime(text) as MihonFailureGlitch;
      expect(error.message(true), '응답이 너무 큽니다.');
    }
  });
  test('a failed chapter list keeps the details and its own failure', () async {
    for (final code in [401, 403, 451, 503]) {
      final error = MihonFailureGlitch.fromRuntime(
        'getChapterList: HTTP $code',
      ) as MihonFailureGlitch;
      expect(error.status, code);
      final detail = MihonDetailGlitch(description: 'kept');
      await detail.loadChapters(() async => throw error);
      expect(
        detail.chapterAccessStatus,
        code == 401 || code == 403 ? code : null,
      );
      expect(detail.chapterAccessError, same(error));
      expect(detail.chapters, isNull);
      expect(detail.description, 'kept');
    }
    final detail = MihonDetailGlitch();
    await detail.loadChapters(() async => []);
    expect(detail.chapterFailure, isNull);
  });
}
