; Safe HKCU\Environment\Path add/remove helpers for NSIS Unicode installers.
; Preserves REG_EXPAND_SZ vs REG_SZ value types and falls back to PowerShell
; when the existing PATH approaches NSIS's 1024-char NSIS_MAX_STRLEN limit
; so long enterprise PATH variables are never truncated.

!include "LogicLib.nsh"

!define ORCA_BUNDLE_HKCU 0x80000001
!define ORCA_BUNDLE_KEY_QUERY_VALUE 0x20019
!define ORCA_BUNDLE_REG_SZ 1
!define ORCA_BUNDLE_REG_EXPAND_SZ 2
!define ORCA_BUNDLE_SAFE_PATH_LIMIT 850

; Appends DIR to HKCU\Environment\Path if not already present (case-insensitive).
; Also updates the current installer process PATH so child processes immediately see DIR.
!macro ORCA_BUNDLE_ADD_USER_PATH DIR
  Push $R0
  Push $R1
  Push $R2
  Push $R3
  Push $R4
  Push $R5
  Push $R6
  Push $R7
  Push $R8
  Push $R9

  StrCpy $R9 "${DIR}"
  ReadRegStr $R0 HKCU "Environment" "Path"
  StrLen $R1 $R0

  ${If} $R1 >= ${ORCA_BUNDLE_SAFE_PATH_LIMIT}
    ; Long PATH: delegate to .NET Registry API via PowerShell to avoid NSIS 1024-char truncation.
    nsExec::ExecToLog `powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command "$$t='$R9'.TrimEnd([char]92); $$k=[Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment',$$true); $$v=$$k.GetValue('Path','',[Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames); $$kind=try{$$k.GetValueKind('Path')}catch{[Microsoft.Win32.RegistryValueKind]::ExpandString}; $$p=@($$v -split ';' | Where-Object {$$_ -ne ''}); if(-not ($$p | Where-Object {$$_.TrimEnd([char]92).ToLowerInvariant() -eq $$t.ToLowerInvariant()})){$$p+=$$t; $$k.SetValue('Path',($$p -join ';'),$$kind)}; $$k.Close()"`
    Pop $R7
  ${Else}
    ; Read exact registry value type (REG_SZ vs REG_EXPAND_SZ)
    StrCpy $R8 ${ORCA_BUNDLE_REG_EXPAND_SZ}
    System::Call 'advapi32::RegOpenKeyEx(p ${ORCA_BUNDLE_HKCU}, t "Environment", i 0, i ${ORCA_BUNDLE_KEY_QUERY_VALUE}, *p .R6) i .R7'
    ${If} $R7 == 0
      System::Call 'advapi32::RegQueryValueEx(p R6, t "Path", p 0, *i .R4, p 0, p 0) i .R7'
      System::Call 'advapi32::RegCloseKey(p R6)'
      ${If} $R7 == 0
        ${If} $R4 == ${ORCA_BUNDLE_REG_SZ}
        ${OrIf} $R4 == ${ORCA_BUNDLE_REG_EXPAND_SZ}
          StrCpy $R8 $R4
        ${EndIf}
      ${EndIf}
    ${EndIf}

    ; Scan existing semicolon-separated entries for case-insensitive match
    StrCpy $R4 ""
    StrCpy $R5 0
    StrCpy $R7 0 ; 1 if already present
    ${If} $R0 != ""
      ${Do}
        StrCpy $R6 $R0 1 $R5
        ${If} $R6 == ";"
        ${OrIf} $R6 == ""
          ${If} $R4 == $R9
          ${OrIf} $R4 == "$R9\"
            StrCpy $R7 1
            ${ExitDo}
          ${EndIf}
          StrCpy $R4 ""
          ${If} $R6 == ""
            ${ExitDo}
          ${EndIf}
        ${Else}
          StrCpy $R4 "$R4$R6"
        ${EndIf}
        IntOp $R5 $R5 + 1
      ${Loop}
    ${EndIf}

    ${If} $R7 == 0
      ${If} $R0 == ""
        StrCpy $R3 "$R9"
      ${Else}
        ; Avoid double semicolon if existing Path already ends with ';'
        StrCpy $R2 $R0 1 -1
        ${If} $R2 == ";"
          StrCpy $R3 "$R0$R9"
        ${Else}
          StrCpy $R3 "$R0;$R9"
        ${EndIf}
      ${EndIf}

      ${If} $R8 == ${ORCA_BUNDLE_REG_SZ}
        WriteRegStr HKCU "Environment" "Path" $R3
      ${Else}
        WriteRegExpandStr HKCU "Environment" "Path" $R3
      ${EndIf}
    ${EndIf}
  ${EndIf}

  ; Update current process PATH so child processes spawned by this installer see DIR immediately.
  ReadEnvStr $R0 "PATH"
  StrLen $R1 $R0
  ${If} $R1 < ${ORCA_BUNDLE_SAFE_PATH_LIMIT}
    System::Call 'kernel32::SetEnvironmentVariable(t "PATH", t "$R9;$R0")'
  ${EndIf}

  Pop $R9
  Pop $R8
  Pop $R7
  Pop $R6
  Pop $R5
  Pop $R4
  Pop $R3
  Pop $R2
  Pop $R1
  Pop $R0
!macroend

; Removes DIR from HKCU\Environment\Path without touching unrelated entries.
!macro ORCA_BUNDLE_REMOVE_USER_PATH DIR
  Push $R0
  Push $R1
  Push $R2
  Push $R3
  Push $R4
  Push $R5
  Push $R6
  Push $R7
  Push $R8
  Push $R9

  StrCpy $R9 "${DIR}"
  ReadRegStr $R0 HKCU "Environment" "Path"
  StrLen $R1 $R0

  ${If} $R1 >= ${ORCA_BUNDLE_SAFE_PATH_LIMIT}
    nsExec::ExecToLog `powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command "$$t='$R9'.TrimEnd([char]92); $$k=[Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment',$$true); $$v=$$k.GetValue('Path','',[Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames); $$kind=try{$$k.GetValueKind('Path')}catch{[Microsoft.Win32.RegistryValueKind]::ExpandString}; $$p=@($$v -split ';' | Where-Object {$$_ -ne '' -and $$_.TrimEnd([char]92).ToLowerInvariant() -ne $$t.ToLowerInvariant()}); $$k.SetValue('Path',($$p -join ';'),$$kind); $$k.Close()"`
    Pop $R7
  ${ElseIf} $R0 != ""
    StrCpy $R8 ""
    System::Call 'advapi32::RegOpenKeyEx(p ${ORCA_BUNDLE_HKCU}, t "Environment", i 0, i ${ORCA_BUNDLE_KEY_QUERY_VALUE}, *p .R6) i .R7'
    ${If} $R7 == 0
      System::Call 'advapi32::RegQueryValueEx(p R6, t "Path", p 0, *i .R4, p 0, p 0) i .R7'
      System::Call 'advapi32::RegCloseKey(p R6)'
      ${If} $R7 == 0
        StrCpy $R8 $R4
      ${EndIf}
    ${EndIf}

    StrCpy $R3 ""
    StrCpy $R4 ""
    StrCpy $R5 0
    StrCpy $R2 1
    StrCpy $R7 0
    ${Do}
      StrCpy $R6 $R0 1 $R5
      ${If} $R6 == ";"
      ${OrIf} $R6 == ""
        ${If} $R4 == $R9
        ${OrIf} $R4 == "$R9\"
          StrCpy $R7 1
        ${ElseIf} $R4 != ""
          ${If} $R2 == 1
            StrCpy $R3 $R4
            StrCpy $R2 0
          ${Else}
            StrCpy $R3 "$R3;$R4"
          ${EndIf}
        ${EndIf}
        StrCpy $R4 ""
        ${If} $R6 == ""
          ${ExitDo}
        ${EndIf}
      ${Else}
        StrCpy $R4 "$R4$R6"
      ${EndIf}
      IntOp $R5 $R5 + 1
    ${Loop}

    ${If} $R7 == 1
    ${AndIf} $R8 != ""
      ${If} $R3 == ""
        DeleteRegValue HKCU "Environment" "Path"
      ${ElseIf} $R8 == ${ORCA_BUNDLE_REG_EXPAND_SZ}
        WriteRegExpandStr HKCU "Environment" "Path" $R3
      ${ElseIf} $R8 == ${ORCA_BUNDLE_REG_SZ}
        WriteRegStr HKCU "Environment" "Path" $R3
      ${EndIf}
    ${EndIf}
  ${EndIf}

  Pop $R9
  Pop $R8
  Pop $R7
  Pop $R6
  Pop $R5
  Pop $R4
  Pop $R3
  Pop $R2
  Pop $R1
  Pop $R0
!macroend

; Broadcasts WM_SETTINGCHANGE so Explorer and newly opened shells pick up HKCU\Environment edits.
!macro ORCA_BUNDLE_BROADCAST_ENV
  SendMessage 0xFFFF 0x1A 0 "STR:Environment" /TIMEOUT=5000
!macroend
