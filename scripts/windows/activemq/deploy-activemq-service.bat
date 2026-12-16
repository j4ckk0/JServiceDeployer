@echo off
rem SPDX-License-Identifier: Apache-2.0
rem Copyright 2026 j4ckk0
rem ---------------------------------------------------------------------------
rem Deploys an Apache ActiveMQ Classic broker as a Windows service run by Apache Commons Daemon
rem procrun, from the two zips given: ActiveMQ's and procrun's, downloaded beforehand from Apache
rem (see README.txt). Downloads nothing. Unzips and secures ActiveMQ, then copies procrun and
rem service.bat into its bin\ folder and runs 'bin\service.bat install', which then manages the
rem service as Tomcat's does. The broker keeps the configuration the zip ships, in conf\.
rem
rem Usage, as Administrator: deploy-activemq-service.bat [OPTIONS] ACTIVEMQ_ZIP PROCRUN_ZIP
rem                          [INSTALL_ROOT] [SERVICE_NAME]
rem Options: run with /?. Documentation: https://github.com/j4ckk0/windows-service-scripts
rem Needs service.bat, deploy-common.bat and procrun-release.properties next to this script (in
rem the repository, the latter two one folder up), 64-bit Windows 10 1803 / Server 2019 or later,
rem and a 64-bit Java 17+, found through JAVA_HOME, else through java on PATH.
rem Exit codes: 0 done; 1 not installed; 3 installed, but ActiveMQ stopped while starting.
rem ---------------------------------------------------------------------------
setlocal EnableExtensions DisableDelayedExpansion

rem Read before the argument loop: shift moves %0 too.
set "SCRIPT_DIR=%~dp0"
set "SCRIPT_NAME=%~nx0"
rem The shared subroutines, next to this script in a release, one folder up in the repository.
set "DEPLOY_LIB=%SCRIPT_DIR%deploy-common.bat"
if not exist "%DEPLOY_LIB%" set "DEPLOY_LIB=%SCRIPT_DIR%..\deploy-common.bat"
if not exist "%DEPLOY_LIB%" echo ERROR: deploy-common.bat is missing: keep it next to %SCRIPT_NAME%. 1>&2 & exit /b 1
rem Read by deploy-common.bat: the name in messages, and the bin\ scripts a service .exe would shadow.
set "PRODUCT_NAME=ActiveMQ"
set "RESERVED_SERVICE_NAMES=activemq activemq-admin service"

rem ActiveMQ 6.4 supports Java 17 to 25.
set "MIN_JAVA_VERSION=17"
set "MAX_JAVA_VERSION=25"
rem service.bat's default name, which the executables keep until it renames them.
set "DEFAULT_SERVICE_NAME=activemq-broker"
rem Well-known SIDs, as account names are localized: LocalService, SYSTEM, Administrators, Users.
set "SID_SERVICE=*S-1-5-19"
set "SID_SYSTEM=*S-1-5-18"
set "SID_ADMINS=*S-1-5-32-544"
set "SID_USERS=*S-1-5-32-545"
rem Seconds to wait for the broker to start after starting the service.
set "START_TIMEOUT=120"

set "WORK_DIR="
set "EXTRACT_DIR="
set "CREATED_HOME="

rem --- Arguments --------------------------------------------------------------
set "START_SERVICE=1"
set "AMQ_ZIP="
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
if not defined AMQ_ZIP set "AMQ_ZIP=%~f1" & shift & goto :parse_args
if not defined PROCRUN_ZIP_PATH set "PROCRUN_ZIP_PATH=%~f1" & shift & goto :parse_args
if not defined INSTALL_ROOT set "INSTALL_ROOT=%~f1" & shift & goto :parse_args
if not defined SERVICE_NAME set "SERVICE_NAME=%~1" & shift & goto :parse_args
call :fail "Too many arguments; run %SCRIPT_NAME% alone for help." & exit /b 1
:args_parsed
if not defined AMQ_ZIP goto :usage
if not defined PROCRUN_ZIP_PATH goto :usage
if not defined INSTALL_ROOT set "INSTALL_ROOT=%ProgramFiles%\ActiveMQ"
if "%INSTALL_ROOT:~-1%"=="\" set "INSTALL_ROOT=%INSTALL_ROOT:~0,-1%"
if not defined SERVICE_NAME set "SERVICE_NAME=%DEFAULT_SERVICE_NAME%"
call "%DEPLOY_LIB%" :check_service_name || exit /b 1
call "%DEPLOY_LIB%" :check_path "%INSTALL_ROOT%" || exit /b 1

if not exist "%AMQ_ZIP%" call :fail "ActiveMQ zip not found: %AMQ_ZIP%" & exit /b 1
if not exist "%PROCRUN_ZIP_PATH%" call :fail "Procrun zip not found: %PROCRUN_ZIP_PATH%" & exit /b 1

rem Java heap in MB, given to service.bat as JvmMs and JvmMx; ActiveMQ's 1024 each otherwise.
if defined HEAP_MIN call "%DEPLOY_LIB%" :is_size "%HEAP_MIN%" || (call :fail "/heap-min takes a size in MB, from 1 to 999999, not %HEAP_MIN%." & exit /b 1)
if defined HEAP_MAX call "%DEPLOY_LIB%" :is_size "%HEAP_MAX%" || (call :fail "/heap-max takes a size in MB, from 1 to 999999, not %HEAP_MAX%." & exit /b 1)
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
call "%DEPLOY_LIB%" :read_procrun_release || exit /b 1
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
if not errorlevel 1 call :fail "A service named %SERVICE_NAME% already exists. Remove it first, with service.bat remove %SERVICE_NAME% in its ActiveMQ bin folder." & exit /b 1

call "%DEPLOY_LIB%" :check_java || exit /b 1

rem --- Procrun ----------------------------------------------------------------
set "WORK_DIR=%TEMP%\activemq-service-install-%RANDOM%%RANDOM%"
mkdir "%WORK_DIR%" || (call :fail "Cannot create %WORK_DIR%" & exit /b 1)

call "%DEPLOY_LIB%" :hash_file "%PROCRUN_ZIP_PATH%" SHA512
if /i not "%FILE_HASH%"=="%PROCRUN_SHA512%" call :fail "%PROCRUN_ZIP_PATH% does not match the SHA-512 in procrun-release.properties: it is not the procrun %PROCRUN_VERSION% release." & exit /b 1
echo Procrun %PROCRUN_VERSION%: SHA-512 verified.

call "%DEPLOY_LIB%" :unzip "%PROCRUN_ZIP_PATH%" "%WORK_DIR%\procrun" || (call :fail "Cannot unzip %PROCRUN_ZIP_PATH%" & exit /b 1)
set "PROCRUN_SRV=%WORK_DIR%\procrun\%PROCRUN_ARCH%\prunsrv.exe"
rem The service manager GUI is 32-bit on amd64, which is fine: it only edits the service's settings.
set "PROCRUN_MGR=%WORK_DIR%\procrun\prunmgr.exe"
if "%PROCRUN_ARCH%"=="arm64" set "PROCRUN_MGR=%WORK_DIR%\procrun\arm64\prunmgr.exe"
if not exist "%PROCRUN_SRV%" call :fail "%PROCRUN_ZIP_PATH% has no %PROCRUN_ARCH%\prunsrv.exe" & exit /b 1

rem --- ActiveMQ files ---------------------------------------------------------
call "%DEPLOY_LIB%" :check_zip_sha512 "%AMQ_ZIP%" || exit /b 1

if not exist "%INSTALL_ROOT%" mkdir "%INSTALL_ROOT%" || (call :fail "Cannot create %INSTALL_ROOT%" & exit /b 1)
rem Unzip next to the final folder, so that moving it into place is a rename.
set "EXTRACT_DIR=%INSTALL_ROOT%\.extract-%RANDOM%%RANDOM%"
echo Unzipping %AMQ_ZIP%
call "%DEPLOY_LIB%" :unzip "%AMQ_ZIP%" "%EXTRACT_DIR%" || (call :fail "Cannot unzip %AMQ_ZIP%" & exit /b 1)

rem The zip, apache-activemq-<version>-bin.zip, holds one apache-activemq-<version>\ folder, whose
rem name is kept: it tells the release.
set "AMQ_DIRNAME="
for /d %%d in ("%EXTRACT_DIR%\apache-activemq-*") do set "AMQ_DIRNAME=%%~nxd"
if not defined AMQ_DIRNAME call :fail "%AMQ_ZIP% does not hold an apache-activemq-VERSION folder." & exit /b 1
set "AMQ_SOURCE=%EXTRACT_DIR%\%AMQ_DIRNAME%"
if not exist "%AMQ_SOURCE%\bin\activemq.jar" call :fail "%AMQ_ZIP% is not an ActiveMQ Classic distribution: it has no bin\activemq.jar." & exit /b 1
if not exist "%AMQ_SOURCE%\conf\activemq.xml" call :fail "%AMQ_ZIP% is not an ActiveMQ Classic distribution: it has no conf\activemq.xml." & exit /b 1
set "AMQ_HOME=%INSTALL_ROOT%\%AMQ_DIRNAME%"
if exist "%AMQ_HOME%" call :fail "%AMQ_HOME% already exists; remove it or choose another INSTALL_ROOT." & exit /b 1

move "%AMQ_SOURCE%" "%AMQ_HOME%" >nul || (call :fail "Cannot move ActiveMQ to %AMQ_HOME%" & exit /b 1)
set "CREATED_HOME=%AMQ_HOME%"
rd /s /q "%EXTRACT_DIR%"
set "EXTRACT_DIR="
echo ActiveMQ unzipped to %AMQ_HOME%

rem --- Permissions ------------------------------------------------------------
set "CONF_DIR=%AMQ_HOME%\conf"
set "DATA_DIR=%AMQ_HOME%\data"
if not exist "%DATA_DIR%\tmp" mkdir "%DATA_DIR%\tmp"
rem Nothing inherited: under a drive root, inherited rights would let any user replace the code
rem the service runs. conf\ holds the accounts and passwords of the broker, its console and JMX,
rem and keystores: administrators and the service only, which reads it. data\ holds the messages,
rem in KahaDB, and the logs: the service writes there, and no one else reads it.
icacls "%AMQ_HOME%" /inheritance:r /grant:r "%SID_ADMINS%:(OI)(CI)F" "%SID_SYSTEM%:(OI)(CI)F" "%SID_SERVICE%:(OI)(CI)RX" "%SID_USERS%:(OI)(CI)RX" >nul || (call :fail "Cannot set permissions on %AMQ_HOME%" & exit /b 1)
icacls "%CONF_DIR%" /inheritance:r /grant:r "%SID_ADMINS%:(OI)(CI)F" "%SID_SYSTEM%:(OI)(CI)F" "%SID_SERVICE%:(OI)(CI)RX" >nul || (call :fail "Cannot set permissions on %CONF_DIR%" & exit /b 1)
icacls "%DATA_DIR%" /inheritance:r /grant:r "%SID_ADMINS%:(OI)(CI)F" "%SID_SYSTEM%:(OI)(CI)F" "%SID_SERVICE%:(OI)(CI)M" >nul || (call :fail "Cannot set permissions on %DATA_DIR%" & exit /b 1)
rem data\tmp is the JVM's temporary folder: before the web console and Jolokia start, Jetty makes a
rem folder there, deletes it and makes it again. Delete-child lets the service delete what it made.
icacls "%DATA_DIR%\tmp" /grant "%SID_SERVICE%:(CI)(DC)" >nul || (call :fail "Cannot set permissions on %DATA_DIR%\tmp" & exit /b 1)

rem --- Service: ActiveMQ's bin\service.bat, as Tomcat's ------------------------------------
rem Procrun goes into bin\ under service.bat's default names, with its licence and notice, which the
rem Apache License asks to travel with the binaries.
copy /y "%PROCRUN_SRV%" "%AMQ_HOME%\bin\%DEFAULT_SERVICE_NAME%.exe" >nul || (call :fail "Cannot copy prunsrv.exe into %AMQ_HOME%\bin" & exit /b 1)
copy /y "%PROCRUN_MGR%" "%AMQ_HOME%\bin\%DEFAULT_SERVICE_NAME%w.exe" >nul || (call :fail "Cannot copy prunmgr.exe into %AMQ_HOME%\bin" & exit /b 1)
copy /y "%WORK_DIR%\procrun\LICENSE.txt" "%AMQ_HOME%\bin\commons-daemon-LICENSE.txt" >nul
copy /y "%WORK_DIR%\procrun\NOTICE.txt" "%AMQ_HOME%\bin\commons-daemon-NOTICE.txt" >nul
copy /y "%SERVICE_BAT%" "%AMQ_HOME%\bin\service.bat" >nul || (call :fail "Cannot copy service.bat into %AMQ_HOME%\bin" & exit /b 1)
call :install_service || (call :fail "bin\service.bat could not install the service %SERVICE_NAME%." & exit /b 1)
rem Where service.bat left the executables: renamed after the service unless it has the default name.
set "PRUNSRV=%AMQ_HOME%\bin\%DEFAULT_SERVICE_NAME%.exe"
set "PRUNMGR=%AMQ_HOME%\bin\%DEFAULT_SERVICE_NAME%w.exe"
if /i not "%SERVICE_NAME%"=="%DEFAULT_SERVICE_NAME%" set "PRUNSRV=%AMQ_HOME%\bin\%SERVICE_NAME%.exe" & set "PRUNMGR=%AMQ_HOME%\bin\%SERVICE_NAME%w.exe"
set "CREATED_HOME="
set "BROKER_LOG=%DATA_DIR%\activemq.log"

rem The service is installed by now: recovery that cannot be set is reported, not rolled back.
if defined RECOVERY call "%DEPLOY_LIB%" :set_recovery

echo.
echo Service %SERVICE_NAME% installed: %AMQ_DIRNAME% in %AMQ_HOME%
if "%STARTUP%"=="auto" echo It starts automatically with Windows.
if "%STARTUP%"=="delayed" echo It starts automatically with Windows, after the other automatic services.
if "%STARTUP%"=="manual" echo It starts only when started by hand: sc start %SERVICE_NAME%
if not defined START_SERVICE goto :report_not_started

call :start_service
if errorlevel 3 goto :report_still_starting
if errorlevel 1 goto :report_start_failed
echo ActiveMQ is running.
call :report_setup
call :report_paths
call "%DEPLOY_LIB%" :cleanup
exit /b 0

rem Says what of ActiveMQ's shipped configuration still needs changing. The deployer leaves conf\
rem as the zip ships it.
:report_setup
echo.
echo NOT FOR PRODUCTION YET: conf\ is as ActiveMQ ships it.
echo - OpenWire listens on port 61616 on every network interface, and the broker asks clients for
echo   no credentials: the authentication plugin is commented out in conf\activemq.xml. While
echo   Windows Firewall is on, it keeps other computers out.
echo - The web console, http://127.0.0.1:8161/admin/ from this server only, logs in as admin with
echo   the well-known password admin: change it in conf\users.properties.
echo Review conf\ before letting other computers in, then restart the service.
exit /b 0

:report_still_starting
echo WARNING: the service is running, but ActiveMQ has not started after %START_TIMEOUT% seconds.
echo Check the logs below.
call :report_setup
call :report_paths
call "%DEPLOY_LIB%" :cleanup
exit /b 0

:report_start_failed
echo.
echo ERROR: ActiveMQ stopped while starting. Last lines of its logs: 1>&2
powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-ChildItem -Path '%DATA_DIR%\%SERVICE_NAME%-std*.log', '%BROKER_LOG%' -ErrorAction SilentlyContinue | ForEach-Object { '--- ' + $_.Name; Get-Content -Tail 15 -LiteralPath $_.FullName }" 1>&2
call :report_paths
call "%DEPLOY_LIB%" :cleanup
exit /b 3

:report_not_started
echo It is not started yet: start it with  sc start %SERVICE_NAME%
call :report_setup
call :report_paths
call "%DEPLOY_LIB%" :cleanup
exit /b 0

:report_paths
echo.
echo Configuration: "%CONF_DIR%"
echo Messages and logs: "%DATA_DIR%"  (kahadb\, activemq.log, procrun.*.log, %SERVICE_NAME%-stdout.*.log, %SERVICE_NAME%-stderr.*.log)
echo Settings (heap, JVM options, account): "%PRUNMGR%"
echo Service commands, as with Tomcat: "%AMQ_HOME%\bin\service.bat" install^|remove %SERVICE_NAME%
exit /b 0

rem --- Subroutines -------------------------------------------------------------

:usage
echo Deploys an ActiveMQ Classic broker from its zip as a Windows service run by Apache Commons
echo Daemon procrun.
echo.
echo Usage, as Administrator:
echo   %SCRIPT_NAME% [/java-home DIR] [/heap-min MB] [/heap-max MB]
echo       [/startup MODE] [/recovery] [/nostart]
echo       ACTIVEMQ_ZIP PROCRUN_ZIP [INSTALL_ROOT] [SERVICE_NAME]
echo.
echo   /java-home DIR  Java to use, instead of JAVA_HOME
echo   /heap-min MB, /heap-max MB  Java heap sizes (default: 1024 each, as ActiveMQ's launchers)
echo   /startup MODE  auto (default), delayed or manual
echo   /recovery     Windows restarts the service when it fails
echo   /nostart      install the service without starting it (it is started by default)
echo.
echo   ACTIVEMQ_ZIP  apache-activemq-^<version^>-bin.zip, from https://activemq.apache.org/components/classic/download/,
echo                 checked against its .sha512 file if it is next to it
echo   PROCRUN_ZIP   commons-daemon-^<version^>-bin-windows.zip, from Apache Commons Daemon
echo                 (where to download both zips: README.txt)
echo   INSTALL_ROOT  folder that receives apache-activemq-^<version^> (default: %ProgramFiles%\ActiveMQ)
echo   SERVICE_NAME  service name, without spaces (default: %DEFAULT_SERVICE_NAME%)
echo.
echo The broker keeps the configuration the zip ships: OpenWire on port 61616 without
echo authentication, and the web console on this server only, with admin/admin. Review conf\.
echo Requires a 64-bit Java %MIN_JAVA_VERSION% to %MAX_JAVA_VERSION%: JAVA_HOME, /java-home, or java on PATH.
exit /b 1

rem Runs 'bin\service.bat install' with this script's choices, given the way Tomcat's
rem service.bat takes them: environment variables. JRE_HOME is cleared, as service.bat would
rem prefer it to the JAVA_HOME this script checked; JvmMs and JvmMx too, unless given.
:install_service
setlocal
set "ACTIVEMQ_HOME=%AMQ_HOME%"
set "JRE_HOME="
set "SERVICE_STARTUP_MODE=%STARTUP%"
set "JvmMs=%HEAP_MIN%"
set "JvmMx=%HEAP_MAX%"
set "RENAME_ARG="
if /i not "%SERVICE_NAME%"=="%DEFAULT_SERVICE_NAME%" set "RENAME_ARG=--rename"
call "%AMQ_HOME%\bin\service.bat" install %SERVICE_NAME% %RENAME_ARG%
exit /b %errorlevel%

rem Starts the service, then waits for the broker: procrun reports the service running as soon as
rem the JVM is up, while the broker takes a few seconds more and may still fail and stop the
rem service. The broker logs "Apache ActiveMQ <version> (<broker>, <id>) started" once its
rem connectors listen; this run's install has an empty log. Returns 0 once that line is there, 1 if
rem the service did not start or stopped, 3 if it still runs without it after START_TIMEOUT seconds.
rem procrun's //ES// result is not final: it gives up when the JVM takes over about 3 seconds to
rem load, which a slow or busy server can, while the service goes on starting.
:start_service
echo Starting service %SERVICE_NAME%...
"%PRUNSRV%" //ES//%SERVICE_NAME%
if errorlevel 1 echo The service is still starting; waiting for the broker.
set /a "WAIT_LEFT=START_TIMEOUT"
:start_service_wait
rem ping waits about 2 seconds; 'timeout' fails when the script's input is redirected.
ping -n 3 127.0.0.1 >nul
if exist "%BROKER_LOG%" findstr /r /c:"Apache ActiveMQ [0-9][0-9.]* (.*) started" "%BROKER_LOG%" >nul && exit /b 0
rem sc translates its labels, not its state names; STOPPED never appears for a running service.
sc query "%SERVICE_NAME%" | "%SystemRoot%\System32\find.exe" "STOPPED" >nul
if not errorlevel 1 exit /b 1
set /a "WAIT_LEFT-=2"
if %WAIT_LEFT% GTR 0 goto :start_service_wait
exit /b 3

rem Prints the error and rolls back what this run created: see :fail in deploy-common.bat. A second
rem call, unlike the others: a ^ or % in a path within the message is parsed once more.
:fail
call "%DEPLOY_LIB%" :fail %1
exit /b 1
