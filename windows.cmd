@rem What just is elsewhere: see scripts\windows.ps1. This gets past the policy that keeps scripts from
@rem running, and does without the modules of PowerShell 7, which it hands down and this one cannot load.
@setlocal
@set "PSModulePath="
@powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\windows.ps1" %*
