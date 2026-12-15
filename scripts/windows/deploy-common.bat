@rem SPDX-License-Identifier: Apache-2.0
@rem Copyright 2026 j4ckk0
@rem ---------------------------------------------------------------------------
@rem Subroutines shared by the deploy-*-service.bat scripts; not run alone. A deployer runs one with
@rem   call "%DEPLOY_LIB%" :name [arguments]
@rem in its own environment: no setlocal here, so that what a subroutine sets reaches the deployer.
@rem The deployer sets, before calling: SCRIPT_NAME, PRODUCT_NAME (as in messages), MIN_JAVA_VERSION,
@rem MAX_JAVA_VERSION (optional), JAVA_ARCH, RESERVED_SERVICE_NAMES (bin\ scripts a service .exe would shadow), SERVICE_NAME,
@rem PRUNSRV, WORK_DIR, EXTRACT_DIR, and CREATED_HOME: the product folder this run created, which
@rem :fail removes while no service uses it yet, empty otherwise.
@rem ---------------------------------------------------------------------------
@if "%~1"=="" echo deploy-common.bat holds subroutines for the deploy-*-service.bat scripts: run those. 1>&2 & exit /b 1
@set "DEPLOY_LIB_DIR=%~dp0"
@set "DEPLOY_LIB_ROUTINE=%~1"
@rem goto, not call: a second call would expand percent signs and double carets in the arguments.
@shift /1
@goto %DEPLOY_LIB_ROUTINE%

rem Prints the error, removes this run's temporary folders, and the product folder this run
rem created if no service uses it yet. The caller then exits.
:fail
echo.
rem Messages must not hold redirection or pipe characters, nor quotes: echo would parse them.
echo ERROR: %~1 1>&2
call :cleanup
if not defined CREATED_HOME exit /b 1
echo Removing %CREATED_HOME% 1>&2
rd /s /q "%CREATED_HOME%"
exit /b 1

:cleanup
if defined WORK_DIR if exist "%WORK_DIR%" rd /s /q "%WORK_DIR%"
if defined EXTRACT_DIR if exist "%EXTRACT_DIR%" rd /s /q "%EXTRACT_DIR%"
exit /b 0

rem Reads PROCRUN_VERSION and PROCRUN_SHA512 from procrun-release.properties, which the download
rem scripts read too, so that the pinned release is written once. It is next to this file, in a
rem release as in the repository.
:read_procrun_release
set "PROCRUN_RELEASE=%DEPLOY_LIB_DIR%procrun-release.properties"
if not exist "%PROCRUN_RELEASE%" call :fail "procrun-release.properties is missing: keep it next to %SCRIPT_NAME%." & exit /b 1
set "PROCRUN_VERSION="
set "PROCRUN_SHA512="
for /f "usebackq eol=# tokens=1,* delims==" %%a in ("%PROCRUN_RELEASE%") do (
    if "%%a"=="PROCRUN_VERSION" set "PROCRUN_VERSION=%%b"
    if "%%a"=="PROCRUN_SHA512" set "PROCRUN_SHA512=%%b"
)
if not defined PROCRUN_SHA512 call :fail "No PROCRUN_SHA512 in %PROCRUN_RELEASE%" & exit /b 1
exit /b 0

rem Service names become file names, bin\<name>.exe, and unquoted arguments: letters, digits, dots,
rem dashes and underscores only, and not the name of a bin\ script that the .exe would shadow.
:check_service_name
set SERVICE_NAME | findstr /r /x /c:"SERVICE_NAME=[A-Za-z0-9_.-][A-Za-z0-9_.-]*" >nul
if errorlevel 1 call :fail "The service name may hold letters, digits, dots, dashes and underscores only." & exit /b 1
for %%n in (%RESERVED_SERVICE_NAMES%) do if /i "%SERVICE_NAME%"=="%%n" call :fail "The service name %SERVICE_NAME% would shadow bin\%%n.bat: choose another." & exit /b 1
exit /b 0

rem Fails if path %1 holds ; or #, on which procrun splits StartParams, StopParams and JvmOptions.
:check_path
set "PATH_TO_CHECK=%~1"
set "PATH_CHECKED=%PATH_TO_CHECK:;=%"
set "PATH_CHECKED=%PATH_CHECKED:#=%"
if not "%PATH_CHECKED%"=="%PATH_TO_CHECK%" call :fail "%~1 holds a ; or a #, which procrun cannot pass on: choose another INSTALL_ROOT." & exit /b 1
exit /b 0

rem Checks that JAVA_HOME holds a Java the service can load: version and architecture
rem from its 'release' file, and the server jvm.dll that procrun loads. Without JAVA_HOME, takes the
rem Java that 'java' on PATH runs: java.home in its settings, which are not translated.
:check_java
if defined JAVA_HOME goto :java_home_known
for /f "tokens=1,* delims==" %%a in ('java -XshowSettings:properties -version 2^>^&1 ^| findstr /c:"java.home ="') do set "JAVA_HOME=%%b"
if not defined JAVA_HOME call :fail "No Java found: install a 64-bit Java %MIN_JAVA_VERSION% or later, or give its folder with /java-home." & exit /b 1
if "%JAVA_HOME:~0,1%"==" " set "JAVA_HOME=%JAVA_HOME:~1%"
:java_home_known
set "JAVA_HOME=%JAVA_HOME:"=%"
if "%JAVA_HOME:~-1%"=="\" set "JAVA_HOME=%JAVA_HOME:~0,-1%"
if not exist "%JAVA_HOME%\bin\server\jvm.dll" call :fail "No %JAVA_HOME%\bin\server\jvm.dll: JAVA_HOME must point to a Java %MIN_JAVA_VERSION%+ JDK or JRE." & exit /b 1
if not exist "%JAVA_HOME%\release" call :fail "No %JAVA_HOME%\release file: cannot tell the Java version." & exit /b 1
set "JAVA_VERSION="
set "JAVA_MAJOR="
set "JAVA_OS_ARCH="
for /f "tokens=1,* delims==" %%k in ('findstr /b /c:"JAVA_VERSION=" /c:"OS_ARCH=" "%JAVA_HOME%\release"') do (
    if "%%k"=="JAVA_VERSION" set "JAVA_VERSION=%%~l"
    if "%%k"=="OS_ARCH" set "JAVA_OS_ARCH=%%~l"
)
for /f "tokens=1 delims=." %%m in ("%JAVA_VERSION%") do set "JAVA_MAJOR=%%m"
if not defined JAVA_MAJOR call :fail "Cannot read the Java version from %JAVA_HOME%\release" & exit /b 1
if %JAVA_MAJOR% LSS %MIN_JAVA_VERSION% call :fail "Java %JAVA_VERSION% found in %JAVA_HOME%; %PRODUCT_NAME% needs Java %MIN_JAVA_VERSION% or later." & exit /b 1
rem A newer Java than the product supports is reported, not refused: it often works.
if not defined MAX_JAVA_VERSION goto :java_version_checked
if %JAVA_MAJOR% GTR %MAX_JAVA_VERSION% echo WARNING: %PRODUCT_NAME% supports Java %MIN_JAVA_VERSION% to %MAX_JAVA_VERSION%; Java %JAVA_VERSION% is newer, and untested with it. 1>&2
:java_version_checked
rem Vendors spell the architecture either way; skip the check if the release file omits it.
if /i "%JAVA_OS_ARCH%"=="amd64" set "JAVA_OS_ARCH=x86_64"
if /i "%JAVA_OS_ARCH%"=="arm64" set "JAVA_OS_ARCH=aarch64"
if not defined JAVA_OS_ARCH set "JAVA_OS_ARCH=%JAVA_ARCH%"
if /i not "%JAVA_OS_ARCH%"=="%JAVA_ARCH%" call :fail "The Java in %JAVA_HOME% is %JAVA_OS_ARCH%; this %PROCESSOR_ARCHITECTURE% Windows needs a %JAVA_ARCH% Java." & exit /b 1
echo Java %JAVA_VERSION% (%JAVA_OS_ARCH%) in %JAVA_HOME%
exit /b 0

rem Sets FILE_HASH to the %2 hash (SHA1, SHA512) of file %1, as lowercase hex without spaces.
rem certutil prints a localized title, then the hash, then a localized status line.
:hash_file
set "FILE_HASH="
for /f "skip=1 delims=" %%h in ('certutil -hashfile "%~1" %2') do if not defined FILE_HASH set "FILE_HASH=%%h"
if defined FILE_HASH set "FILE_HASH=%FILE_HASH: =%"
exit /b 0

rem Checks zip %1 against the .sha512 file next to it, if there is one: sha512sum's "HASH  NAME",
rem or gpg's "NAME: 8320A89E 5ED2DF16 ...", in uppercase groups over several lines, as some Apache
rem projects write it.
:check_zip_sha512
if not exist "%~1.sha512" echo No %~1.sha512 file next to the zip: its checksum is not checked.
if not exist "%~1.sha512" exit /b 0
set "EXPECTED_SHA512="
set "SHA512_FIRST="
for /f "usebackq tokens=1" %%h in ("%~1.sha512") do if not defined SHA512_FIRST set "SHA512_FIRST=%%h"
set "SHA512_FORMAT=gpg"
if defined SHA512_FIRST if not "%SHA512_FIRST:~127,1%"=="" if "%SHA512_FIRST:~128,1%"=="" set "SHA512_FORMAT=sha512sum"
if "%SHA512_FORMAT%"=="sha512sum" set "EXPECTED_SHA512=%SHA512_FIRST%"
if "%SHA512_FORMAT%"=="gpg" for /f "usebackq delims=" %%l in ("%~1.sha512") do call :append_hash_line "%%l"
if defined EXPECTED_SHA512 set "EXPECTED_SHA512=%EXPECTED_SHA512: =%"
call :hash_file "%~1" SHA512
if /i not "%FILE_HASH%"=="%EXPECTED_SHA512%" call :fail "%~1 does not match %~1.sha512: download it again." & exit /b 1
echo %PRODUCT_NAME% zip: SHA-512 verified.
exit /b 0

rem Appends line %1 of a gpg-style checksum file to EXPECTED_SHA512, without the "NAME:" that
rem starts the first line.
:append_hash_line
set "HASH_LINE=%~1"
set "HASH_LINE=%HASH_LINE:*:=%"
set "EXPECTED_SHA512=%EXPECTED_SHA512%%HASH_LINE%"
exit /b 0

rem Unzips %1 into folder %2, with tar.exe when Windows has it, PowerShell otherwise.
:unzip
if not exist "%~2" mkdir "%~2" || exit /b 1
rem Windows' own tar, which reads zip files: a GNU tar earlier in PATH (Git, Cygwin) does not.
if not exist "%SystemRoot%\System32\tar.exe" goto :unzip_powershell
"%SystemRoot%\System32\tar.exe" -xf "%~1" -C "%~2"
exit /b %errorlevel%
:unzip_powershell
powershell -NoProfile -ExecutionPolicy Bypass -Command "$ProgressPreference='SilentlyContinue'; Expand-Archive -LiteralPath '%~1' -DestinationPath '%~2'"
exit /b %errorlevel%

rem Returns 0 if %1 is a port number from 1 to 65535, else 1, silently. Digits only, no leading
rem zero, at most 5 digits: only then can the range test compare numbers.
:is_port
echo %~1| findstr /r /x "[1-9][0-9]*" >nul
if errorlevel 1 exit /b 1
set "PORT_TO_CHECK=%~1"
if not "%PORT_TO_CHECK:~5%"=="" exit /b 1
if %PORT_TO_CHECK% GTR 65535 exit /b 1
exit /b 0

rem Returns 0 if %1 is a size in MB from 1 to 999999, else 1, silently.
:is_size
echo %~1| findstr /r /x "[1-9][0-9]*" >nul
if errorlevel 1 exit /b 1
set "SIZE_TO_CHECK=%~1"
if not "%SIZE_TO_CHECK:~6%"=="" exit /b 1
exit /b 0

rem Creates the inbound firewall rule %1 for TCP port %2, for the service's program only,
rem replacing a rule of that name left by an earlier install. netsh's output is localized, so
rem only its exit code is read.
:open_firewall
netsh advfirewall firewall delete rule name="%~1" >nul 2>&1
netsh advfirewall firewall add rule name="%~1" dir=in action=allow protocol=TCP localport=%~2 program="%PRUNSRV%" enable=yes profile=any >nul
if errorlevel 1 echo WARNING: could not create the firewall rule %~1 for port %~2. 1>&2
if errorlevel 1 exit /b 1
echo Firewall: port %~2 open for %PRODUCT_NAME% (rule: %~1)
exit /b 0

rem Makes Windows restart the service when it fails: when its process dies, or when the product
rem exits with an error, which procrun reports as a service-specific error (hence failureflag).
rem The failure count resets after a day; a clean stop is no failure. sc output is localized,
rem so only its exit codes are read.
:set_recovery
sc failure "%SERVICE_NAME%" reset= 86400 actions= restart/60000/restart/60000/restart/300000 >nul
if errorlevel 1 echo WARNING: could not set the recovery actions of %SERVICE_NAME%. 1>&2
if errorlevel 1 exit /b 1
sc failureflag "%SERVICE_NAME%" 1 >nul
if errorlevel 1 echo WARNING: could not make %SERVICE_NAME% restart when %PRODUCT_NAME% exits with an error. 1>&2
if errorlevel 1 exit /b 1
echo Recovery: Windows restarts %SERVICE_NAME% 1 minute after each of its first two failures of the day, then 5 minutes after each further one.
exit /b 0
