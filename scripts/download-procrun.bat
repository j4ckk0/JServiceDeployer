@echo off
rem SPDX-License-Identifier: Apache-2.0
rem Copyright 2026 j4ckk0
rem ---------------------------------------------------------------------------
rem Maintainer tool, not part of releases. Downloads Apache Commons Daemon procrun, the second zip
rem deploy-keycloak-service.bat takes, into this project's externals\procrun\ (or FOLDER), and
rem checks it against the SHA-512 pinned in windows\procrun-release.properties. A valid zip already there is kept.
rem
rem Usage: download-procrun.bat [FOLDER]
rem Exit codes: 0 ready; 1 download failed, or the zip does not match the pinned SHA-512.
rem ---------------------------------------------------------------------------
setlocal EnableExtensions DisableDelayedExpansion

set "SCRIPT_DIR=%~dp0"
if "%~1"=="/?" goto :usage
for %%d in ("%SCRIPT_DIR%..\externals\procrun") do set "TARGET_DIR=%%~fd"
if not "%~1"=="" set "TARGET_DIR=%~f1"

set "PROCRUN_RELEASE=%SCRIPT_DIR%windows\procrun-release.properties"
if not exist "%PROCRUN_RELEASE%" call :fail "Missing %PROCRUN_RELEASE%" & exit /b 1
set "PROCRUN_VERSION="
set "PROCRUN_ZIP="
set "PROCRUN_URL="
set "PROCRUN_SHA512="
for /f "usebackq eol=# tokens=1,* delims==" %%a in ("%PROCRUN_RELEASE%") do set "%%a=%%b"
if not defined PROCRUN_SHA512 call :fail "Incomplete %PROCRUN_RELEASE%" & exit /b 1
if not defined PROCRUN_URL call :fail "Incomplete %PROCRUN_RELEASE%" & exit /b 1
if not defined PROCRUN_ZIP call :fail "Incomplete %PROCRUN_RELEASE%" & exit /b 1

set "ZIP_PATH=%TARGET_DIR%\%PROCRUN_ZIP%"
if not exist "%ZIP_PATH%" goto :download_zip
call :hash_file "%ZIP_PATH%" SHA512
if /i "%FILE_HASH%"=="%PROCRUN_SHA512%" echo Procrun %PROCRUN_VERSION%: %ZIP_PATH% already downloaded and verified.& exit /b 0

:download_zip
if not exist "%TARGET_DIR%" mkdir "%TARGET_DIR%" || (call :fail "Cannot create %TARGET_DIR%" & exit /b 1)
echo Downloading %PROCRUN_URL%
rem Under a temporary name, checked before it is renamed: an interrupted or wrong download never
rem looks like a valid zip.
call :download "%PROCRUN_URL%" "%ZIP_PATH%.part"
if errorlevel 1 del /q "%ZIP_PATH%.part" 2>nul & call :fail "Download failed." & exit /b 1
call :hash_file "%ZIP_PATH%.part" SHA512
if /i not "%FILE_HASH%"=="%PROCRUN_SHA512%" del /q "%ZIP_PATH%.part" & call :fail "The download does not match the pinned SHA-512: it is not the procrun %PROCRUN_VERSION% release." & exit /b 1
move /y "%ZIP_PATH%.part" "%ZIP_PATH%" >nul || (call :fail "Cannot rename %ZIP_PATH%.part" & exit /b 1)
echo Procrun %PROCRUN_VERSION%: %ZIP_PATH% (SHA-512 verified)
exit /b 0


rem --- Subroutines ----------------------------------------------------------------

:usage
echo Downloads Apache Commons Daemon procrun for deploy-keycloak-service.bat.
echo.
echo Usage: download-procrun.bat [FOLDER]
echo   FOLDER  where to put the zip (default: this project's externals\procrun)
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
