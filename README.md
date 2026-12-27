<p align="center">
  <img width="180px" height="180px" src="assets/app_icons/toonviewer-icon.png"/>
</p>

# 툰뷰어 (ToonViewer)

[Mangayomi](https://github.com/kodjodevf/mangayomi) 및 [Mangayomi Glitch](https://github.com/01826B/mangayomi-glitch) 기반의 **Android / Windows 개인 커스텀 포크**입니다.  
만화·소설·애니메이션 감상, 다중 트래커 자동/일괄 연동, 완전 백업·복원, SNI 파편화 및 인앱 자동 업데이트를 중심으로 개선하고 있습니다.

---

## 주요 커스텀 기능

### 1. 트래커 연동 & 자동 트래킹
- **MangaBaka 트래커 지원**: 개인 라이브러리 섹션(`Continue reading`, `Plan to read`, `Popular`, `Top Rated`, `Latest`), 최근 갱신순 정렬, 한국어 제목 우선 표시
- **보관함 추가 시 자동 트래킹**: 설정에서 활성화하면 작품을 보관함에 추가할 때 선택한 트래커에 자동으로 검색·연결
  - 모든 트래커(`TrackerProviders`)를 동적 체크박스로 개별 선택 가능
  - 초기 상태 자동 결정(읽은 회차 3화 이하: 예정 / 초과: 감상·읽는 중), 미연동 작품 완료 안내 팝업
  - 교차 매칭 순서 보장: `MangaBaka → AniList`, `Trakt → Simkl`
- **트래커 일괄 연동·이동 (`A → B`)**: 기존 트래커 기록을 다른 트래커로 복사 또는 이동 (실패 사유 표시 지원)
- **Trakt → Simkl 외부 ID 교차 매칭**: Trakt의 `imdb` / `tmdb` / `tvdb` ID와 영문 제목·연도를 활용해 Simkl `/search/id`로 정확하게 매칭하고, Simkl 검색 결과에 연도·화수·타입(`anime_type`) 표시
- **트래커 안정화 & UTF-8 통일**: AniList, Kitsu, MyAnimeList, Simkl, Trakt, MangaBaka의 JSON 응답을 `utf8.decode(bodyBytes)`로 통일해 한글/비영어권 깨짐 방지

### 2. 완전 백업 / 복원
- **선택지 기반 백업**: 보관함(0), 카테고리(1), 챕터/에피소드(2), 트래킹(3), 기록(4), 업데이트(5), 앱/Glitch 설정(6), 소스 설정(7), 민감한 설정 포함(8), 확장 및 저장소(9), 커스텀 버튼(10)
- **Glitch 전체 설정 & 비밀키 포함**:
  - 일반 설정(선택지 `6`): 번역/업스케일/리더/네트워크/자동 트래킹 설정, 라이브 싱크 모드·기기명, 캐스트 리모컨 설정 등
  - 민감한 설정(선택지 `8`, 기본 선택됨): 트래커 로그인 토큰(`trackPreferences`), 라이브 싱크 서버 링크·계정 토큰(`glitch_live_sync_v1`), E2EE 암호화 키, 원격 업스케일/어시스턴트 토큰, AI API 키, WireGuard 출구 노드 비밀키
- **복원 안전성 보강**: 부분 백업 복원 시 기존 설정 보호 및 고아 데이터 정리, 복원 직후 캐시/Provider 즉시 갱신

### 3. 네트워크 & 확장 저장소 안정화
- **Windows WebView2 SNI 파편화 프록시 연결**: 일반 SNI 파편화 포트를 Windows WebView2에도 연결해 차단 도메인 접속 및 이미지 로딩 개선
- **확장 저장소 새로고침 무한 로딩 방지**: 요청·저장소별 타임아웃, 병렬 조회 및 UTF-8 디코딩 적용
- **upstream 최신 반영**: Cloudflare 헤더/WebView·쿠키 처리 개선 등 원작자(`01826B/mangayomi-glitch`) 변경 사항 주기적 병합

### 4. 기타 편의 & 안정성
- **로컬 NPU 번역**: `qwen3-1.7b-15k-v1-q4_k_m.gguf` + `geniex-android` 기반 오프라인 번역 지원
- **인앱 업데이트 피드 & 한글 깨짐 수정**: `toonviewer-feed/latest.json` 기반 Android/Windows 자동 업데이트 확인 및 릴리스 노트 UTF-8 디코딩
- **전수 조사 버그 수정**: HTTP/HLS 스트림 누수 방지, `wipeManga` 고아 챕터 정리, `changed_part` 트랜잭션 경쟁 상태 가드, 애니 플레이어 `ValueNotifier` 해제, 스크린샷/자막/노벨/자동백업 null·`mounted` 가드

---

## 다운로드 및 설치

- GitHub [Releases 페이지](https://github.com/lee-gangjin/mangayomi-glitch/releases)에서 최신 **Android APK (`arm64-v8a`)** 및 **Windows x64 ZIP**을 내려받을 수 있습니다.
- 인앱 업데이트는 `toonviewer-feed` 릴리스의 `latest.json`을 사용합니다.

> **참고 (Android)**  
> 개인 서명 APK 사이드로드 특성상 설치 시 Google Play Protect의 *"안전하지 않은 앱 차단됨"* 안내가 표시될 수 있습니다.

---

## 빌드 & 릴리스 워크플로

모든 배포 빌드는 **GitHub Actions**에서 수행합니다.

| 워크플로 | 대상 | 산출물 |
|---|---|---|
| `.github/workflows/build_android_apk.yml` | Android (`arm64-v8a`) | `ToonViewer-vX.Y.Z-android-arm64-v8a.apk` |
| `.github/workflows/build_windows_zip.yml` | Windows (`x64`) | `ToonViewer-vX.Y.Z-windows-x64.zip` |

- `Analyze` 단계에서 정적 분석 통과 후 빌드가 진행됩니다.
- 릴리스 노트(`notes`) 입력을 비워두면 직전 `v*` 태그 ~ 현재 `HEAD`의 커밋 요약이 **GitHub Release와 `latest.json`에 자동 기록**됩니다.

---

## 참고 / 알려진 제약

- **Live Sync 트래킹 동기화**: 현재 `tracks`(작품별 트래커 연결 내역)는 **백업/복원에는 포함**되지만, Live Sync `v3` 프로토콜 스키마 미지원으로 실시간 동기화에는 아직 포함되지 않습니다. (추후 검토 목록은 [FIX_NOTES.md](FIX_NOTES.md) 참고)
- **기여 및 동기화**: 본 저장소는 `origin` (`lee-gangjin/mangayomi-glitch`, 브랜치 `glitch-github`)에서 관리하며 원작자 `upstream` (`01826B/mangayomi-glitch`)과 동기화합니다.

---

## License

    Copyright 2023 Moustapha Kodjo Amadou

    Licensed under the Apache License, Version 2.0 (the "License");
    you may not use this file except in compliance with the License.
    You may obtain a copy of the License at

    http://www.apache.org/licenses/LICENSE-2.0

    Unless required by applicable law or agreed to in writing, software
    distributed under the License is distributed on an "AS IS" BASIS,
    WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
    See the License for the specific language governing permissions and
    limitations under the License.
