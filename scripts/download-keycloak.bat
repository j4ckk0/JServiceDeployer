@echo off
rem SPDX-License-Identifier: Apache-2.0
rem Copyright 2026 j4ckk0
rem ---------------------------------------------------------------------------
rem Maintainer tool, not part of releases. Downloads the Keycloak server zip, the first zip
rem deploy-keycloak-service.bat takes, into this project's externals\keycloak\, with its published .sha1 file, and checks it. The .sha1 file is
rem kept next to the zip, as the deployer checks the zip against it again. A valid zip already
rem there is kept.
rem
rem Usage: download-keycloak.bat [VERSION]
rem   VERSION  e.g. 26.8.2; defaults to the latest one linked from https://www.keycloak.org/downloads
rem Exit codes: 0 ready; 1 download failed, or the zip does not match its SHA-1.
rem ---------------------------------------------------------------------------
setlocal EnableExtensions DisableDelayedExpansion

set "SCRIPT_DIR=%~dp0"
set "DOWNLOADS_PAGE=https://www.keycloak.org/downloads"
set "RELEASES_URL=https://github.com/keycloak/keycloak/releases/download"
if "%~1"=="/?" goto :usage
for %%d in ("%SCRIPT_DIR%..\externals\keycloak") do set "TARGET_DIR=%%~fd"

set "KEYCLOAK_VERSION=%~1"
if defined KEYCLOAK_VERSION goto :version_known
rem The server zip is the only link of the form .../keycloak-<digits...>.zip on the page. Batch
rem cannot read a web page: PowerShell does, and prints the version.
for /f "usebackq delims=" %%v in (`powershell -NoProfile -ExecutionPolicy Bypass -Command "[Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12; $page = (Invoke-WebRequest -UseBasicParsing -Uri '%DOWNLOADS_PAGE%').Content; if ($page -match 'releases/download/([0-9][^/\x22]*)/keycloak-[0-9][^/\x22]*\.zip\x22') { $Matches[1] }"`) do set "KEYCLOAK_VERSION=%%v"
if not defined KEYCLOAK_VERSION call :fail "No Keycloak version found on %DOWNLOADS_PAGE%" & exit /b 1
:version_known
rem The version becomes part of a URL and a file name: digits first, then digits, letters, dots, dashes.
echo %KEYCLOAK_VERSION%| findstr /r /x "[0-9][0-9A-Za-z.-]*" >nul
if errorlevel 1 call :fail "Not a Keycloak version: %KEYCLOAK_VERSION%" & exit /b 1

set "ZIP_NAME=keycloak-%KEYCLOAK_VERSION%.zip"
set "ZIP_PATH=%TARGET_DIR%\%ZIP_NAME%"
set "ZIP_URL=%RELEASES_URL%/%KEYCLOAK_VERSION%/%ZIP_NAME%"
if not exist "%TARGET_DIR%" mkdir "%TARGET_DIR%" || (call :fail "Cannot create %TARGET_DIR%" & exit /b 1)

call :download "%ZIP_URL%.sha1" "%ZIP_PATH%.sha1"
if errorlevel 1 call :fail "Cannot download %ZIP_URL%.sha1: is %KEYCLOAK_VERSION% a Keycloak release?" & exit /b 1
set "EXPECTED_SHA1="
for /f "usebackq tokens=1" %%h in ("%ZIP_PATH%.sha1") do if not defined EXPECTED_SHA1 set "EXPECTED_SHA1=%%h"
if not defined EXPECTED_SHA1 call :fail "%ZIP_PATH%.sha1 is empty." & exit /b 1

if not exist "%ZIP_PATH%" goto :download_zip
call :hash_file "%ZIP_PATH%" SHA1
if /i "%FILE_HASH%"=="%EXPECTED_SHA1%" echo Keycloak %KEYCLOAK_VERSION%: %ZIP_PATH% already downloaded and verified.& exit /b 0

:download_zip
echo Downloading %ZIP_URL%
rem Under a temporary name, checked before it is renamed: an interrupted or wrong download never
rem looks like a valid zip.
call :download "%ZIP_URL%" "%ZIP_PATH%.part"
if errorlevel 1 del /q "%ZIP_PATH%.part" 2>nul & call :fail "Download failed." & exit /b 1
call :hash_file "%ZIP_PATH%.part" SHA1
if /i not "%FILE_HASH%"=="%EXPECTED_SHA1%" del /q "%ZIP_PATH%.part" & call :fail "The download does not match its published SHA-1." & exit /b 1
move /y "%ZIP_PATH%.part" "%ZIP_PATH%" >nul || (call :fail "Cannot rename %ZIP_PATH%.part" & exit /b 1)
echo Keycloak %KEYCLOAK_VERSION%: %ZIP_PATH% (SHA-1 verified)
exit /b 0


rem --- Subroutines ----------------------------------------------------------------

:usage
echo Downloads the Keycloak server zip for deploy-keycloak-service.bat into this project's externals\keycloak.
echo.
echo Usage: download-keycloak.bat [VERSION]
echo   VERSION  e.g. 26.8.2 (default: the latest on %DOWNLOADS_PAGE%)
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
