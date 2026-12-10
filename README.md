# orca_all — Orca 폐쇄망 통합 오프라인 설치파일 빌더 (Windows x64)

인터넷 연결이 차단된 **폐쇄망 Windows x64 (Non-WSL)** 환경에서 **Orca Desktop**과 추가 기능들을 **단일 `.exe` 설치파일** 하나로 한 번에 설치할 수 있도록 패키징하는 빌드 저장소입니다.

## 단일 설치파일에 포함되는 기능

1. **Orca Desktop (공식 Windows x64 최신 릴리스)**
   - **Orca 브라우저 사용**: Electron 내장 Chromium 브라우저
   - **에이전트 브라우저 사용**: 번들된 `agent-browser-win32-x64.exe` 드라이버
   - **컴퓨터 사용 (Computer Use)**: 번들된 Windows 전용 `runtime.ps1` (Windows 내장 PowerShell/.NET UIAutomation 사용, 추가 다운로드 불필요)
   - `orca` CLI (`resources\bin`) 사용자 `PATH` 자동 등록
2. **에이전트에 Orca 스킬 제공 (완전 오프라인 자동 배치)**
   - **에이전트 오케스트레이션** (`orchestration`)
   - **에이전트 브라우저 사용** (`orca-cli`)
   - **컴퓨터 사용** (`orca-computer-use`)
   - **Qwen Code** 및 **OpenCode**가 공통으로 읽는 `%USERPROFILE%\.agents\skills`에 무조건 배치되며, PC에 이미 설치된 다른 에이전트도 자동 감지해 함께 반영합니다.
3. **서비스 연동 — GitLab (`glab`)**
   - 공식 GitLab CLI (`glab.exe`) 설치 및 사용자 `PATH` 자동 등록
   - 폐쇄망 환경 변수 자동 설정 (`GLAB_CHECK_UPDATE=false`, `GLAB_SEND_TELEMETRY=false`)
   - 시작 메뉴 도우미 제공: **사내 GitLab 로그인 설정** (`gitlab-login.cmd`), **설치 상태 확인** (`verify-offline-setup.cmd`)

> 관리자 권한 없이 **현재 사용자 계정(`HKCU` / `%LOCALAPPDATA%`)** 으로 설치되므로 권한이 제한된 사내 PC에서도 동작합니다.

---

## 단일 설치파일 생성 방법

### 방법 1: GitHub Actions에서 1클릭 생성 (추천)

1. GitHub 저장소의 **Actions** 탭으로 이동합니다.
2. **Build Offline Orca Windows x64 Installer** 워크플로우를 선택하고 **Run workflow**를 클릭합니다.
3. `orca_version` / `glab_version`은 기본값 `latest`로 두거나 원하는 버전 태그(예: `v1.4.304`, `v1.138.0`)를 입력합니다.
4. 빌드가 완료되면 **Releases** 탭(또는 Workflow Artifacts)에서 `Orca-Offline-Bundle-...-win64.exe` 단일 파일과 `.sha256` 파일을 내려받아 폐쇄망으로 반입합니다.

### 방법 2: 인터넷 되는 PC에서 로컬 빌드

- **Windows (PowerShell + NSIS 필요)**
  ```powershell
  winget install NSIS.NSIS
  .\scripts\build.ps1
  ```
- **Linux / macOS (`nsis`, `curl`, `jq`, `unzip` 필요)**
  ```bash
  ./scripts/build.sh
  ```

생성된 파일은 `dist/Orca-Offline-Bundle-<orca>-glab-<glab>-win64.exe`에 저장됩니다.

---

## 폐쇄망 Windows x64 PC 설치 및 사용 방법

1. **설치 실행**
   - 일반 설치: `Orca-Offline-Bundle-...-win64.exe` 더블클릭
   - 무인(사일런트) 배포:
     ```cmd
     Orca-Offline-Bundle-...-win64.exe /S
     ```
2. **설치 상태 확인**
   - 시작 메뉴 → **Orca 오프라인 번들** → **설치 상태 확인** 실행
   - `orca`, `glab`, 3개 오프라인 스킬(`orca-cli`, `orchestration`, `orca-computer-use`), `agent-browser`, `runtime.ps1` 정상 여부를 한 번에 확인합니다.
3. **사내 Self-Hosted GitLab 로그인 (최초 1회)**
   - 시작 메뉴 → **Orca 오프라인 번들** → **사내 GitLab 로그인 설정** 실행
   - 사내 GitLab 호스트 주소(예: `gitlab.internal.company.com`)와 Personal Access Token(`api`, `read_repository`, `write_repository`)을 입력합니다.
   - 이후 Orca → **서비스 연동 → GitLab → 다시 확인**을 누르면 `연결됨`으로 표시됩니다.

---

## 참고사항

- **Qwen Code / OpenCode 설치 순서 무관**: 본 설치파일을 먼저 실행해도 `%USERPROFILE%\.agents\skills`에 Orca 스킬이 미리 설치되므로, 나중에 Qwen Code나 OpenCode를 설치해도 즉시 인식됩니다.
- **사내 사설 CA 인증서**: 사내 GitLab이 자체 서명(사설 CA) HTTPS 인증서를 사용하는 경우, Windows 신뢰할 수 있는 루트 인증 기관 또는 `glab config set skip_tls_verify true --host <호스트>` / `NODE_EXTRA_CA_CERTS` 설정이 추가로 필요할 수 있습니다.
- **제거**: Windows **설정 → 앱**에서 `Orca All-in-One Offline Bundle` 제거 시 `glab` 및 번들 도우미가 제거되며, Orca Desktop 자체는 기존 `Orca` 항목에서 개별 제거할 수 있습니다.