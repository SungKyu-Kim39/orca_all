<#
.SYNOPSIS
  Builds the Windows x64 All-in-One Offline Orca Installer (.exe) locally on Windows.

.DESCRIPTION
  Downloads official Orca Desktop (stablyai/orca) and GitLab CLI (gitlab-org/cli)
  Windows x64 binaries, verifies checksums, and packages them into a single NSIS
  offline installer executable.

.EXAMPLE
  .\scripts\build.ps1
  .\scripts\build.ps1 -OrcaVersion v1.4.304 -GlabVersion v1.138.0
#>
[CmdletBinding()]
param(
  [string]$OrcaVersion = "latest",
  [string]$GlabVersion = "latest",
  [switch]$SyntaxCheck
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

$RootDir = Split-Path -Parent $PSScriptRoot
$BuildDir = Join-Path $RootDir "build"
$DistDir = Join-Path $RootDir "dist"
New-Item -ItemType Directory -Force -Path $BuildDir, $DistDir | Out-Null

# Locate makensis.exe
$Makensis = (Get-Command makensis.exe -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source -First 1)
if (-not $Makensis) {
  $Candidates = @(
    "${env:ProgramFiles(x86)}\NSIS\makensis.exe",
    "${env:ProgramFiles}\NSIS\makensis.exe"
  )
  $Makensis = $Candidates | Where-Object { Test-Path $_ } | Select-Object -First 1
}
if (-not $Makensis) {
  throw "NSIS (makensis.exe)를 찾을 수 없습니다. https://nsis.sourceforge.io 또는 'winget install NSIS.NSIS'로 설치 후 다시 실행하세요."
}

$NsiScript = Join-Path $RootDir "installer\orca-offline-bundle.nsi"

if ($SyntaxCheck) {
  Write-Host "[INFO] Running NSIS syntax check..."
  $DummyDir = Join-Path $BuildDir "syntax-check"
  New-Item -ItemType Directory -Force -Path $DummyDir | Out-Null
  Set-Content -Path (Join-Path $DummyDir "orca-windows-setup.exe") -Value "dummy-orca"
  Set-Content -Path (Join-Path $DummyDir "glab.exe") -Value "dummy-glab"
  Set-Content -Path (Join-Path $DummyDir "LICENSE") -Value "MIT License"
  $OutExe = Join-Path $DummyDir "syntax-check.exe"

  & $Makensis /V3 `
    "/DORCA_VERSION=v0.0.0-check" `
    "/DGLAB_VERSION=v0.0.0-check" `
    "/DORCA_SETUP_PATH=$(Join-Path $DummyDir 'orca-windows-setup.exe')" `
    "/DGLAB_EXE_PATH=$(Join-Path $DummyDir 'glab.exe')" `
    "/DGLAB_LICENSE_PATH=$(Join-Path $DummyDir 'LICENSE')" `
    "/DOUTPUT_FILE=$OutExe" `
    $NsiScript
  if ($LASTEXITCODE -ne 0) { throw "makensis syntax check failed (exit $LASTEXITCODE)" }

  Remove-Item -Recurse -Force $DummyDir
  Write-Host "[OK] NSIS syntax check passed."
  exit 0
}

# 1. Resolve & download Orca Windows x64 setup
Write-Host "[1/4] Resolving stablyai/orca release ($OrcaVersion)..."
$GhHeaders = @{ "Accept" = "application/vnd.github+json"; "User-Agent" = "orca-offline-bundle-builder" }
if ($env:GITHUB_TOKEN) { $GhHeaders["Authorization"] = "Bearer $($env:GITHUB_TOKEN)" }

$OrcaApiUrl = if ($OrcaVersion -eq "latest") {
  "https://api.github.com/repos/stablyai/orca/releases/latest"
} else {
  "https://api.github.com/repos/stablyai/orca/releases/tags/$OrcaVersion"
}

$OrcaRelease = Invoke-RestMethod -Uri $OrcaApiUrl -Headers $GhHeaders
$OrcaTag = $OrcaRelease.tag_name
$OrcaAsset = $OrcaRelease.assets | Where-Object { $_.name -eq "orca-windows-setup.exe" } | Select-Object -First 1
if (-not $OrcaAsset) { throw "Could not find orca-windows-setup.exe in release $OrcaTag" }

$OrcaStageDir = Join-Path $BuildDir "orca-$OrcaTag"
New-Item -ItemType Directory -Force -Path $OrcaStageDir | Out-Null
$OrcaSetupFile = Join-Path $OrcaStageDir "orca-windows-setup.exe"

if (-not (Test-Path $OrcaSetupFile)) {
  Write-Host "[INFO] Downloading Orca $OrcaTag..."
  Invoke-WebRequest -Uri $OrcaAsset.browser_download_url -OutFile "$OrcaSetupFile.part"
  Move-Item -Force "$OrcaSetupFile.part" $OrcaSetupFile
} else {
  Write-Host "[INFO] Reusing cached $OrcaSetupFile"
}

# Verify SHA512 from latest.yml if available
$LatestYmlAsset = $OrcaRelease.assets | Where-Object { $_.name -eq "latest.yml" } | Select-Object -First 1
if ($LatestYmlAsset) {
  $LatestYml = (Invoke-WebRequest -Uri $LatestYmlAsset.browser_download_url).Content
  if ($LatestYml -match "(?m)^sha512:\s*(\S+)") {
    $ExpectedB64 = $Matches[1].Trim()
    $Sha512 = [System.Security.Cryptography.SHA512]::Create()
    $Stream = [System.IO.File]::OpenRead($OrcaSetupFile)
    try {
      $ActualB64 = [Convert]::ToBase64String($Sha512.ComputeHash($Stream))
    } finally {
      $Stream.Dispose()
      $Sha512.Dispose()
    }
    if ($ExpectedB64 -ne $ActualB64) {
      Remove-Item -Force $OrcaSetupFile
      throw "SHA512 mismatch for $OrcaSetupFile"
    }
    Write-Host "[OK] Orca SHA512 verified."
  }
}

# 2. Resolve & download GitLab CLI (glab) Windows x64
Write-Host "[2/4] Resolving gitlab-org/cli release ($GlabVersion)..."
$GlabRelease = if ($GlabVersion -eq "latest") {
  (Invoke-RestMethod -Uri "https://gitlab.com/api/v4/projects/gitlab-org%2Fcli/releases?per_page=1")[0]
} else {
  Invoke-RestMethod -Uri "https://gitlab.com/api/v4/projects/gitlab-org%2Fcli/releases/$GlabVersion"
}

$GlabTag = $GlabRelease.tag_name
$GlabLink = $GlabRelease.assets.links | Where-Object { $_.name -match "windows_amd64\.zip$" } | Select-Object -First 1
if (-not $GlabLink) { throw "Could not find windows_amd64.zip in glab release $GlabTag" }

$GlabZipUrl = if ($GlabLink.direct_asset_url) { $GlabLink.direct_asset_url } else { $GlabLink.url }
$GlabStageDir = Join-Path $BuildDir "glab-$GlabTag"
New-Item -ItemType Directory -Force -Path $GlabStageDir | Out-Null
$GlabZipFile = Join-Path $GlabStageDir $GlabLink.name

if (-not (Test-Path $GlabZipFile)) {
  Write-Host "[INFO] Downloading glab $GlabTag..."
  Invoke-WebRequest -Uri $GlabZipUrl -OutFile "$GlabZipFile.part"
  Move-Item -Force "$GlabZipFile.part" $GlabZipFile
} else {
  Write-Host "[INFO] Reusing cached $GlabZipFile"
}

# Verify SHA256 against checksums.txt
$ChecksumsLink = $GlabRelease.assets.links | Where-Object { $_.name -eq "checksums.txt" } | Select-Object -First 1
if ($ChecksumsLink) {
  $ChecksumsUrl = if ($ChecksumsLink.direct_asset_url) { $ChecksumsLink.direct_asset_url } else { $ChecksumsLink.url }
  $ChecksumsText = (Invoke-WebRequest -Uri $ChecksumsUrl).Content
  $EscapedName = [Regex]::Escape($GlabLink.name)
  if ($ChecksumsText -match "(?m)^([0-9a-fA-F]{64})\s+\*?$EscapedName\s*$") {
    $ExpectedSha = $Matches[1].ToLowerInvariant()
    $ActualSha = (Get-FileHash -Path $GlabZipFile -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($ExpectedSha -ne $ActualSha) {
      Remove-Item -Force $GlabZipFile
      throw "SHA256 mismatch for $GlabZipFile (expected $ExpectedSha, got $ActualSha)"
    }
    Write-Host "[OK] glab SHA256 verified."
  }
}

# 3. Extract glab.exe
Write-Host "[3/4] Extracting glab.exe..."
$UnpackDir = Join-Path $GlabStageDir "unpacked"
if (Test-Path $UnpackDir) { Remove-Item -Recurse -Force $UnpackDir }
Expand-Archive -Path $GlabZipFile -DestinationPath $UnpackDir -Force

$GlabExe = Get-ChildItem -Path $UnpackDir -Recurse -Filter "glab.exe" | Select-Object -ExpandProperty FullName -First 1
if (-not $GlabExe) { throw "glab.exe not found inside $GlabZipFile" }
$GlabLicense = Get-ChildItem -Path $UnpackDir -Recurse -Filter "LICENSE" | Select-Object -ExpandProperty FullName -First 1

# 4. Build single NSIS installer
$OutFilename = "Orca-Offline-Bundle-$OrcaTag-glab-$GlabTag-win64.exe"
$OutFile = Join-Path $DistDir $OutFilename

Write-Host "[4/4] Building single installer: $OutFile"
$NsisArgs = @(
  "/V3",
  "/DORCA_VERSION=$OrcaTag",
  "/DGLAB_VERSION=$GlabTag",
  "/DORCA_SETUP_PATH=$OrcaSetupFile",
  "/DGLAB_EXE_PATH=$GlabExe",
  "/DOUTPUT_FILE=$OutFile"
)
if ($GlabLicense) {
  $NsisArgs += "/DGLAB_LICENSE_PATH=$GlabLicense"
}
$NsisArgs += $NsiScript

& $Makensis @NsisArgs
if ($LASTEXITCODE -ne 0) { throw "makensis build failed (exit $LASTEXITCODE)" }

$Hash = (Get-FileHash -Path $OutFile -Algorithm SHA256).Hash.ToLowerInvariant()
Set-Content -Path "$OutFile.sha256" -Value "$Hash  $OutFilename"

Write-Host ""
Write-Host "============================================================"
Write-Host "  Build complete!"
Write-Host "  Installer : $OutFile"
Write-Host "  SHA256    : $Hash"
Write-Host "  Orca      : $OrcaTag"
Write-Host "  glab      : $GlabTag"
Write-Host "============================================================"
