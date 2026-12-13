@echo off
rem ---------------------------------------------------------------------------
rem Gets Apache Commons Daemon procrun for deploy-keycloak-service.bat: the zip
rem commons-daemon-<version>-bin-windows.zip, checked against the SHA-512 pinned below.
rem
rem Usage: download-procrun.bat [FOLDER]
rem   A copy next to this script, put there for an offline server, is only checked. Otherwise the
rem   zip is downloaded from archive.apache.org into FOLDER (default: this script's folder).
rem Called with 'call', it sets PROCRUN_ZIP_PATH and PROCRUN_VERSION for the caller.
rem Exit codes: 0 ready; 1 download failed, or the zip does not match the pinned SHA-512.
rem ---------------------------------------------------------------------------
setlocal EnableExtensions DisableDelayedExpansion

set "SCRIPT_DIR=%~dp0"
set "PROCRUN_VERSION=1.6.1"
set "PROCRUN_ZIP=commons-daemon-%PROCRUN_VERSION%-bin-windows.zip"
set "PROCRUN_URL=https://archive.apache.org/dist/commons/daemon/binaries/windows/%PROCRUN_ZIP%"
rem Pinned from the release's .sha512 file; the zip's signature matches the Apache Commons KEYS.
set "PROCRUN_SHA512=a878177edc92e663c1113858f8903451ec02b5b033bca373bea4f8761d9196323771301fcd6a7b8387d8e2300f7a1056b9e08e83fca9703df32ac3ecd5b129f7"

if "%~1"=="/?" goto :usage
set "TARGET_DIR=%SCRIPT_DIR:~0,-1%"
if not "%~1"=="" set "TARGET_DIR=%~f1"
set "DOWNLOADED="

set "ZIP_PATH=%SCRIPT_DIR%%PROCRUN_ZIP%"
if exist "%ZIP_PATH%" goto :check
set "ZIP_PATH=%TARGET_DIR%\%PROCRUN_ZIP%"
if exist "%ZIP_PATH%" goto :check
if not exist "%TARGET_DIR%" mkdir "%TARGET_DIR%" || (call :fail "Cannot create %TARGET_DIR%" & exit /b 1)
echo Downloading %PROCRUN_URL%
rem Under a temporary name, so that an interrupted download never looks like a complete zip.
call :download "%PROCRUN_URL%" "%ZIP_PATH%.part"
if errorlevel 1 del /q "%ZIP_PATH%.part" 2>nul & call :fail "Download failed. For an offline server, put %PROCRUN_ZIP% next to this script." & exit /b 1
move /y "%ZIP_PATH%.part" "%ZIP_PATH%" >nul || (call :fail "Cannot rename %ZIP_PATH%.part" & exit /b 1)
set "DOWNLOADED=1"

:check
call :hash_file "%ZIP_PATH%" SHA512
if /i "%FILE_HASH%"=="%PROCRUN_SHA512%" goto :checked
if defined DOWNLOADED del /q "%ZIP_PATH%"
call :fail "%ZIP_PATH% does not match the pinned SHA-512: it is not the procrun %PROCRUN_VERSION% release." & exit /b 1
:checked
echo Procrun %PROCRUN_VERSION%: %ZIP_PATH% (SHA-512 verified)
rem Both values are expanded before endlocal runs, so they outlive it, for the caller.
endlocal & set "PROCRUN_ZIP_PATH=%ZIP_PATH%" & set "PROCRUN_VERSION=%PROCRUN_VERSION%"
exit /b 0


rem --- Subroutines ----------------------------------------------------------------

:usage
echo Gets Apache Commons Daemon procrun %PROCRUN_VERSION% for deploy-keycloak-service.bat.
echo.
echo Usage: download-procrun.bat [FOLDER]
echo   Checks %PROCRUN_ZIP% next to this script if it is there; otherwise downloads it
echo   into FOLDER (default: this script's folder), and checks its SHA-512.
exit /b 1

rem Downloads %1 to %2, with curl.exe when Windows has it, PowerShell otherwise.
:download
where curl.exe >nul 2>&1
if errorlevel 1 goto :download_powershell
curl.exe -fsSL --retry 3 -o "%~2" "%~1"
exit /b %errorlevel%
:download_powershell
powershell -NoProfile -ExecutionPolicy Bypass -Command "$ProgressPreference='SilentlyContinue'; [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12; Invoke-WebRequest -UseBasicParsing -Uri '%~1' -OutFile '%~2'"
exit /b %errorlevel%

rem Sets FILE_HASH to the %2 hash of file %1, as lowercase hex without spaces. certutil prints a
rem localized title, then the hash, then a localized status line.
:hash_file
set "FILE_HASH="
for /f "skip=1 delims=" %%h in ('certutil -hashfile "%~1" %2') do if not defined FILE_HASH set "FILE_HASH=%%h"
if defined FILE_HASH set "FILE_HASH=%FILE_HASH: =%"
exit /b 0

rem Messages must not hold redirection or pipe characters, nor quotes: echo would parse them.
:fail
echo ERROR: %~1 1>&2
exit /b 1
