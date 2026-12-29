# Mangayomi Glitch 에이전트 작업 규칙

이 문서는 `lee-gangjin/mangayomi-glitch` 포크 저장소에서 AI 에이전트가 작업할 때 준수해야 하는 프로젝트 전용 규칙입니다.

---

## 1. 원격 저장소 구성

- `origin`: `https://github.com/lee-gangjin/mangayomi-glitch.git` (내 포크 저장소, 기본 브랜치: `glitch-github`)
- `upstream`: `https://github.com/01826B/mangayomi-glitch.git` (원작자 저장소, 기본 브랜치: `glitch-github`)

---

## 2. 작업 시작 전 자동 Sync Fork 규칙

이 저장소에서 작업을 시작할 때, 에이전트는 사용자가 별도로 요청하지 않아도 **원작자 저장소(`upstream`)와의 동기화(Sync Fork)를 먼저 확인하고 자동으로 처리**합니다.

1. **`upstream` 원격 저장소 확인 및 등록**
   - `git remote get-url upstream`을 확인해 등록되어 있지 않으면 자동으로 추가합니다:
     ```powershell
     git remote add upstream https://github.com/01826B/mangayomi-glitch.git
     ```
2. **원격 변경 사항 확인 (`fetch`)**
   - `git fetch origin` 및 `git fetch upstream`을 실행합니다.
   - `git log HEAD..upstream/glitch-github --oneline`으로 원작자(`upstream/glitch-github`)에 새로 올라온 커밋이 있는지 확인합니다.
3. **자동 병합 (Sync Fork — `verify` 경유)**
   - **원작자에 새 커밋이 있고 로컬 워킹 트리가 깨끗한 경우(`git status --porcelain` 출력 없음)**:
     - `glitch-github`에 직접 병합하지 않고, 먼저 `verify` 브랜치를 `glitch-github` 최신 상태에 맞춘 뒤 `git merge upstream/glitch-github`으로 원작자 변경 사항을 `verify`에 병합합니다.
     - 충돌(conflict)이 발생하면 임의로 코드를 삭제하거나 덮어쓰지 말고, 기존 독자 수정 내역과 원작자 변경 내역을 모두 보존하는 방향으로 신중히 해결합니다. 판단이 모호한 경우 사용자에게 알리고 확인을 받습니다.
     - 병합 후 `git push origin verify`로 푸시하여 3절의 경량 검증(`.github/workflows/verify_glitch.yml`) 통과를 확인한 뒤에만 `glitch-github`에 병합·푸시합니다.
   - **로컬에 커밋되지 않은 수정 중인 파일이 있는 경우**:
     - 임의로 덮어쓰거나 `stash`하지 말고, 먼저 사용자에게 미커밋 변경 사항이 있음을 알린 뒤 동기화 진행 여부를 확인합니다.

---

## 3. 고정 검증 브랜치(`verify`) 기반 검증 규칙

로컬 환경에 `flutter`/`dart` SDK 등 검증 도구가 없거나 변경 영향이 있는 작업을 반영할 때는, **`glitch-github` 본 브랜치에 직접 푸시하지 않고 고정 검증 브랜치(`verify`)에서 GitHub Actions 검증을 먼저 통과**시킨 뒤 병합합니다.

1. **검증 브랜치(`verify`) 준비 및 동기화**
   - `verify` 브랜치가 없으면 `glitch-github`에서 1회 생성해 `origin`에 푸시해 두고 계속 재사용합니다.
   - 새 작업을 시작할 때는 `git checkout verify` 후 `git merge --ff-only glitch-github`으로 본 브랜치 최신 상태에 맞춥니다. 히스토리가 분기되어 fast-forward가 불가능하면 `git merge glitch-github`으로 맞춥니다(`git reset --hard` + `force push` 금지).
   - 모든 코드 수정·신규 테스트 작성·검증 워크플로 반영은 `verify` 브랜치에서만 커밋·푸시합니다.
2. **경량 검증 워크플로 실행 (`.github/workflows/verify_glitch.yml`)**
   - `push: branches: [verify]` (및 `workflow_dispatch`)로만 트리거되는 포크 전용 워크플로를 사용합니다.
   - APK/Windows 릴리스 **빌드는 실행하지 않고**, `flutter analyze --no-fatal-infos --no-fatal-warnings`, 관련/신규 `flutter test`, 수정한 워크플로 YAML 문법 검사 등 필수 검증만 빠르게 수행합니다.
3. **결과 확인 및 통과 전 병합 금지**
   - `gh run watch` / `gh run view --log-failed` 등으로 실행 결과를 직접 확인합니다.
   - 실패 항목이 있으면 `verify` 브랜치에서만 수정·재푸시해 **모든 검증이 통과할 때까지 반복**합니다. 검증 실패 상태에서는 절대 `glitch-github`에 병합하거나 푸시하지 않습니다.
4. **병합 및 유지**
   - 검증이 모두 통과하면 `glitch-github` 브랜치로 이동해 `verify`를 **일반 Merge 또는 Fast-Forward로만 병합**하고(히스토리 분기 방지를 위해 Squash/Rebase 금지) `git push origin glitch-github`으로 반영합니다.
   - `verify` 브랜치와 `.github/workflows/verify_glitch.yml`은 포크 전용(업스트림 충돌 없음, 평소 자동 실행 안 됨)이므로 **삭제하지 않고 계속 재사용**합니다.
   - 사용자가 별도로 요청하지 않는 한, 병합·푸시 직후 릴리스 빌드 워크플로는 실행하지 않습니다.
