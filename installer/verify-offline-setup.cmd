@echo off
chcp 65001 >nul
setlocal enabledelayedexpansion

echo ============================================================
echo   Orca 폐쇄망 오프라인 설치 상태 검증 (Windows x64)
echo ============================================================
echo.

set "FAIL=0"

echo [1] Orca 실행 파일 및 CLI 확인
where orca >nul 2>&1
if errorlevel 1 (
  echo   [FAIL] PATH에서 orca CLI를 찾을 수 없습니다. 새 터미널을 열거나 PATH를 확인하세요.
  set "FAIL=1"
) else (
  for /f "delims=" %%i in ('where orca') do echo   [OK] orca 경로: %%i
  orca --version
)

echo.
echo [2] Orca 오프라인 스킬 확인 (%USERPROFILE%\.agents\skills)
for %%s in (orca-cli orchestration orca-computer-use) do (
  if exist "%USERPROFILE%\.agents\skills\%%s\SKILL.md" (
    echo   [OK] %%s 스킬 설치됨
  ) else (
    echo   [FAIL] %%s 스킬 누락 ^(%USERPROFILE%\.agents\skills\%%s\SKILL.md^)
    set "FAIL=1"
  )
)

echo.
echo [3] 내장 브라우저 드라이버 및 Windows Computer Use 런타임 확인
set "ORCA_RES="
if exist "%LOCALAPPDATA%\Programs\Orca\resources\agent-browser-win32-x64.exe" (
  set "ORCA_RES=%LOCALAPPDATA%\Programs\Orca\resources"
) else if exist "%ProgramFiles%\Orca\resources\agent-browser-win32-x64.exe" (
  set "ORCA_RES=%ProgramFiles%\Orca\resources"
)
if defined ORCA_RES (
  echo   [OK] agent-browser-win32-x64.exe 확인 ^(!ORCA_RES!^)
  if exist "!ORCA_RES!\computer-use-windows\runtime.ps1" (
    echo   [OK] computer-use-windows\runtime.ps1 확인
  ) else (
    echo   [FAIL] computer-use-windows\runtime.ps1 누락
    set "FAIL=1"
  )
) else (
  echo   [WARN] 기본 경로에서 Orca resources 폴더를 찾지 못했습니다 ^(사용자 지정 경로일 수 있음^).
)

echo.
echo [4] GitLab CLI ^(glab^) 확인
where glab >nul 2>&1
if errorlevel 1 (
  echo   [FAIL] PATH에서 glab을 찾을 수 없습니다.
  set "FAIL=1"
) else (
  for /f "delims=" %%i in ('where glab') do echo   [OK] glab 경로: %%i
  glab --version
)

echo.
echo [5] 코딩 에이전트 CLI ^(참고 확인^)
for %%a in (qwen opencode) do (
  where %%a >nul 2>&1
  if errorlevel 1 (
    echo   [INFO] %%a 미설치 또는 PATH 미등록 ^(별도 설치 후 바로 스킬 연동됨^)
  ) else (
    echo   [OK] %%a 감지됨
  )
)

echo.
echo ============================================================
if "%FAIL%"=="0" (
  echo   [결과] 모든 핵심 오프라인 구성 요소가 정상 설치되었습니다!
) else (
  echo   [결과] 일부 항목 확인이 필요합니다. 위 [FAIL] 항목을 확인해주세요.
)
echo ============================================================
pause
exit /b %FAIL%
