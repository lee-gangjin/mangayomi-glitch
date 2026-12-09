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
3. **자동 병합 (Sync Fork)**
   - **원작자에 새 커밋이 있고 로컬 워킹 트리가 깨끗한 경우(`git status --porcelain` 출력 없음)**:
     - `git merge upstream/glitch-github`을 실행해 원작자의 최신 변경 사항을 현재 `glitch-github` 브랜치에 자동으로 반영합니다.
     - 충돌(conflict)이 발생하면 임의로 코드를 삭제하거나 덮어쓰지 말고, 기존 독자 수정 내역과 원작자 변경 내역을 모두 보존하는 방향으로 신중히 해결합니다. 판단이 모호한 경우 사용자에게 알리고 확인을 받습니다.
     - 병합이 완료되면 `git push origin glitch-github`으로 내 포크 원격 저장소(`origin`)에도 동기화합니다.
   - **로컬에 커밋되지 않은 수정 중인 파일이 있는 경우**:
     - 임의로 덮어쓰거나 `stash`하지 말고, 먼저 사용자에게 미커밋 변경 사항이 있음을 알린 뒤 동기화 진행 여부를 확인합니다.
