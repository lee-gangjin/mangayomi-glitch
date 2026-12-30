# JS 표준 HLS 본문·외부 자막 헤더 계약

Glitch `0.9.686+13439`부터 이 계약을 지원한다. 확장 목록의 `appMinVerReq`는 앱 표시 버전 대신 기반 버전(`glitchUpstreamVersion`, 현재 `0.9.97`)과 비교한다. 여기에 `0.9.686`을 넣으면 지원하는 앱에서도 확장이 목록에서 빠진다. 확장에서는 실행 시 두 함수를 확인한다.

```js
const supportsMediaInput = typeof createHlsPlaylistUrl === "function"
  && typeof releaseHlsPlaylistUrl === "function";
```

이 최초 계약에는 아래 `Track.headers`도 포함된다. 구버전에서는 기존 HTTP(S) `Video.url`/`Video.headers` 계약을 사용하거나 해당 기능을 지원하지 않는다고 처리한다. 본문을 `Video.url`이나 `data:`에 넣는 방식으로 대체하지 않는다.

## 등록

```js
const localUrl = await createHlsPlaylistUrl(entryUrl, playlists, headersByOrigin);
```

- `entryUrl`: 진입 목록의 완전한 HTTP(S) 기준 URL. 이 URL이 `playlists`에 있어야 한다.
- `playlists`: `[{url: "https://…/index.m3u8", body: "#EXTM3U\n…"}, …]`. 확장이 정상적으로 제공할 권한이 있는 표준 평문만 전달한다. 각 `url`은 그 본문의 상대 URI 기준이다. 마스터·화질·음성 목록을 함께 등록할 수 있다.
- `headersByOrigin`: 선택 인자, 기본 `{}`. `{"https://cdn.example": {Referer: "https://reader.example/"}}`처럼 **정확한 출처별** 헤더다. 출처는 scheme+host+비기본 port이며 경로와 마지막 `/`를 넣지 않는다. 여기 선언하지 않은 출처에는 헤더를 전파하지 않는다. 서로 다른 출처에 자격 증명이 필요한 경우 각 출처에 허용된 값을 따로 지정한다.
- 반환값: 기존 `Video.url`에 넣는 앱 내부 재생 URL. 원격 URL이나 헤더를 그 결과의 쿼리에 추가하지 않는다. 결과를 영구 저장하거나 다른 앱·기기·세션에 공유하지 않는다.

0.9.686은 앱 내 재생을 지원한다. 분리 음성 다운로드는 아래 기능 값을 별도로 확인한다. 캐스트와 외부 플레이어 인계는 이 계약에서 보장하지 않는다.

등록은 본문을 검사·보관하며 원본 진입 목록을 다시 내려받지 않는다. 등록된 하위 목록은 그대로 사용한다. 목록에서 참조한 미등록 HTTP(S) 하위 목록은 실제 재생 요청 때 내려받아 검사한다. 목록은 플레이어가 Range를 붙여도 항상 전체를 받아 재작성한 뒤 200으로 응답한다. 세그먼트와 표준 키 자원은 원래 바이트를 스트리밍하며 암호·난독화 처리 기능을 추가하지 않는다. 기존 URL 프록시의 내부 헤더나 특수 기능을 이 API에 옮겨 쓰지 않는다.

현재 계약은 **VOD**다. 미디어 목록에는 `#EXT-X-ENDLIST`가 필요하다. live/LL-HLS 갱신, 변수 치환 `EXT-X-DEFINE`, 콘텐츠 조향은 지원하지 않는다. `file:`, `data:`, 로컬 파일 경로를 받지 않는다. 표준 `URI="…"` 속성만 지원한다. 본문은 `#EXTM3U` 줄로 시작해야 한다.

제한은 목록 한 개 4 MiB UTF-8, 세션 전체 본문 8 MiB, 최대 16개 목록·16개 헤더 출처·10,000개 참조 URL, URL 하나 8 KiB, 한 목록의 해석된 참조 URL 합 8 MiB다. 헤더는 출처당 최대 32개·이름과 값 합 16 KiB다. 연결별 동시에 처리할 요청은 세션당 최대 8개다. 초과 시 URL·본문·헤더 내용을 넣지 않는 오류를 반환한다.

세션에 보관하는 고유 참조 URL의 합도 8 MiB로 제한한다. 전체 본문 세션의 본문+참조 보관량은 합계 32 MiB이며, 초과하면 가장 오래된 다른 본문 세션을 정리한다. 이는 UTF-8 자료량 한도이며 실제 Dart 객체 메모리 크기와 같지는 않다.

## 등록 거절과 폴백

등록은 본문 검사와 함께 **지금 경로로 재생할 수 있는지**도 확인한다. 이 소스에 출구 노드(WireGuard·어시스턴트)가 지정돼 있으면 등록이 실패한다. 새 전송기는 출구 노드를 거치면서 공개 목적지 IP를 고정할 수 없고, 출구를 우회해 직접 연결하지도 않는다.

앱의 SNI 우회가 켜져 있어도 등록과 재생은 된다. `https` 요청은 검사한 IP를 지정해 앱의 SNI 우회 프록시를 거친다.

이 확인은 함수 존재 검사로 알 수 없으므로 확장은 등록 실패를 잡아 기존 경로로 돌아간다. 실패한 호출은 세션을 남기지 않는다. 먼저 등록해 둔 다른 후보는 `releaseHlsPlaylistUrl`로 정리한다.

```js
let url = null;
if (supportsMediaInput) {
  try {
    url = await createHlsPlaylistUrl(entryUrl, playlists, headersByOrigin);
  } catch (e) {
    url = null;
  }
}
if (url === null) {
  // 기존 Video.url/Video.headers 경로
}
```

오류 문구는 `Unable to register HLS playlists: <사유>`다. 사유는 개발 중 원인 확인용 영어 문구이며 URL·본문·헤더 값을 담지 않는다. 폴백 여부를 사유 문구로 나누지 않는다.

| 사유 | 뜻 |
|---|---|
| `Media route is not direct` | 소스에 출구 노드가 지정돼 있음 |
| `Invalid media address`, `Non-public media address` | HTTP(S)가 아니거나 공개 주소가 아닌 URL(목록 안의 참조 포함) |
| `Invalid HLS input count`, `HLS input limit exceeded`, `HLS playlist too large`, `Too many HLS resources`, `HLS references too large` | 한도 초과 |
| `Invalid HLS input`, `Duplicate HLS input`, `Missing HLS entry` | `playlists` 형식, 중복 URL, 진입 URL 누락 |
| `Invalid HLS playlist` | `#EXTM3U`로 시작하지 않음 |
| `Supplied HLS must be a VOD snapshot` | `#EXT-X-ENDLIST` 없음 |
| `Unsupported HLS reference`, `Invalid HLS reference` | `EXT-X-DEFINE`·콘텐츠 조향, 표준이 아닌 `URI=` |
| `Invalid HLS header origin`, `Invalid media headers`, `Too many media headers` | `headersByOrigin` 형식·금지 헤더·한도 |
| `invalid input` | 그 밖의 입력 오류 |

`Track.headers` 자막은 출구 노드가 지정된 소스에서도 동작한다. 이때 자막 요청은 그 출구 노드를 거치며(일반 재생과 AI 번역 모두) `Track.headers`만 보낸다. 출구 안에서 이름을 풀기 때문에 DNS 답변 검사와 IP 고정은 적용되지 않고, redirect는 따라가지 않는다. 출구 노드가 꺼져 있으면 직접 연결하지 않고 그 자막 불러오기만 실패한다.

## 화질·음성 예제

다음은 주소·본문을 확장이 이미 가지고 있다는 전제의 최소 예다. `example` 주소는 문서용이며 실제 네트워크 호출 예제가 아니다.

```js
const base = "https://cdn.example/episode/";
const mediaBody = "#EXTM3U\n#EXT-X-TARGETDURATION:2\n"
  + "#EXTINF:2,\npart.ts\n#EXT-X-ENDLIST\n";
const audioGroup = '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio",'
  + 'NAME="English",LANGUAGE="eng",DEFAULT=YES,URI="en/index.m3u8"\n'
  + '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio",'
  + 'NAME="Japanese",LANGUAGE="jpn",URI="ja/index.m3u8"\n';
const playlists = [
  {url: base + "master.m3u8", body: "#EXTM3U\n" + audioGroup
    + '#EXT-X-STREAM-INF:BANDWIDTH=100000,RESOLUTION=640x360,AUDIO="audio"\nlow/index.m3u8\n'
    + '#EXT-X-STREAM-INF:BANDWIDTH=200000,RESOLUTION=1280x720,AUDIO="audio"\nhigh/index.m3u8\n'},
  ...["low", "high", "en", "ja"].map(name => ({
    url: base + name + "/index.m3u8", body: mediaBody
  }))
];
const headersByOrigin = {
  "https://cdn.example": {Referer: "https://reader.example/"}
};
return [{
  url: await createHlsPlaylistUrl(base + "master.m3u8", playlists, headersByOrigin),
  originalUrl: base + "master.m3u8",
  quality: "Auto"
}];
```

마스터의 음성 그룹은 플레이어가 오디오 트랙으로 읽는다. 원격 화질 메뉴는 기존처럼 여러 `Video`를 반환하면 된다. 명시적 화질 선택 시 별도 음성을 잃지 않도록 각 화질마다 그 음성 그룹과 하나의 비디오 variant를 담은 마스터를 등록한다.

```js
const videos = [];
for (const [name, bandwidth, size] of [["low", 100000, "640x360"], ["high", 200000, "1280x720"]]) {
  const entry = base + name + "-master.m3u8";
  const body = "#EXTM3U\n" + audioGroup
    + `#EXT-X-STREAM-INF:BANDWIDTH=${bandwidth},RESOLUTION=${size},AUDIO="audio"\n`
    + name + "/index.m3u8\n";
  videos.push({
    url: await createHlsPlaylistUrl(entry, [...playlists, {url: entry, body}], headersByOrigin),
    originalUrl: entry,
    quality: name
  });
}
return videos;
```

## 분리 음성 다운로드 감지

0.9.686은 등록 함수 두 개가 있어도 마스터의 분리 음성을 저장하지 못한다. 다음 값은 앱의 JS 환경에서 확인한다. 아래 예시의 `embeddedVideos`는 음성이 포함된 기존 파일이나 내장 음성 HLS 후보 목록이다. 후보가 없으면 빈 배열을 반환하거나 확장의 기존 미지원 처리를 사용한다.

```js
const canDownloadAudio = typeof supportsHlsAudioDownload !== "undefined"
  && supportsHlsAudioDownload === true
  && typeof createHlsPlaylistUrl === "function"
  && typeof releaseHlsPlaylistUrl === "function";
if (!canDownloadAudio) return embeddedVideos;
try {
  const url = await createHlsPlaylistUrl(entry, playlists, headersByOrigin);
  return [{url, originalUrl: entry, quality, subtitles}];
} catch {
  return embeddedVideos;
}
```

- 영상과 음성이 분리된 경우 선택한 화질의 `EXT-X-STREAM-INF`에 `RESOLUTION`과 `AUDIO`를 유지한다. 해당 그룹의 `EXT-X-MEDIA:TYPE=AUDIO` 줄과 음성 목록의 상대 주소 기준을 보존한다. 자동 화질은 가장 높은 `BANDWIDTH`를 고른다. 다른 그룹은 병합하지 않는다.
- 대상은 공통 시간축의 VOD, 188바이트 MPEG-TS, H.264 영상과 ADTS AAC 음성이다. 각 목록의 AES-128 키와 IV를 따로 적용한다. 그룹 안의 모든 외부 음성을 한 파일에 넣고 언어·이름·기본 표식을 보존한다. 기본 지정이 없으면 첫 음성을 사용한다. 분리 음성은 Matroska(`.mkv`)로 저장한다. 내장 음성은 기존 경로(`.mp4`)를 유지한다. 이전에 저장한 파일은 이름을 바꾸지 않고 재생하며 두 형식 모두 같은 `회차명_subtitles` 폴더를 쓴다.
- 그룹은 최대 16개 음성까지 지원하며 영상 조각당 64 MiB, 음성 조각당 4 MiB가 한도다. 혼합 내장·외부 그룹, 분리 fMP4, 바이트 범위, 불연속 시간축과 다른 코덱은 이 기능의 지원 범위 밖이다. 지원하지 않는 입력이나 필요한 음성의 누락을 감지하면 저장을 실패 처리하고 기존 파일을 유지한다. 분리 음성은 어시스턴트에 영상만 위임하지 않고 앱에서 병합한다. 기존에 완료된 무음 회차는 다운로드 메뉴에서 해당 회차를 삭제한 뒤 다시 내려받아야 한다. 삭제하면 함께 저장한 자막도 지워진다.
- 외부 자막은 `Track.headers`가 있으면 재생용 요청 정책으로 가져온다. 빈 헤더 객체도 영상 자격 증명을 상속하지 않는다. 회차별 `_subtitles` 폴더에 본문 형식에 맞게 `.ass`, `.ssa`, `.vtt`, `.srt`로 저장한다. 같은 이름에는 ` (2)`부터 번호를 붙인다. `.order-glitch.json`은 저장에 성공한 파일명만 확장의 `Track` 순서로 담는다. 재시작 후에도 이 순서를 사용하며 기존 파일이나 수동 추가 자막도 읽는다. 사용자 선택과 기본 언어 설정은 그대로 우선한다. 선택 자막의 다운로드 실패는 영상 저장을 막지 않는다.

`Video.audios`도 기존 계약을 유지한다. 독립된 표준 음성 목록을 새 API의 진입 목록으로 등록하고 반환된 URL을 `audios[].file`에 넣을 수 있다. `Track.headers`는 아래 **자막용** 계약이며 외부 오디오에 적용되는 새 기능은 아니다. 영상과 음성은 시간축·길이가 맞아야 한다.

## 외부 ASS와 자막별 헤더

```js
video.subtitles = [{
  file: "https://subtitles.example/episode/en.ass",
  label: "English",
  headers: {Referer: "https://reader.example/"}
}];
```

`headers`가 있으면 `{}`도 새 로더를 선택한다. 일반 재생과 AI 번역 모두 이 자막 URI에 묶인 동일한 헤더와 본문을 사용한다. 영상의 Cookie/Authorization/Referer를 덧붙이지 않는다. 원본 ASS의 UTF-8 텍스트를 먼저 받아 네이티브 자막으로 추가하고 같은 본문을 번역에 재사용한다. 트랙 선택 표시는 원래 URI/label 정체성을 유지한다.

이 경로의 자막은 공개 HTTP(S) URI만 가능하다. 파일당 4 MiB, UTF-8, HTTP 200이어야 한다. 플레이어별 캐시는 최근 최대 4개(최대 약 16 MiB)이며 영상 교체·종료 때 비운다. ASS 스타일과 태그 보존은 기존 번역 파서를 사용하며, 원본 도형을 번역하거나 bitmap 자막에 OCR을 적용하지 않는다.

자막을 불러오지 못하면 오류 문구는 `Subtitle request failed: <사유>`다. 사유는 고정 영어 문구이며 주소·헤더 값을 담지 않는다.

| 사유 | 뜻 |
|---|---|
| `HTTP <상태 코드>` | 응답이 200이 아님(redirect를 따라간 뒤의 최종 응답 기준) |
| `too large` | 4 MiB 초과 |
| `not UTF-8` | 본문이 UTF-8이 아님 |
| `closed` | 받는 중에 영상이 바뀌거나 재생이 끝남 |
| `Media request failed` | 주소 조회·공개 주소 검사·연결·TLS·redirect 단계 실패 |
| `Media response failed` | 본문을 받는 중 끊김 또는 35초 제한 |
| `connection` | 그 밖의 연결 실패(출구 노드가 꺼진 경우 포함) |

`headers`가 없는 기존 확장은 기존 네이티브 외부 자막 경로를 유지한다. 그 경로의 AI 번역에서는 선택 자막이 속한 Video의 헤더를 우선 사용한다. 여러 Video가 동일한 자막 주소를 공유하면 현재 선택 영상에 연결된 값을 우선한다. 구형 네이티브 경로의 전역 헤더 상속과 별도 AI HTTP 로더까지 새 보안 계약으로 바뀐 것은 아니다. 일관성이 필요한 확장은 명시적 `headers`를 사용한다.

## 요청 정책과 수명

- 새 HLS/명시적 자막 헤더 경로는 URI와 매 redirect 목적지를 검증한다. 공개 주소만 허용하고 DNS의 모든 답변을 검사한 뒤 검사한 IP에 직접 연결한다. 같은 영상 목록에 있는 같은 소스의 화질끼리는 출처·SNI 프록시·인증서 검사 설정이 같을 때 처음 검사한 IP와 연결을 다시 쓴다(요청마다 DNS·TLS를 새로 하지 않는다). 연결에 실패하면 다음 요청에서 다시 조회·검사한다. 사설·루프백·링크 로컬·일부 특수 주소와 IPv4-mapped IPv6 등을 거절한다. TLS의 호스트명은 원래 URL을 유지한다.
- redirect는 최대 3회, HTTPS→HTTP 이동은 거절한다. HLS는 도착한 출처에 명시된 헤더만 사용한다. 자막은 최초 자막 출처에만 헤더가 있으며 다른 출처로는 전파하지 않는다. redirect 응답의 Cookie를 자동 저장·전파하지 않는다.
- Host/Connection/Content-Length/Transfer-Encoding/Proxy-Authorization/Range 등 전송 제어 헤더와 줄바꿈 문자는 입력 헤더에서 거절한다. Range는 플레이어의 정상 단일 바이트 범위 요청만 전달한다. Accept-Encoding은 identity로 고정한다.
- 앱의 인증서 오류 설정은 유지한다. SNI 우회가 켜져 있으면 `https` 요청은 검사한 IP를 지정해 앱의 SNI 우회 프록시를 거치며 IP 고정과 TLS 호스트명은 그대로다. 출구 노드처럼 공개 목적지 IP 고정을 보장하지 못하는 경로에서는 **등록과 새 API 요청이 실패한다**(위 "등록 거절과 폴백"). 이 경우 직접 연결로 폴백하지 않는다. 기존 URL 프록시/기존 자막 경로는 그대로다.
- DNS·연결 제한은 각각 15초, 실제 HTTP 요청은 35초 제한이다. 취소·세션 종료는 해당 세션의 요청을 중단한다. 공유 연결은 마지막 세션을 닫을 때 정리한다. 응답과 로그 오류에 URI·본문·헤더 값을 넣지 않는다.
- 프록시 전체 세션은 기존과 같이 최대 32개다. 새 세션의 최대 수명은 등록 후 4시간이다. 재생과 다운로드가 같은 주소를 사용하면 둘 다 끝날 때까지 세션을 유지한다. 다음 화를 미리 준비했다가 열지 않으면 목록을 버릴 때 세션도 정리한다. 미사용 후보를 버릴 때는 `await releaseHlsPlaylistUrl(localUrl)`로 즉시 정리할 수 있다. 이미 정리한 URL이면 `false`, 정리했으면 `true`를 반환한다. 반환한 Video가 아직 재생 중인 동안 호출하지 않는다.
- 세션은 확장 호출이 도는 작업자가 아니라 앱(재생기) 쪽에 만들어진다. 그래서 재생 종료와 `releaseHlsPlaylistUrl`이 실제로 세션을 닫고, 작업자가 교체되어도 재생 중인 세션은 유지된다. 마지막 사용자가 세션을 닫은 뒤에는 그 URL이 404이므로 다시 재생하려면 `getVideoList`에서 새로 등록한다. `createHlsProxyUrl`의 세션도 같은 곳에 만들어지며 계약은 그대로다.
- 등록 뒤에 그 소스의 출구 노드가 켜지면 세션의 모든 요청이 404로 실패한다. 직접 연결로 나가지 않는다. 출구를 끄면 남은 수명 동안 다시 응답한다.
- 새 경로는 기존 프록시의 URI 재작성·loopback 서버·플레이어 소유권을 재사용한다. 기존 원격 목록 선읽기 캐시는 새 본문 세션에 적용하지 않는다. 진입 목록을 처음 GET할 때 본문이 제공된 음성 목록 최대 두 개의 첫 조각을 각각 512 KiB까지 한 번 선읽기한다. 바이트 범위 목록과 키는 선읽기하지 않는다. 선읽기에 실패하거나 한도를 넘기면 실제 요청 때 다시 받는다.

## 기여자 검증

- JS 브리지: `test/glitch/eval/javascript/media_input_glitch_test.dart`와 독립 모의 확장 두 개(`fixtures/hls_master_glitch.js`, `fixtures/hls_variants_glitch.js`).
- 주소·헤더·redirect·DNS 고정: `test/glitch/services/http/media_request_glitch_test.dart`.
- 마스터·화질·음성 목록, 세션 한도·해제: `test/glitch/services/http/hls_input_glitch_test.dart`.
- 자막 헤더·캐시·취소: `test/glitch/modules/anime/utils/subtitle_tracks_glitch_test.dart`.
- 분리 음성 저장과 실패 시 원본 보호는 `test/glitch/services/download_engine/hls_glitch_test.dart`, 자막 동반 저장은 `runner_glitch_test.dart`에서 검사한다.
- 실제 네이티브 재생: `test/glitch/modules/anime/hls_input_player_glitch_test.dart`. `fixtures/hls_input_media_glitch.py`로 생성한 무음 합성 자료와 `GLITCH_HLS_INPUT_MEDIA`, `GLITCH_LIBMPV`, 임시 HOME, `GLITCH_TEST_KEYCHAIN_LIBRARY`가 필요하다. 없으면 해당 테스트는 skip이며 통과 증거로 세지 않는다. 실제 앱 비밀 저장소 호출은 테스트에서 차단한다. 기존 자막 하네스도 같은 키체인 격리 도우미를 사용한다.

Android·iOS·Windows·Linux 실기기 지원 인증은 이 문서의 소스 계약만으로 대신할 수 없다. Mac의 선택한 네이티브 라이브러리 검증 결과와 앱에 고정된 배포 바이너리의 검증 범위도 구분한다. 실행한 테스트·플랫폼·지원 커밋은 작업 완료 보고를 확인한다. FFmpeg 또는 확장 저장소 수정은 이 기능에 포함하지 않는다.
