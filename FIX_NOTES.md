# 남은 수정 / 개선 예정 목록

이미 반영·빌드 완료된 항목은 제거하고, 보류 중이거나 추후 검토할 항목만 남겨둔 메모입니다.

---

## 1. 다음 빌드(v0.9.668+) 포함 대기 (코드 수정 완료, 미빌드)

- **SNI 파편화 & 인증서 검증 무시 기본값 ON** (`6ba97b38`)
- **망가바카 트래커 라이브러리 5개 섹션 추가** (`4c827722`)
  - `Continue reading`, `Plan to read`, `Popular`, `Top Rated`, `Latest`
- **망가바카 제목 한국어 우선 표시** (`9de30b01`)
  - `ko` 대표 제목 → `ko` 기타 제목 → 기본 `title`/영어 순

---

## 2. Live Sync 잔여 항목

- **`traffic_glitch.dart` 디바운스 캐시**: 기존 `traffic_glitch_test.dart`가 `add()` 직후 파일 내용을 바로 검증하므로 보류.
- **작품별 트래킹(`tracks`) 실시간 동기화 지원 검토**: 현재 백업/복원에는 포함되나(`3` 트래킹 / `8` 트래커 로그인), Live Sync `v3` 프로토콜 스키마에는 `tracks` 엔티티가 없어 모바일↔PC 실시간 공유 미지원. (서버 프로토콜 확장 또는 `settings` JSON 필드 우회 여부 추후 검토)

---

## 3. 인프라 / 기타 후보

- **`ko-translator-npu` 정식 `QAIRT W4A16` 번들 전환 (선택)**: 현재 `qwen3-1.7b-15k-v1-q4_k_m.gguf` + `geniex-android:0.13.0`은 반영 완료. 추후 정식 `QAIRT W4A16` `.zip`/`manifest.json` 생성 시 교체 검토.
- *(참고: 오라클 `ngrok`은 계속 유지)*
