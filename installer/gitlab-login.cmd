@echo off
chcp 65001 >nul
setlocal enabledelayedexpansion

set "GLAB_CHECK_UPDATE=false"
set "GLAB_SEND_TELEMETRY=false"

echo ============================================================
echo   Orca 폐쇄망 사내 GitLab CLI (glab) 로그인 도우미
echo ============================================================
echo.

where glab >nul 2>&1
if errorlevel 1 (
  if exist "%LOCALAPPDATA%\Programs\glab\bin\glab.exe" (
    set "PATH=%LOCALAPPDATA%\Programs\glab\bin;%PATH%"
  ) else (
    echo [오류] glab.exe를 찾을 수 없습니다. 설치 상태를 확인해주세요.
    pause
    exit /b 1
  )
)

echo 사내 GitLab 호스트 주소를 입력하세요.
echo (예: gitlab.internal.company.com  또는  gitlab.company.local:8443)
echo.
set /p "GITLAB_HOST=GitLab 호스트: "

if "%GITLAB_HOST%"=="" (
  echo [취소] 호스트 주소가 입력되지 않았습니다.
  pause
  exit /b 1
)

echo.
echo [안내] 다음 단계에서 인증 방식으로 "Token"을 선택하고,
echo 사내 GitLab에서 발급받은 Personal Access Token (api, read_repository, write_repository)을 입력하세요.
echo.

glab auth login --hostname "%GITLAB_HOST%"
if errorlevel 1 (
  echo.
  echo [실패] GitLab 로그인에 실패했습니다. 호스트 주소/토큰/인증서를 확인해주세요.
  pause
  exit /b 1
)

glab config set host "%GITLAB_HOST%" >nul 2>&1

echo.
echo [완료] 사내 GitLab 연동 인증 상태를 확인합니다...
glab auth status --hostname "%GITLAB_HOST%"
echo.
echo Orca에서 [서비스 연동 -> GitLab -> 다시 확인]을 누르면 연결됨으로 표시됩니다.
pause
