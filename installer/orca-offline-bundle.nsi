; Orca All-in-One Offline Installer for Windows x64 (No WSL)
; Bundles:
;   1. Official Orca Desktop Windows x64 installer (Chromium browser, agent-browser,
;      Windows Computer Use runtime.ps1, and offline bundled skills included)
;   2. Automatic PATH registration for Orca CLI + offline skill installation
;      (orca-cli, orchestration, orca-computer-use) for Qwen Code & OpenCode (~/.agents/skills)
;   3. Official GitLab CLI (glab) Windows x64 binary + PATH registration +
;      offline environment flags + self-hosted GitLab login helper
;
; Designed for air-gapped Windows x64 environments with no administrator privileges required.

Unicode true

!include "MUI2.nsh"
!include "LogicLib.nsh"
!include "x64.nsh"
!include "path-helpers.nsh"

!ifndef ORCA_VERSION
  !define ORCA_VERSION "0.0.0"
!endif
!ifndef GLAB_VERSION
  !define GLAB_VERSION "0.0.0"
!endif
!ifndef ORCA_SETUP_PATH
  !error "ORCA_SETUP_PATH must be defined via -DORCA_SETUP_PATH=..."
!endif
!ifndef GLAB_EXE_PATH
  !error "GLAB_EXE_PATH must be defined via -DGLAB_EXE_PATH=..."
!endif
!ifndef OUTPUT_FILE
  !define OUTPUT_FILE "dist\Orca-Offline-Bundle-win64.exe"
!endif

!define BUNDLE_NAME "Orca All-in-One Offline Bundle"
!define BUNDLE_DIR "$LOCALAPPDATA\OrcaOfflineBundle"
!define GLAB_DIR "$LOCALAPPDATA\Programs\glab"
!define GLAB_BIN_DIR "${GLAB_DIR}\bin"
!define STARTMENU_DIR "$SMPROGRAMS\Orca 오프라인 번들"
!define UNINSTALL_REG_KEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\OrcaOfflineBundle"

Name "${BUNDLE_NAME} (Orca ${ORCA_VERSION} + glab ${GLAB_VERSION})"
OutFile "${OUTPUT_FILE}"
InstallDir "${BUNDLE_DIR}"
RequestExecutionLevel user
ShowInstDetails show
ShowUninstDetails show

; Orca setup is already LZMA-compressed; zlib gives fast build & fast extraction while still compressing glab.exe well.
SetCompressor /SOLID zlib

; ---------------- Modern UI Settings ----------------
!define MUI_ABORTWARNING
!define MUI_WELCOMEPAGE_TITLE "Orca 폐쇄망 통합 오프라인 설치"
!define MUI_WELCOMEPAGE_TEXT "이 설치 프로그램은 인터넷 연결 없이 다음 항목을 한 번에 설치합니다:$\r$\n$\r$\n• Orca Desktop (${ORCA_VERSION}) — 내장 브라우저, agent-browser, Windows Computer Use 포함$\r$\n• Orca CLI PATH 등록 및 에이전트 스킬 오프라인 설치$\r$\n  (에이전트 오케스트레이션 / 브라우저 사용 / 컴퓨터 사용 — Qwen Code, OpenCode 지원)$\r$\n• GitLab CLI (glab ${GLAB_VERSION}) 설치 및 폐쇄망 환경 설정$\r$\n$\r$\n관리자 권한 없이 현재 사용자 계정으로 설치됩니다."

!define MUI_FINISHPAGE_TITLE "Orca 오프라인 통합 설치 완료"
!define MUI_FINISHPAGE_TEXT "Orca Desktop, 오프라인 에이전트 스킬, GitLab CLI(glab) 설치가 완료되었습니다.$\r$\n$\r$\n• 사내 GitLab 연동: 시작 메뉴의 [Orca 오프라인 번들 → 사내 GitLab 로그인 설정]을 실행하세요.$\r$\n• 설치 검증: 시작 메뉴의 [Orca 오프라인 번들 → 설치 상태 확인]으로 점검할 수 있습니다."
!define MUI_FINISHPAGE_RUN
!define MUI_FINISHPAGE_RUN_TEXT "Orca 실행하기"
!define MUI_FINISHPAGE_RUN_FUNCTION LaunchOrca

!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_COMPONENTS
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH

!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES

!insertmacro MUI_LANGUAGE "Korean"
!insertmacro MUI_LANGUAGE "English"

; ---------------- Global Variables ----------------
Var OrcaInstallDir
Var OrcaExePath
Var OrcaCliExePath
Var OrcaCliBinDir

; ---------------- Helper Functions ----------------
Function .onInit
  ${IfNot} ${RunningX64}
    MessageBox MB_OK|MB_ICONSTOP "이 설치 파일은 64비트 Windows (x64) 전용입니다." /SD IDOK
    Abort
  ${EndIf}
  SetRegView 64
  InitPluginsDir
  StrCpy $OrcaInstallDir ""
  StrCpy $OrcaExePath ""
  StrCpy $OrcaCliExePath ""
  StrCpy $OrcaCliBinDir ""
FunctionEnd

Function un.onInit
  SetRegView 64
FunctionEnd

; Attempts to locate installed Orca directory across default per-user, per-machine,
; and HKCU/HKLM Uninstall registry locations.
Function LocateOrcaInstallDir
  Push $0
  Push $1
  Push $2
  Push $3

  StrCpy $OrcaInstallDir ""

  ; 1) Default electron-builder per-user path
  ${If} ${FileExists} "$LOCALAPPDATA\Programs\Orca\resources\bin\orca.exe"
    StrCpy $OrcaInstallDir "$LOCALAPPDATA\Programs\Orca"
    Goto done
  ${EndIf}

  ; 2) Default per-machine 64-bit path
  ${If} ${FileExists} "$PROGRAMFILES64\Orca\resources\bin\orca.exe"
    StrCpy $OrcaInstallDir "$PROGRAMFILES64\Orca"
    Goto done
  ${EndIf}

  ; 3) Enumerate HKCU Uninstall keys (64-bit view)
  SetRegView 64
  StrCpy $0 0
  ${Do}
    EnumRegKey $1 HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall" $0
    ${If} $1 == ""
      ${ExitDo}
    ${EndIf}
    ReadRegStr $2 HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\$1" "DisplayName"
    ${If} $2 == "Orca"
      ReadRegStr $3 HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\$1" "InstallLocation"
      ${If} $3 != ""
      ${AndIf} ${FileExists} "$3\resources\bin\orca.exe"
        StrCpy $OrcaInstallDir "$3"
        Goto done
      ${EndIf}
    ${EndIf}
    IntOp $0 $0 + 1
  ${Loop}

  ; 4) Enumerate HKLM Uninstall keys (64-bit view)
  StrCpy $0 0
  ${Do}
    EnumRegKey $1 HKLM "Software\Microsoft\Windows\CurrentVersion\Uninstall" $0
    ${If} $1 == ""
      ${ExitDo}
    ${EndIf}
    ReadRegStr $2 HKLM "Software\Microsoft\Windows\CurrentVersion\Uninstall\$1" "DisplayName"
    ${If} $2 == "Orca"
      ReadRegStr $3 HKLM "Software\Microsoft\Windows\CurrentVersion\Uninstall\$1" "InstallLocation"
      ${If} $3 != ""
      ${AndIf} ${FileExists} "$3\resources\bin\orca.exe"
        StrCpy $OrcaInstallDir "$3"
        Goto done
      ${EndIf}
    ${EndIf}
    IntOp $0 $0 + 1
  ${Loop}

done:
  ${If} $OrcaInstallDir != ""
    StrCpy $OrcaExePath "$OrcaInstallDir\Orca.exe"
    StrCpy $OrcaCliBinDir "$OrcaInstallDir\resources\bin"
    StrCpy $OrcaCliExePath "$OrcaCliBinDir\orca.exe"
  ${EndIf}

  Pop $3
  Pop $2
  Pop $1
  Pop $0
FunctionEnd

Function WaitAndLocateOrca
  Push $0
  StrCpy $0 0
  ${Do}
    Call LocateOrcaInstallDir
    ${If} $OrcaInstallDir != ""
      ${ExitDo}
    ${EndIf}
    IntOp $0 $0 + 1
    ${If} $0 >= 30
      ${ExitDo}
    ${EndIf}
    Sleep 500
  ${Loop}
  Pop $0
FunctionEnd

Function LaunchOrca
  ${If} $OrcaExePath != ""
  ${AndIf} ${FileExists} "$OrcaExePath"
    Exec '"$OrcaExePath"'
  ${EndIf}
FunctionEnd

; ---------------- Install Sections ----------------

Section "Orca Desktop (${ORCA_VERSION}) [필수]" SecOrca
  SectionIn RO

  DetailPrint "============================================================"
  DetailPrint "[1/3] Orca Desktop (${ORCA_VERSION}) 설치를 시작합니다..."
  DetailPrint "      (내장 Chromium 브라우저, agent-browser, Windows Computer Use 포함)"
  DetailPrint "============================================================"

  SetOutPath "$PLUGINSDIR"
  File "/oname=orca-windows-setup.exe" "${ORCA_SETUP_PATH}"

  DetailPrint "공식 Orca 설치 프로그램 실행 중 (무인 설치)..."
  ExecWait '"$PLUGINSDIR\orca-windows-setup.exe" /S' $0
  ${If} $0 != 0
    DetailPrint "[경고] Orca 설치 프로그램 종료 코드: $0"
    MessageBox MB_OK|MB_ICONEXCLAMATION "Orca 설치 중 오류 코드($0)가 반환되었습니다. 실행 중인 Orca를 종료한 뒤 다시 시도해주세요." /SD IDOK
    Abort
  ${EndIf}

  Delete "$PLUGINSDIR\orca-windows-setup.exe"

  Call WaitAndLocateOrca
  ${If} $OrcaInstallDir == ""
    DetailPrint "[오류] 설치된 Orca 경로를 찾지 못했습니다."
    MessageBox MB_OK|MB_ICONSTOP "Orca 설치는 완료되었으나 설치 경로(resources\bin\orca.exe)를 찾을 수 없습니다." /SD IDOK
    Abort
  ${EndIf}

  DetailPrint "Orca 설치 경로 확인: $OrcaInstallDir"
  DetailPrint "Orca CLI 경로를 사용자 PATH에 등록 중: $OrcaCliBinDir"
  !insertmacro ORCA_BUNDLE_ADD_USER_PATH "$OrcaCliBinDir"

  ; Install bundle helper scripts and uninstaller metadata
  SetOutPath "${BUNDLE_DIR}"
  File "verify-offline-setup.cmd"
  WriteUninstaller "${BUNDLE_DIR}\Uninstall.exe"

  CreateDirectory "${STARTMENU_DIR}"
  CreateShortCut "${STARTMENU_DIR}\설치 상태 확인.lnk" "${BUNDLE_DIR}\verify-offline-setup.cmd" "" "$SYSDIR\cmd.exe" 0
  CreateShortCut "${STARTMENU_DIR}\오프라인 번들 제거 (glab·도우미).lnk" "${BUNDLE_DIR}\Uninstall.exe"

  WriteRegStr HKCU "${UNINSTALL_REG_KEY}" "DisplayName" "${BUNDLE_NAME}"
  WriteRegStr HKCU "${UNINSTALL_REG_KEY}" "DisplayVersion" "${ORCA_VERSION}"
  WriteRegStr HKCU "${UNINSTALL_REG_KEY}" "Publisher" "Orca Offline Bundle"
  WriteRegStr HKCU "${UNINSTALL_REG_KEY}" "InstallLocation" "${BUNDLE_DIR}"
  WriteRegStr HKCU "${UNINSTALL_REG_KEY}" "UninstallString" '"${BUNDLE_DIR}\Uninstall.exe"'
  WriteRegDWORD HKCU "${UNINSTALL_REG_KEY}" "NoModify" 1
  WriteRegDWORD HKCU "${UNINSTALL_REG_KEY}" "NoRepair" 1
SectionEnd

Section "Orca 오프라인 에이전트 스킬 (Qwen Code / OpenCode)" SecSkills
  DetailPrint "============================================================"
  DetailPrint "[2/3] Orca 에이전트 스킬 오프라인 설치를 시작합니다..."
  DetailPrint "      대상 스킬: orca-cli, orchestration, orca-computer-use"
  DetailPrint "      대상 에이전트: Qwen Code, OpenCode (~/.agents/skills) + 감지된 에이전트"
  DetailPrint "============================================================"

  ${If} $OrcaCliExePath == ""
    Call LocateOrcaInstallDir
  ${EndIf}

  ${If} $OrcaCliExePath == ""
    DetailPrint "[오류] orca.exe를 찾을 수 없어 스킬 설치를 건너뜁니다."
  ${Else}
    ; Pass 1: Explicitly install into canonical ~/.agents/skills for Qwen Code & OpenCode
    ; (works even if qwen-code / opencode are not yet installed on this PC)
    DetailPrint "1차 설치: Qwen Code / OpenCode 공용 경로 (~/.agents/skills)..."
    nsExec::ExecToLog '"$OrcaCliExePath" skills install --skill orca-cli --skill orchestration --skill orca-computer-use --agent universal,qwen-code,opencode'
    Pop $0
    DetailPrint "1차 스킬 설치 종료 코드: $0"

    ; Pass 2: Auto-detect any additional installed agents (idempotent)
    DetailPrint "2차 설치: PC에 이미 설치된 기타 에이전트 자동 감지 및 반영..."
    nsExec::ExecToLog '"$OrcaCliExePath" skills install --skill orca-cli --skill orchestration --skill orca-computer-use'
    Pop $1
    DetailPrint "2차 스킬 설치 종료 코드: $1"

    ; Verify canonical skill files on disk
    ${If} ${FileExists} "$PROFILE\.agents\skills\orca-cli\SKILL.md"
      DetailPrint "[OK] orca-cli (에이전트 브라우저 사용) 스킬 확인 완료"
    ${Else}
      DetailPrint "[경고] orca-cli SKILL.md 파일이 확인되지 않았습니다."
    ${EndIf}

    ${If} ${FileExists} "$PROFILE\.agents\skills\orchestration\SKILL.md"
      DetailPrint "[OK] orchestration (에이전트 오케스트레이션) 스킬 확인 완료"
    ${Else}
      DetailPrint "[경고] orchestration SKILL.md 파일이 확인되지 않았습니다."
    ${EndIf}

    ${If} ${FileExists} "$PROFILE\.agents\skills\orca-computer-use\SKILL.md"
      DetailPrint "[OK] orca-computer-use (컴퓨터 사용) 스킬 확인 완료"
    ${Else}
      DetailPrint "[경고] orca-computer-use SKILL.md 파일이 확인되지 않았습니다."
    ${EndIf}
  ${EndIf}
SectionEnd

Section "GitLab CLI (glab ${GLAB_VERSION}) + 폐쇄망 설정" SecGlab
  DetailPrint "============================================================"
  DetailPrint "[3/3] GitLab CLI (glab ${GLAB_VERSION}) 오프라인 설치를 시작합니다..."
  DetailPrint "============================================================"

  SetOutPath "${GLAB_BIN_DIR}"
  File "/oname=glab.exe" "${GLAB_EXE_PATH}"
!ifdef GLAB_LICENSE_PATH
  SetOutPath "${GLAB_DIR}"
  File "/oname=LICENSE" "${GLAB_LICENSE_PATH}"
!endif

  DetailPrint "glab 경로를 사용자 PATH에 등록 중: ${GLAB_BIN_DIR}"
  !insertmacro ORCA_BUNDLE_ADD_USER_PATH "${GLAB_BIN_DIR}"

  ; Disable glab internet update checks and telemetry permanently for air-gapped environments
  DetailPrint "폐쇄망용 환경 변수 설정 중 (GLAB_CHECK_UPDATE=false, GLAB_SEND_TELEMETRY=false)..."
  WriteRegStr HKCU "Environment" "GLAB_CHECK_UPDATE" "false"
  WriteRegStr HKCU "Environment" "GLAB_SEND_TELEMETRY" "false"
  System::Call 'kernel32::SetEnvironmentVariable(t "GLAB_CHECK_UPDATE", t "false")'
  System::Call 'kernel32::SetEnvironmentVariable(t "GLAB_SEND_TELEMETRY", t "false")'

  ; Install interactive self-hosted GitLab login helper
  SetOutPath "${BUNDLE_DIR}"
  File "gitlab-login.cmd"
  CreateDirectory "${STARTMENU_DIR}"
  CreateShortCut "${STARTMENU_DIR}\사내 GitLab 로그인 설정.lnk" "${BUNDLE_DIR}\gitlab-login.cmd" "" "$SYSDIR\cmd.exe" 0

  nsExec::ExecToLog '"${GLAB_BIN_DIR}\glab.exe" --version'
  Pop $0
  DetailPrint "glab 버전 확인 종료 코드: $0"
SectionEnd

Section -PostInstall
  DetailPrint "환경 변수 변경 사항을 Windows에 브로드캐스트 중..."
  !insertmacro ORCA_BUNDLE_BROADCAST_ENV
  DetailPrint "모든 오프라인 설치 작업이 완료되었습니다."
SectionEnd

; ---------------- Component Descriptions ----------------
!insertmacro MUI_FUNCTION_DESCRIPTION_BEGIN
  !insertmacro MUI_DESCRIPTION_TEXT ${SecOrca} "공식 Orca Desktop (${ORCA_VERSION}) Windows x64를 설치하고 orca CLI를 사용자 PATH에 등록합니다. 내장 Chromium 브라우저, agent-browser, Windows Computer Use 런타임이 기본 포함됩니다."
  !insertmacro MUI_DESCRIPTION_TEXT ${SecSkills} "인터넷 없이 Orca 내장 스킬(에이전트 오케스트레이션, 에이전트 브라우저 사용, 컴퓨터 사용)을 Qwen Code / OpenCode 공용 경로(%USERPROFILE%\.agents\skills)에 자동 설치합니다."
  !insertmacro MUI_DESCRIPTION_TEXT ${SecGlab} "Orca의 GitLab 서비스 연동에 필요한 GitLab CLI(glab ${GLAB_VERSION})를 설치하고 PATH 등록 및 폐쇄망용 환경변수(업데이트/텔레메트리 비활성화)를 설정합니다."
!insertmacro MUI_FUNCTION_DESCRIPTION_END

; ---------------- Uninstaller ----------------
Section "Uninstall"
  DetailPrint "GitLab CLI 및 오프라인 번들 도우미를 제거합니다..."
  DetailPrint "(Orca Desktop 자체는 Windows [설정 → 앱]에서 개별 제거할 수 있습니다.)"

  !insertmacro ORCA_BUNDLE_REMOVE_USER_PATH "${GLAB_BIN_DIR}"
  DeleteRegValue HKCU "Environment" "GLAB_CHECK_UPDATE"
  DeleteRegValue HKCU "Environment" "GLAB_SEND_TELEMETRY"
  !insertmacro ORCA_BUNDLE_BROADCAST_ENV

  RMDir /r "${GLAB_DIR}"
  RMDir /r "${STARTMENU_DIR}"
  Delete "${BUNDLE_DIR}\gitlab-login.cmd"
  Delete "${BUNDLE_DIR}\verify-offline-setup.cmd"
  Delete "${BUNDLE_DIR}\Uninstall.exe"
  RMDir "${BUNDLE_DIR}"

  DeleteRegKey HKCU "${UNINSTALL_REG_KEY}"
SectionEnd
