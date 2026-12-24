@echo off
setlocal EnableExtensions DisableDelayedExpansion
chcp 65001 >nul
rem Started from PowerShell 7, this variable hides Get-FileHash from powershell.exe.
set "PSModulePath="
set "ROOT=D:\mpv"
set "SRC=%~dp0"
set "CFG=%ROOT%\portable_config"
set "BACK=%ROOT%\backup-%RANDOM%-%RANDOM%"
if not exist "%ROOT%\mpv.exe" goto missing
if /i "%PROCESSOR_ARCHITECTURE%"=="AMD64" goto archok
if /i "%PROCESSOR_ARCHITEW6432%"=="AMD64" goto archok
echo This package needs Windows x64.
goto fail
:archok
if not exist "%CFG%\" if exist "%APPDATA%\mpv\" set "CFG=%APPDATA%\mpv"
if not exist "%SRC%SHA256.txt" goto broken
echo Checking files...
powershell.exe -NoProfile -NonInteractive -Command "$ErrorActionPreference='Stop'; $lines=Get-Content -LiteralPath (Join-Path $env:SRC 'SHA256.txt'); if ($lines.Count -lt 14) {exit 1}; foreach($line in $lines){ $pair=$line -split '  ',2; $path=Join-Path $env:SRC $pair[1]; if ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne $pair[0]) {throw $path} }"
if errorlevel 1 goto broken
echo.
echo Player     "%ROOT%\mpv.exe"
echo Config     "%CFG%"
echo Backup     "%BACK%"
echo.
echo Close mpv. This updates the player and every configuration file that changed.
echo You will be asked before a file you edited is overwritten. A backup is made first.
choice /C YN /N /M "Install mpv x64 and config @COMMIT@? [Y/N] "
if errorlevel 2 exit /b 0
if not errorlevel 1 exit /b 1
powershell.exe -NoProfile -NonInteractive -Command "if (Get-Process -Name mpv -ErrorAction SilentlyContinue) {exit 1}"
if errorlevel 1 goto running
"%SRC%player\mpv.com" --no-config --version | findstr /L /C:"mpv v0.42.0-269-gafd386480"
if errorlevel 1 goto unsupported
if exist "%BACK%" goto fail
mkdir "%BACK%\player" || goto fail
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%SRC%update-config.ps1" plan
if errorlevel 1 goto unplanned
robocopy "%ROOT%" "%BACK%\player" mpv.exe mpv.com d3dcompiler_43.dll /R:1 /W:1 /NJH /NJS
if errorlevel 8 goto fail
if not exist "%BACK%\player\mpv.exe" goto fail
if not exist "%CFG%\" goto install
robocopy "%CFG%" "%BACK%\config" /E /XJ /R:1 /W:1 /NFL /NDL /NJH /NJS
if errorlevel 8 goto fail
:install
echo Installing...
robocopy "%SRC%player" "%ROOT%" mpv.exe mpv.com d3dcompiler_43.dll /IS /IT /R:1 /W:1 /NJH /NJS
if errorlevel 8 goto recovery
"%ROOT%\mpv.com" --no-config --version | findstr /L /C:"mpv v0.42.0-269-gafd386480"
if errorlevel 1 goto recovery
powershell.exe -NoProfile -NonInteractive -Command "$ErrorActionPreference='Stop'; foreach($line in (Get-Content -LiteralPath (Join-Path $env:SRC 'SHA256.txt'))){ $pair=$line -split '  ',2; $part=$pair[1] -split '\\',2; if($part[0] -ne 'player'){continue}; if ((Get-FileHash -LiteralPath (Join-Path $env:ROOT $part[1]) -Algorithm SHA256).Hash -ne $pair[0]) {throw $line} }"
if errorlevel 1 goto recovery
powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "%SRC%update-config.ps1" apply
if errorlevel 1 goto recovery
echo.
echo UPDATE OK. Open mpv and check Video - Presets - Auto.
echo Backup: "%BACK%"
pause
exit /b 0
:missing
echo Cannot find D:\mpv\mpv.exe.
goto fail
:running
echo Close all mpv windows and try again.
goto fail
:broken
echo Package incomplete or checksum failed. Extract the whole ZIP first.
goto fail
:unplanned
echo Could not compare the configuration. Original files unchanged.
goto fail
:unsupported
echo New player did not pass the version check. Original files unchanged.
goto fail
:recovery
echo Update incomplete. Restoring backed-up files...
robocopy "%BACK%\player" "%ROOT%" /IS /IT /R:1 /W:1 /NJH /NJS
if errorlevel 8 echo Player restore failed.
if not exist "%BACK%\config\" goto report
robocopy "%BACK%\config" "%CFG%" /E /XJ /IS /IT /R:1 /W:1 /NJH /NJS
if errorlevel 8 echo Configuration restore failed.
:report
echo New files may remain. See README-Win10.txt. Backup: "%BACK%"
:fail
echo UPDATE FAILED.
pause
exit /b 1
