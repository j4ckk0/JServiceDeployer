@echo off
rem SPDX-License-Identifier: Apache-2.0
rem Copyright 2026 j4ckk0
rem ---------------------------------------------------------------------------
rem Deploys Apache Directory Server (ApacheDS) as a Windows service run by Apache Commons Daemon
rem procrun, from the two zips given: ApacheDS's and procrun's, downloaded beforehand from Apache
rem (see README.txt). Downloads nothing. Unzips and secures ApacheDS, then copies procrun and
rem service.bat into its bin\ folder and runs 'bin\service.bat install', which then manages the
rem service as Tomcat's does. The instance is ApacheDS's 'default', as the zip ships it.
rem
rem Usage, as Administrator: deploy-apacheds-service.bat [OPTIONS] APACHEDS_ZIP PROCRUN_ZIP
rem                          [INSTALL_ROOT] [SERVICE_NAME]
rem Options: run with /?. Documentation: https://github.com/j4ckk0/windows-service-scripts
rem Needs service.bat and procrun-release.properties next to this script (in the repository, the
rem latter one folder up), 64-bit Windows 10 1803 / Server 2019 or later, and a 64-bit Java 11+,
rem found through JAVA_HOME, else through java on PATH.
rem Exit codes: 0 done; 1 not installed; 3 installed, but ApacheDS stopped while starting.
rem ---------------------------------------------------------------------------
setlocal EnableExtensions DisableDelayedExpansion

rem Read before the argument loop: shift moves %0 too.
set "SCRIPT_DIR=%~dp0"
set "SCRIPT_NAME=%~nx0"

set "MIN_JAVA_VERSION=11"
rem service.bat's default name, which the executables keep until it renames them.
set "DEFAULT_SERVICE_NAME=apacheds-default"
set "INSTANCE=default"
rem Well-known SIDs, as account names are localized: LocalService, SYSTEM, Administrators, Users.
set "SID_SERVICE=*S-1-5-19"
set "SID_SYSTEM=*S-1-5-18"
set "SID_ADMINS=*S-1-5-32-544"
set "SID_USERS=*S-1-5-32-545"
rem Seconds to wait for ApacheDS to listen after starting the service.
set "START_TIMEOUT=120"

set "WORK_DIR="
set "EXTRACT_DIR="
set "CREATED_HOME="

rem --- Arguments --------------------------------------------------------------
set "START_SERVICE=1"
set "ADS_ZIP="
set "PROCRUN_ZIP_PATH="
set "HEAP_MIN="
set "HEAP_MAX="
set "STARTUP="
set "RECOVERY="
set "INSTALL_ROOT="
set "SERVICE_NAME="
:parse_args
if "%~1"=="" goto :args_parsed
set "ARG=%~1"
if "%ARG%"=="/?" goto :usage
if /i "%ARG%"=="/nostart" set "START_SERVICE=" & shift & goto :parse_args
for %%o in (/java-home /heap-min /heap-max /startup) do if /i "%ARG%"=="%%o" if "%~2"=="" call :fail "%%o needs a value; run %SCRIPT_NAME% alone for help." & exit /b 1
if /i "%ARG%"=="/java-home" set "JAVA_HOME=%~f2" & shift & shift & goto :parse_args
if /i "%ARG%"=="/heap-min" set "HEAP_MIN=%~2" & shift & shift & goto :parse_args
if /i "%ARG%"=="/heap-max" set "HEAP_MAX=%~2" & shift & shift & goto :parse_args
if /i "%ARG%"=="/startup" set "STARTUP=%~2" & shift & shift & goto :parse_args
if /i "%ARG%"=="/recovery" set "RECOVERY=1" & shift & goto :parse_args
if "%ARG:~0,1%"=="/" call :fail "Unknown option %ARG%; run %SCRIPT_NAME% alone for help." & exit /b 1
if not defined ADS_ZIP set "ADS_ZIP=%~f1" & shift & goto :parse_args
if not defined PROCRUN_ZIP_PATH set "PROCRUN_ZIP_PATH=%~f1" & shift & goto :parse_args
if not defined INSTALL_ROOT set "INSTALL_ROOT=%~f1" & shift & goto :parse_args
if not defined SERVICE_NAME set "SERVICE_NAME=%~1" & shift & goto :parse_args
call :fail "Too many arguments; run %SCRIPT_NAME% alone for help." & exit /b 1
:args_parsed
if not defined ADS_ZIP goto :usage
if not defined PROCRUN_ZIP_PATH goto :usage
if not defined INSTALL_ROOT set "INSTALL_ROOT=%ProgramFiles%\ApacheDS"
if "%INSTALL_ROOT:~-1%"=="\" set "INSTALL_ROOT=%INSTALL_ROOT:~0,-1%"
if not defined SERVICE_NAME set "SERVICE_NAME=%DEFAULT_SERVICE_NAME%"
call :check_service_name || exit /b 1
call :check_path "%INSTALL_ROOT%" || exit /b 1

if not exist "%ADS_ZIP%" call :fail "ApacheDS zip not found: %ADS_ZIP%" & exit /b 1
if not exist "%PROCRUN_ZIP_PATH%" call :fail "Procrun zip not found: %PROCRUN_ZIP_PATH%" & exit /b 1

rem Java heap in MB, given to service.bat as JvmMs and JvmMx; the JVM's defaults otherwise.
if defined HEAP_MIN call :is_size "%HEAP_MIN%" || (call :fail "/heap-min takes a size in MB, from 1 to 999999, not %HEAP_MIN%." & exit /b 1)
if defined HEAP_MAX call :is_size "%HEAP_MAX%" || (call :fail "/heap-max takes a size in MB, from 1 to 999999, not %HEAP_MAX%." & exit /b 1)
rem Compared only when both are given: cmd expands the whole line first, and an empty side breaks it.
if not defined HEAP_MIN goto :heap_checked
if not defined HEAP_MAX goto :heap_checked
if %HEAP_MIN% GTR %HEAP_MAX% call :fail "The minimum heap, %HEAP_MIN% MB, is larger than the maximum, %HEAP_MAX% MB." & exit /b 1
:heap_checked

if not defined STARTUP set "STARTUP=auto"
if /i "%STARTUP%"=="auto" set "STARTUP=auto" & goto :startup_checked
if /i "%STARTUP%"=="delayed" set "STARTUP=delayed" & goto :startup_checked
if /i "%STARTUP%"=="manual" set "STARTUP=manual" & goto :startup_checked
call :fail "/startup takes auto, delayed or manual, not %STARTUP%." & exit /b 1
:startup_checked

rem --- Prerequisites ----------------------------------------------------------
set "SERVICE_BAT=%SCRIPT_DIR%service.bat"
if not exist "%SERVICE_BAT%" call :fail "service.bat is missing: keep it next to %SCRIPT_NAME%." & exit /b 1
call :read_procrun_release || exit /b 1
rem fltmc needs an elevated prompt, and unlike 'net session' works without the Server service.
fltmc >nul 2>&1
if errorlevel 1 call :fail "Run this script from a command prompt opened as Administrator." & exit /b 1

rem A 32-bit cmd.exe would see the wrong Program Files and System32.
if defined PROCESSOR_ARCHITEW6432 call :fail "Run this script from the 64-bit cmd.exe." & exit /b 1
set "PROCRUN_ARCH="
set "JAVA_ARCH="
if /i "%PROCESSOR_ARCHITECTURE%"=="AMD64" set "PROCRUN_ARCH=amd64" & set "JAVA_ARCH=x86_64"
if /i "%PROCESSOR_ARCHITECTURE%"=="ARM64" set "PROCRUN_ARCH=arm64" & set "JAVA_ARCH=aarch64"
if not defined PROCRUN_ARCH call :fail "Unsupported processor architecture: %PROCESSOR_ARCHITECTURE%" & exit /b 1

sc query "%SERVICE_NAME%" >nul 2>&1
if not errorlevel 1 call :fail "A service named %SERVICE_NAME% already exists. Remove it first, with service.bat remove %SERVICE_NAME% in its ApacheDS bin folder." & exit /b 1

call :check_java || exit /b 1

rem --- Procrun ----------------------------------------------------------------
set "WORK_DIR=%TEMP%\apacheds-service-install-%RANDOM%%RANDOM%"
mkdir "%WORK_DIR%" || (call :fail "Cannot create %WORK_DIR%" & exit /b 1)

call :hash_file "%PROCRUN_ZIP_PATH%" SHA512
if /i not "%FILE_HASH%"=="%PROCRUN_SHA512%" call :fail "%PROCRUN_ZIP_PATH% does not match the SHA-512 in procrun-release.properties: it is not the procrun %PROCRUN_VERSION% release." & exit /b 1
echo Procrun %PROCRUN_VERSION%: SHA-512 verified.

call :unzip "%PROCRUN_ZIP_PATH%" "%WORK_DIR%\procrun" || (call :fail "Cannot unzip %PROCRUN_ZIP_PATH%" & exit /b 1)
set "PROCRUN_SRV=%WORK_DIR%\procrun\%PROCRUN_ARCH%\prunsrv.exe"
rem The service manager GUI is 32-bit on amd64, which is fine: it only edits the service's settings.
set "PROCRUN_MGR=%WORK_DIR%\procrun\prunmgr.exe"
if "%PROCRUN_ARCH%"=="arm64" set "PROCRUN_MGR=%WORK_DIR%\procrun\arm64\prunmgr.exe"
if not exist "%PROCRUN_SRV%" call :fail "%PROCRUN_ZIP_PATH% has no %PROCRUN_ARCH%\prunsrv.exe" & exit /b 1

rem --- ApacheDS files ---------------------------------------------------------
call :check_ads_zip_hash || exit /b 1

if not exist "%INSTALL_ROOT%" mkdir "%INSTALL_ROOT%" || (call :fail "Cannot create %INSTALL_ROOT%" & exit /b 1)
rem Unzip next to the final folder, so that moving it into place is a rename.
set "EXTRACT_DIR=%INSTALL_ROOT%\.extract-%RANDOM%%RANDOM%"
echo Unzipping %ADS_ZIP%
call :unzip "%ADS_ZIP%" "%EXTRACT_DIR%" || (call :fail "Cannot unzip %ADS_ZIP%" & exit /b 1)

rem The zip holds one apacheds-<version>\ folder, whose version may differ from the release's:
rem the 2.0.0.AM27 zip holds apacheds-2.0.0.AM28-SNAPSHOT\.
set "ADS_DIRNAME="
for /d %%d in ("%EXTRACT_DIR%\apacheds-*") do set "ADS_DIRNAME=%%~nxd"
if not defined ADS_DIRNAME call :fail "%ADS_ZIP% does not hold an apacheds-VERSION folder." & exit /b 1
set "ADS_SOURCE=%EXTRACT_DIR%\%ADS_DIRNAME%"
if not exist "%ADS_SOURCE%\bin\apacheds.bat" call :fail "%ADS_ZIP% is not an ApacheDS zip distribution." & exit /b 1
if not exist "%ADS_SOURCE%\instances\%INSTANCE%\conf\config.ldif" call :fail "%ADS_ZIP% has no instances\%INSTANCE%\conf\config.ldif: it is not an ApacheDS zip distribution." & exit /b 1
set "JAR_COUNT=0"
for %%j in ("%ADS_SOURCE%\lib\apacheds-service-*.jar") do set /a "JAR_COUNT+=1"
if not "%JAR_COUNT%"=="1" call :fail "%ADS_ZIP% is not an ApacheDS zip distribution: it needs exactly one lib\apacheds-service-*.jar." & exit /b 1

rem The folder is named after the zip, apacheds-2.0.0.AM27, which tells the release, unless a
rem browser renamed it, as "apacheds-2.0.0.AM27 (1).zip": then after the folder inside.
for %%f in ("%ADS_ZIP%") do set "ADS_RELEASE=%%~nf"
echo %ADS_RELEASE%| findstr /r /x /i "apacheds-[0-9][0-9A-Za-z.-]*" >nul
if errorlevel 1 set "ADS_RELEASE=%ADS_DIRNAME%"
set "ADS_HOME=%INSTALL_ROOT%\%ADS_RELEASE%"
if exist "%ADS_HOME%" call :fail "%ADS_HOME% already exists; remove it or choose another INSTALL_ROOT." & exit /b 1

move "%ADS_SOURCE%" "%ADS_HOME%" >nul || (call :fail "Cannot move ApacheDS to %ADS_HOME%" & exit /b 1)
set "CREATED_HOME=1"
rd /s /q "%EXTRACT_DIR%"
set "EXTRACT_DIR="
echo ApacheDS unzipped to %ADS_HOME%

rem --- Permissions ------------------------------------------------------------
set "INSTANCES_DIR=%ADS_HOME%\instances"
for %%d in (log run tmp) do if not exist "%INSTANCES_DIR%\%INSTANCE%\%%d" mkdir "%INSTANCES_DIR%\%INSTANCE%\%%d"
rem Nothing inherited: under a drive root, inherited rights would let any user replace the code
rem the service runs. instances\ holds the directory data, the configuration, which ApacheDS
rem rewrites at its first start, and run\.shutdown.pwd, which lets whoever reads it stop the
rem server: only administrators and the service may use it.
icacls "%ADS_HOME%" /inheritance:r /grant:r "%SID_ADMINS%:(OI)(CI)F" "%SID_SYSTEM%:(OI)(CI)F" "%SID_SERVICE%:(OI)(CI)RX" "%SID_USERS%:(OI)(CI)RX" >nul || (call :fail "Cannot set permissions on %ADS_HOME%" & exit /b 1)
icacls "%INSTANCES_DIR%" /inheritance:r /grant:r "%SID_ADMINS%:(OI)(CI)F" "%SID_SYSTEM%:(OI)(CI)F" "%SID_SERVICE%:(OI)(CI)M" >nul || (call :fail "Cannot set permissions on %INSTANCES_DIR%" & exit /b 1)

rem --- Service: ApacheDS's bin\service.bat, as Tomcat's ------------------------------------
rem Procrun goes into bin\ under service.bat's default names, with its licence and notice, which the
rem Apache License asks to travel with the binaries.
copy /y "%PROCRUN_SRV%" "%ADS_HOME%\bin\%DEFAULT_SERVICE_NAME%.exe" >nul || (call :fail "Cannot copy prunsrv.exe into %ADS_HOME%\bin" & exit /b 1)
copy /y "%PROCRUN_MGR%" "%ADS_HOME%\bin\%DEFAULT_SERVICE_NAME%w.exe" >nul || (call :fail "Cannot copy prunmgr.exe into %ADS_HOME%\bin" & exit /b 1)
copy /y "%WORK_DIR%\procrun\LICENSE.txt" "%ADS_HOME%\bin\commons-daemon-LICENSE.txt" >nul
copy /y "%WORK_DIR%\procrun\NOTICE.txt" "%ADS_HOME%\bin\commons-daemon-NOTICE.txt" >nul
copy /y "%SERVICE_BAT%" "%ADS_HOME%\bin\service.bat" >nul || (call :fail "Cannot copy service.bat into %ADS_HOME%\bin" & exit /b 1)
call :install_service || (call :fail "bin\service.bat could not install the service %SERVICE_NAME%." & exit /b 1)
rem Where service.bat left the executables: renamed after the service unless it has the default name.
set "PRUNSRV=%ADS_HOME%\bin\%DEFAULT_SERVICE_NAME%.exe"
set "PRUNMGR=%ADS_HOME%\bin\%DEFAULT_SERVICE_NAME%w.exe"
if /i not "%SERVICE_NAME%"=="%DEFAULT_SERVICE_NAME%" set "PRUNSRV=%ADS_HOME%\bin\%SERVICE_NAME%.exe" & set "PRUNMGR=%ADS_HOME%\bin\%SERVICE_NAME%w.exe"
set "CREATED_HOME="
call :cleanup
set "LOG_DIR=%INSTANCES_DIR%\%INSTANCE%\log"
set "PORT_FILE=%INSTANCES_DIR%\%INSTANCE%\run\.shutdown.port"

rem The service is installed by now: recovery that cannot be set is reported, not rolled back.
if defined RECOVERY call :set_recovery

echo.
echo Service %SERVICE_NAME% installed: %ADS_RELEASE% in %ADS_HOME%
if "%STARTUP%"=="auto" echo It starts automatically with Windows.
if "%STARTUP%"=="delayed" echo It starts automatically with Windows, after the other automatic services.
if "%STARTUP%"=="manual" echo It starts only when started by hand: sc start %SERVICE_NAME%
if not defined START_SERVICE goto :report_not_started

call :start_service
if errorlevel 3 goto :report_still_starting
if errorlevel 1 goto :report_start_failed
echo ApacheDS is running: ldap://localhost:10389
call :report_defaults
call :report_paths
exit /b 0

rem ApacheDS's zip ships an instance meant to be changed: says what to change first.
:report_defaults
echo.
echo DEFAULT SETUP, NOT FOR PRODUCTION, as ApacheDS ships it:
echo   - the administrator, uid=admin,ou=system, has the well-known password: secret
echo   - anonymous access is allowed
echo   - LDAP listens on port 10389 and LDAPS on 10636, on every network interface; while
echo     Windows Firewall is on, it blocks other computers until a rule lets them in
echo Change the administrator password first, with an LDAP client: see README.txt.
exit /b 0

:report_still_starting
echo WARNING: the service is running, but ApacheDS does not listen after %START_TIMEOUT% seconds.
echo Check the logs below.
call :report_paths
exit /b 0

:report_start_failed
echo.
echo ERROR: ApacheDS stopped while starting. Last lines of its logs: 1>&2
powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-ChildItem -Path '%LOG_DIR%\%SERVICE_NAME%-std*.log', '%LOG_DIR%\apacheds.log' -ErrorAction SilentlyContinue | ForEach-Object { '--- ' + $_.Name; Get-Content -Tail 15 -LiteralPath $_.FullName }" 1>&2
call :report_paths
exit /b 3

:report_not_started
echo It is not started yet: start it with  sc start %SERVICE_NAME%
call :report_defaults
call :report_paths
exit /b 0

:report_paths
echo.
echo Instance: "%INSTANCES_DIR%\%INSTANCE%"  (conf\, partitions\)
echo Logs: "%LOG_DIR%"  (apacheds.log, procrun.*.log, %SERVICE_NAME%-stdout.*.log, %SERVICE_NAME%-stderr.*.log)
echo Settings (heap, JVM options, account): "%PRUNMGR%"
echo Service commands, as with Tomcat: "%ADS_HOME%\bin\service.bat" install^|remove %SERVICE_NAME%
exit /b 0


rem --- Subroutines -------------------------------------------------------------

:usage
echo Deploys ApacheDS from its zip as a Windows service run by Apache Commons Daemon procrun.
echo.
echo Usage, as Administrator:
echo   %SCRIPT_NAME% [/java-home DIR] [/heap-min MB] [/heap-max MB]
echo       [/startup MODE] [/recovery] [/nostart]
echo       APACHEDS_ZIP PROCRUN_ZIP [INSTALL_ROOT] [SERVICE_NAME]
echo.
echo   /java-home DIR  Java to use, instead of JAVA_HOME
echo   /heap-min MB, /heap-max MB  Java heap sizes (default: the JVM's)
echo   /startup MODE  auto (default), delayed or manual
echo   /recovery     Windows restarts the service when it fails
echo   /nostart      install the service without starting it (it is started by default)
echo.
echo   APACHEDS_ZIP  apacheds-^<version^>.zip from https://directory.apache.org/apacheds/downloads.html,
echo                 checked against its .sha512 file if it is next to it
echo   PROCRUN_ZIP   commons-daemon-^<version^>-bin-windows.zip, from Apache Commons Daemon
echo                 (where to download both zips: README.txt)
echo   INSTALL_ROOT  folder that receives apacheds-^<version^> (default: %ProgramFiles%\ApacheDS)
echo   SERVICE_NAME  service name, without spaces (default: %DEFAULT_SERVICE_NAME%)
echo.
echo ApacheDS runs its default instance as shipped: change its administrator password first.
echo Requires a 64-bit Java %MIN_JAVA_VERSION% or later: JAVA_HOME, /java-home, or java on PATH.
exit /b 1

rem Runs 'bin\service.bat install' with this script's choices, given the way Tomcat's
rem service.bat takes them: environment variables. JRE_HOME is cleared, as service.bat would
rem prefer it to the JAVA_HOME this script checked; JvmMs and JvmMx too, unless given.
:install_service
setlocal
set "APACHEDS_HOME=%ADS_HOME%"
set "APACHEDS_INSTANCE=%INSTANCE%"
set "JRE_HOME="
set "SERVICE_STARTUP_MODE=%STARTUP%"
set "JvmMs=%HEAP_MIN%"
set "JvmMx=%HEAP_MAX%"
set "RENAME_ARG="
if /i not "%SERVICE_NAME%"=="%DEFAULT_SERVICE_NAME%" set "RENAME_ARG=--rename"
call "%ADS_HOME%\bin\service.bat" install %SERVICE_NAME% %RENAME_ARG%
exit /b %errorlevel%

rem Checks the ApacheDS zip against the .sha512 file next to it, if there is one. Apache writes
rem it as gpg prints it, "NAME: 8320A89E 5ED2DF16 ...", in uppercase groups over several lines;
rem sha512sum's "hash  NAME" is read too.
:check_ads_zip_hash
if not exist "%ADS_ZIP%.sha512" echo No %ADS_ZIP%.sha512 file next to the zip: its checksum is not checked.
if not exist "%ADS_ZIP%.sha512" exit /b 0
set "EXPECTED_SHA512="
set "SHA512_FIRST="
for /f "usebackq tokens=1" %%h in ("%ADS_ZIP%.sha512") do if not defined SHA512_FIRST set "SHA512_FIRST=%%h"
set "SHA512_FORMAT=gpg"
if defined SHA512_FIRST if not "%SHA512_FIRST:~127,1%"=="" if "%SHA512_FIRST:~128,1%"=="" set "SHA512_FORMAT=sha512sum"
if "%SHA512_FORMAT%"=="sha512sum" set "EXPECTED_SHA512=%SHA512_FIRST%"
if "%SHA512_FORMAT%"=="gpg" for /f "usebackq delims=" %%l in ("%ADS_ZIP%.sha512") do call :append_hash_line "%%l"
if defined EXPECTED_SHA512 set "EXPECTED_SHA512=%EXPECTED_SHA512: =%"
call :hash_file "%ADS_ZIP%" SHA512
if /i not "%FILE_HASH%"=="%EXPECTED_SHA512%" call :fail "%ADS_ZIP% does not match %ADS_ZIP%.sha512: download it again." & exit /b 1
echo ApacheDS zip: SHA-512 verified.
exit /b 0

rem Appends line %1 of a gpg-style checksum file to EXPECTED_SHA512, without the "NAME:" that
rem starts the first line.
:append_hash_line
set "HASH_LINE=%~1"
set "HASH_LINE=%HASH_LINE:*:=%"
set "EXPECTED_SHA512=%EXPECTED_SHA512%%HASH_LINE%"
exit /b 0

rem Returns 0 if %1 is a size in MB from 1 to 999999, else 1, silently.
:is_size
echo %~1| findstr /r /x "[1-9][0-9]*" >nul
if errorlevel 1 exit /b 1
set "SIZE_TO_CHECK=%~1"
if not "%SIZE_TO_CHECK:~6%"=="" exit /b 1
exit /b 0

rem Makes Windows restart the service when it fails: when its process dies, or when ApacheDS
rem exits with an error, which procrun reports as a service-specific error (hence failureflag).
rem The failure count resets after a day; a clean stop is no failure. sc output is localized,
rem so only its exit codes are read.
:set_recovery
sc failure "%SERVICE_NAME%" reset= 86400 actions= restart/60000/restart/60000/restart/300000 >nul
if errorlevel 1 echo WARNING: could not set the recovery actions of %SERVICE_NAME%. 1>&2
if errorlevel 1 exit /b 1
sc failureflag "%SERVICE_NAME%" 1 >nul
if errorlevel 1 echo WARNING: could not make %SERVICE_NAME% restart when ApacheDS exits with an error. 1>&2
if errorlevel 1 exit /b 1
echo Recovery: Windows restarts %SERVICE_NAME% 1 minute after each of its first two failures of the day, then 5 minutes after each further one.
exit /b 0

rem Service names become file names, bin\<name>.exe, and unquoted arguments: letters, digits, dots,
rem dashes and underscores only, and not the name of a bin\ script that the .exe would shadow.
:check_service_name
set SERVICE_NAME | findstr /r /x /c:"SERVICE_NAME=[A-Za-z0-9_.-][A-Za-z0-9_.-]*" >nul
if errorlevel 1 call :fail "The service name may hold letters, digits, dots, dashes and underscores only." & exit /b 1
for %%n in (apacheds cpappend service) do if /i "%SERVICE_NAME%"=="%%n" call :fail "The service name %SERVICE_NAME% would shadow bin\%%n.bat: choose another." & exit /b 1
exit /b 0

rem Fails if path %1 holds ; or #, on which procrun splits StartParams, StopParams and JvmOptions.
:check_path
set "PATH_TO_CHECK=%~1"
set "PATH_CHECKED=%PATH_TO_CHECK:;=%"
set "PATH_CHECKED=%PATH_CHECKED:#=%"
if not "%PATH_CHECKED%"=="%PATH_TO_CHECK%" call :fail "%~1 holds a ; or a #, which procrun cannot pass on: choose another INSTALL_ROOT." & exit /b 1
exit /b 0

rem Reads PROCRUN_VERSION and PROCRUN_SHA512 from procrun-release.properties, which the download
rem scripts read too, so that the pinned release is written once. A release has it next to this
rem script; the repository has it one folder up, shared by every product.
:read_procrun_release
set "PROCRUN_RELEASE=%SCRIPT_DIR%procrun-release.properties"
if not exist "%PROCRUN_RELEASE%" set "PROCRUN_RELEASE=%SCRIPT_DIR%..\procrun-release.properties"
if not exist "%PROCRUN_RELEASE%" call :fail "procrun-release.properties is missing: keep it next to %SCRIPT_NAME%." & exit /b 1
set "PROCRUN_VERSION="
set "PROCRUN_SHA512="
for /f "usebackq eol=# tokens=1,* delims==" %%a in ("%PROCRUN_RELEASE%") do (
    if "%%a"=="PROCRUN_VERSION" set "PROCRUN_VERSION=%%b"
    if "%%a"=="PROCRUN_SHA512" set "PROCRUN_SHA512=%%b"
)
if not defined PROCRUN_SHA512 call :fail "No PROCRUN_SHA512 in %PROCRUN_RELEASE%" & exit /b 1
exit /b 0

rem Starts the service, then waits for ApacheDS: procrun reports the service running as soon as
rem the JVM is up, while ApacheDS takes a few seconds more and may still fail and stop the
rem service. run\.shutdown.port appears once ApacheDS listens; this run's install has none yet.
rem Returns 0 once it appeared, 1 if the service did not start or stopped, 3 if it is still
rem running without it after START_TIMEOUT seconds.
:start_service
echo Starting service %SERVICE_NAME%...
if exist "%PORT_FILE%" del /q "%PORT_FILE%"
"%PRUNSRV%" //ES//%SERVICE_NAME%
if errorlevel 1 exit /b 1
set /a "WAIT_LEFT=START_TIMEOUT"
:start_service_wait
rem ping waits about 2 seconds; 'timeout' fails when the script's input is redirected.
ping -n 3 127.0.0.1 >nul
if exist "%PORT_FILE%" exit /b 0
rem sc translates its labels, not its state names; STOPPED never appears for a running service.
sc query "%SERVICE_NAME%" | "%SystemRoot%\System32\find.exe" "STOPPED" >nul
if not errorlevel 1 exit /b 1
set /a "WAIT_LEFT-=2"
if %WAIT_LEFT% GTR 0 goto :start_service_wait
exit /b 3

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
if %JAVA_MAJOR% LSS %MIN_JAVA_VERSION% call :fail "Java %JAVA_VERSION% found in %JAVA_HOME%; this service needs Java %MIN_JAVA_VERSION% or later." & exit /b 1
rem Vendors spell the architecture either way; skip the check if the release file omits it.
if /i "%JAVA_OS_ARCH%"=="amd64" set "JAVA_OS_ARCH=x86_64"
if /i "%JAVA_OS_ARCH%"=="arm64" set "JAVA_OS_ARCH=aarch64"
if not defined JAVA_OS_ARCH set "JAVA_OS_ARCH=%JAVA_ARCH%"
if /i not "%JAVA_OS_ARCH%"=="%JAVA_ARCH%" call :fail "The Java in %JAVA_HOME% is %JAVA_OS_ARCH%; this %PROCESSOR_ARCHITECTURE% Windows needs a %JAVA_ARCH% Java." & exit /b 1
echo Java %JAVA_VERSION% (%JAVA_OS_ARCH%) in %JAVA_HOME%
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

rem Sets FILE_HASH to the %2 hash (SHA1, SHA512) of file %1, as lowercase hex without spaces.
rem certutil prints a localized title, then the hash, then a localized status line.
:hash_file
set "FILE_HASH="
for /f "skip=1 delims=" %%h in ('certutil -hashfile "%~1" %2') do if not defined FILE_HASH set "FILE_HASH=%%h"
if defined FILE_HASH set "FILE_HASH=%FILE_HASH: =%"
exit /b 0

rem Prints the error, removes this run's temporary folders, and the ApacheDS folder this run
rem created if no service uses it yet. The caller then exits.
:fail
echo.
rem Messages must not hold redirection or pipe characters, nor quotes: echo would parse them.
echo ERROR: %~1 1>&2
call :cleanup
if not defined CREATED_HOME exit /b 1
echo Removing %ADS_HOME% 1>&2
rd /s /q "%ADS_HOME%"
exit /b 1

:cleanup
if defined WORK_DIR if exist "%WORK_DIR%" rd /s /q "%WORK_DIR%"
if defined EXTRACT_DIR if exist "%EXTRACT_DIR%" rd /s /q "%EXTRACT_DIR%"
exit /b 0
