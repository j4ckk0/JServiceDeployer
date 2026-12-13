@echo off
rem SPDX-License-Identifier: Apache-2.0
rem Copyright 2026 j4ckk0
rem ---------------------------------------------------------------------------
rem Installs or removes an ApacheDS instance as a Windows service run by Apache Commons Daemon
rem procrun. It takes the commands, arguments and environment variables of Apache Tomcat's
rem bin\service.bat, so that ApacheDS is managed as Tomcat is; its code is this project's own.
rem
rem Usage, as Administrator: service.bat install|remove [service_name [--rename]] [--user username]
rem Environment: APACHEDS_HOME, APACHEDS_INSTANCE, JRE_HOME or JAVA_HOME, SERVICE_STARTUP_MODE,
rem JvmMs, JvmMx. Details: run with no argument. Documentation:
rem https://github.com/j4ckk0/windows-service-scripts
rem
rem Lives in ApacheDS's bin\, next to apacheds-default.exe and apacheds-defaultw.exe: procrun's
rem prunsrv.exe and prunmgr.exe, renamed. The service runs as NT AUTHORITY\LocalService, procrun's
rem default account, which must be able to write in the instance folder.
rem
rem The service's system properties come from ApacheDS 2.0.0.AM27's bin\apacheds.bat and its
rem installer's conf\wrapper.conf (Apache License 2.0), whose NOTICE reads:
rem   Apache Directory Server
rem   Copyright 2003-2019 The Apache Software Foundation
rem   This product includes software developed at
rem   The Apache Software Foundation (http://www.apache.org/).
rem ---------------------------------------------------------------------------
setlocal EnableExtensions DisableDelayedExpansion

rem Read before the argument loop: shift moves %0 too.
set "SELF=%~f0"
set "SCRIPT_DIR=%~dp0"
rem The official installer's service name. Not "apacheds": bin\apacheds.exe would shadow
rem bin\apacheds.bat.
set "DEFAULT_SERVICE_NAME=apacheds-default"
set "SERVICE_NAME=%DEFAULT_SERVICE_NAME%"
set "RENAME="
set "RUN_AS="
set "MIN_JAVA_VERSION=11"
set "MAIN_CLASS=org.apache.directory.server.UberjarMain"

rem --- Arguments -----------------------------------------------------------------
if "%~1"=="" goto :usage
set "SERVICE_CMD=%~1"
shift
:parse_args
if "%~1"=="" goto :args_parsed
if /i "%~1"=="--user" if "%~2"=="" goto :usage
if /i "%~1"=="/user" if "%~2"=="" goto :usage
if /i "%~1"=="--user" set "RUN_AS=%~2" & shift & shift & goto :parse_args
if /i "%~1"=="/user" set "RUN_AS=%~2" & shift & shift & goto :parse_args
if /i "%~1"=="--rename" set "RENAME=1" & shift & goto :parse_args
set "SERVICE_NAME=%~1"
shift
goto :parse_args

rem Starts this script again as user RUN_AS, in a new window: runas asks for that user's password.
rem Unlike Tomcat's, without /savecred, which would let any later runas use the saved password.
rem runas never elevates: with UAC, only an account whose token is not filtered gets admin rights.
:run_as_user
set "RENAME_ARG="
if defined RENAME set "RENAME_ARG= --rename"
runas /env /user:%RUN_AS% "%ComSpec% /K \"\"%SELF%\" %SERVICE_CMD% %SERVICE_NAME%%RENAME_ARG%\""
exit /b %errorlevel%

:args_parsed
call :check_name SERVICE_NAME "The service name" || exit /b 1
for %%n in (apacheds cpappend service) do if /i "%SERVICE_NAME%"=="%%n" call :fail "The service name %SERVICE_NAME% would shadow bin\%%n.bat: choose another." & exit /b 1
if defined RUN_AS goto :run_as_user
if /i "%SERVICE_CMD%"=="install" goto :find_home
if /i "%SERVICE_CMD%"=="remove" goto :find_home
if /i "%SERVICE_CMD%"=="uninstall" set "SERVICE_CMD=remove" & goto :find_home
echo Unknown command: %SERVICE_CMD% 1>&2
goto :usage

rem --- ApacheDS and procrun -------------------------------------------------------
:find_home
if defined APACHEDS_HOME goto :home_found
for %%d in ("%SCRIPT_DIR%..") do set "APACHEDS_HOME=%%~fd"
:home_found
set "APACHEDS_HOME=%APACHEDS_HOME:"=%"
if "%APACHEDS_HOME:~-1%"=="\" set "APACHEDS_HOME=%APACHEDS_HOME:~0,-1%"
if not exist "%APACHEDS_HOME%\bin\apacheds.bat" call :fail "No ApacheDS in %APACHEDS_HOME%: set APACHEDS_HOME, or keep this script in ApacheDS's bin folder." & exit /b 1
rem Procrun splits its parameter lists, class path included, on both characters.
call :check_path "%APACHEDS_HOME%" || exit /b 1
if not defined APACHEDS_INSTANCE set "APACHEDS_INSTANCE=default"
call :check_name APACHEDS_INSTANCE "APACHEDS_INSTANCE" || exit /b 1
set "INSTANCE_DIR=%APACHEDS_HOME%\instances\%APACHEDS_INSTANCE%"

rem The executables are either still under their default names, or named after the service by
rem an earlier 'install --rename'.
set "EXECUTABLE=%APACHEDS_HOME%\bin\%DEFAULT_SERVICE_NAME%.exe"
set "MANAGER=%APACHEDS_HOME%\bin\%DEFAULT_SERVICE_NAME%w.exe"
if exist "%EXECUTABLE%" goto :executable_found
set "EXECUTABLE=%APACHEDS_HOME%\bin\%SERVICE_NAME%.exe"
set "MANAGER=%APACHEDS_HOME%\bin\%SERVICE_NAME%w.exe"
if exist "%EXECUTABLE%" goto :executable_found
call :fail "Neither %DEFAULT_SERVICE_NAME%.exe nor %SERVICE_NAME%.exe is in %APACHEDS_HOME%\bin: copy procrun's prunsrv.exe there as %DEFAULT_SERVICE_NAME%.exe, and prunmgr.exe as %DEFAULT_SERVICE_NAME%w.exe." & exit /b 1
:executable_found

rem fltmc needs an elevated prompt, and unlike 'net session' works without the Server service.
fltmc >nul 2>&1
if errorlevel 1 call :fail "Run this script from a command prompt opened as Administrator, or with --user." & exit /b 1

if "%SERVICE_CMD%"=="remove" goto :remove

rem --- install --------------------------------------------------------------------
:install
echo Installing the service %SERVICE_NAME%...
if not exist "%INSTANCE_DIR%\conf\log4j.properties" call :fail "No instance %APACHEDS_INSTANCE% in %APACHEDS_HOME%\instances: no conf\log4j.properties there." & exit /b 1
rem The zip has one jar; its name gives a snapshot version, so it is looked up, not built.
set "SERVICE_JAR="
set "JAR_COUNT=0"
for %%j in ("%APACHEDS_HOME%\lib\apacheds-service-*.jar") do set "SERVICE_JAR=%%~fj" & set /a "JAR_COUNT+=1"
if not "%JAR_COUNT%"=="1" call :fail "%APACHEDS_HOME%\lib must hold exactly one apacheds-service-*.jar; it holds %JAR_COUNT%." & exit /b 1
call :find_java || exit /b 1
echo   APACHEDS_HOME: %APACHEDS_HOME%
echo   Instance:      %INSTANCE_DIR%
echo   Java:          %JAVA_VERSION% in %SERVICE_JAVA_HOME%

if not defined SERVICE_STARTUP_MODE set "SERVICE_STARTUP_MODE=manual"
set "STARTUP_VALID="
for %%m in (auto delayed manual) do if /i "%SERVICE_STARTUP_MODE%"=="%%m" set "STARTUP_VALID=1"
if not defined STARTUP_VALID call :fail "SERVICE_STARTUP_MODE must be auto, delayed or manual, not %SERVICE_STARTUP_MODE%." & exit /b 1
rem No heap size by default, as with ApacheDS's own launchers: the JVM's defaults.
set "HEAP_ARGS="
if defined JvmMs call :is_size "%JvmMs%" || (call :fail "JvmMs must be a size in MB, from 1 to 999999, not %JvmMs%." & exit /b 1)
if defined JvmMx call :is_size "%JvmMx%" || (call :fail "JvmMx must be a size in MB, from 1 to 999999, not %JvmMx%." & exit /b 1)
rem Compared only when both are set: cmd expands the whole line first, and an empty side breaks it.
if not defined JvmMs goto :heap_checked
if not defined JvmMx goto :heap_checked
if %JvmMs% GTR %JvmMx% call :fail "JvmMs, %JvmMs% MB, is larger than JvmMx, %JvmMx% MB." & exit /b 1
:heap_checked
if defined JvmMs set "HEAP_ARGS=--JvmMs %JvmMs%"
if defined JvmMx set "HEAP_ARGS=%HEAP_ARGS% --JvmMx %JvmMx%"

sc query "%SERVICE_NAME%" >nul 2>&1
if not errorlevel 1 call :fail "A service named %SERVICE_NAME% already exists: remove it first, with service.bat remove %SERVICE_NAME%" & exit /b 1

call :rename_executables || exit /b 1

for %%d in (log run tmp) do if not exist "%INSTANCE_DIR%\%%d" mkdir "%INSTANCE_DIR%\%%d"
set "INSTANCE_DIR_SLASHES=%INSTANCE_DIR:\=/%"

rem The JVM runs inside procrun (StartMode jvm), with the system properties of ApacheDS's
rem bin\apacheds.bat and of its installer's wrapper.conf, as absolute paths: a service has no
rem useful current folder. UberjarMain start returns once ApacheDS listens; UberjarMain stop
rem sends the instance's shutdown password to its local shutdown port, and the JVM ends when
rem ApacheDS has stopped. Not System.exit: ApacheDS has no shutdown hook, and would not flush.
rem Procrun logs a warning at each start, as the start method returns: expected. StopTimeout must
rem stay above 0: only then does procrun keep waiting for the stop method.
rem No --ServiceUser: procrun's default, NT AUTHORITY\LocalService.
"%EXECUTABLE%" //IS//%SERVICE_NAME% ^
  --DisplayName "ApacheDS %SERVICE_NAME%" ^
  --Description "Apache Directory Server instance %APACHEDS_INSTANCE%, run by Apache Commons Daemon procrun - https://directory.apache.org/apacheds/" ^
  --Install "%EXECUTABLE%" ^
  --Startup %SERVICE_STARTUP_MODE% ^
  --LogPath "%INSTANCE_DIR%\log" ^
  --LogPrefix procrun ^
  --LogLevel Info ^
  --StdOutput auto ^
  --StdError auto ^
  --StartPath "%APACHEDS_HOME%" ^
  --JavaHome "%SERVICE_JAVA_HOME%" ^
  --Jvm "%SERVICE_JAVA_HOME%\bin\server\jvm.dll" ^
  --Classpath "%SERVICE_JAR%" ^
  --StartMode jvm ^
  --StartClass %MAIN_CLASS% ^
  --StartMethod main ^
  --StartParams "%INSTANCE_DIR%;start" ^
  --StopMode jvm ^
  --StopClass %MAIN_CLASS% ^
  --StopMethod main ^
  --StopParams "%INSTANCE_DIR%;stop" ^
  --StopTimeout 60 ^
  %HEAP_ARGS% ^
  --JvmOptions "-Dapacheds.controls=" ^
  ++JvmOptions "-Dapacheds.extendedOperations=" ^
  ++JvmOptions "-Dlog4j.configuration=file:///%INSTANCE_DIR_SLASHES%/conf/log4j.properties" ^
  ++JvmOptions "-Dapacheds.log.dir=%INSTANCE_DIR%\log" ^
  ++JvmOptions "-Djava.io.tmpdir=%INSTANCE_DIR%\tmp"
if errorlevel 1 call :fail "Procrun could not install the service %SERVICE_NAME%." & exit /b 1
echo Service %SERVICE_NAME% installed, startup %SERVICE_STARTUP_MODE%. Start it with: sc start %SERVICE_NAME%
exit /b 0

rem --- remove ---------------------------------------------------------------------
:remove
sc query "%SERVICE_NAME%" >nul 2>&1
if errorlevel 1 call :fail "There is no service named %SERVICE_NAME%." & exit /b 1
echo Removing the service %SERVICE_NAME%...
rem Stopped first: deleting a running service only marks it for deletion, until it stops.
rem procrun's stop also succeeds on a service that is already stopped.
"%EXECUTABLE%" //SS//%SERVICE_NAME%
if errorlevel 1 call :fail "Procrun could not stop the service %SERVICE_NAME%." & exit /b 1
"%EXECUTABLE%" //DS//%SERVICE_NAME% --LogPath "%INSTANCE_DIR%\log"
if errorlevel 1 call :fail "Procrun could not remove the service %SERVICE_NAME%." & exit /b 1
call :restore_executables || exit /b 1
echo Service %SERVICE_NAME% removed. ApacheDS's files and data are still in %APACHEDS_HOME%
exit /b 0


rem --- Subroutines ----------------------------------------------------------------

:usage
echo Installs or removes an ApacheDS instance as a Windows service run by Apache Commons Daemon procrun.
echo.
echo Usage, as Administrator:
echo   service.bat install^|remove [service_name [--rename]] [--user username]
echo.
echo   install       installs the service; does not start it
echo   remove        stops and removes the service
echo   service_name  service name, without spaces (default: %DEFAULT_SERVICE_NAME%)
echo   --rename      names bin\%DEFAULT_SERVICE_NAME%.exe and bin\%DEFAULT_SERVICE_NAME%w.exe after the service
echo   --user NAME   runs this script as that Windows user; with UAC, an account whose token
echo                 is not filtered, such as the built-in Administrator
echo.
echo Environment: APACHEDS_HOME, APACHEDS_INSTANCE (a folder of instances\; default: default),
echo JRE_HOME or JAVA_HOME (Java %MIN_JAVA_VERSION%+, 64-bit), SERVICE_STARTUP_MODE (manual, auto or
echo delayed; default manual), JvmMs and JvmMx (MB; default: the JVM's).
exit /b 1

rem Sets SERVICE_JAVA_HOME to JRE_HOME, else JAVA_HOME, and JAVA_VERSION; checks that it is a
rem 64-bit Java 11 or later, from its release file, with the server jvm.dll procrun loads.
:find_java
set "SERVICE_JAVA_HOME=%JRE_HOME%"
if not defined SERVICE_JAVA_HOME set "SERVICE_JAVA_HOME=%JAVA_HOME%"
if not defined SERVICE_JAVA_HOME call :fail "Neither JRE_HOME nor JAVA_HOME is set: set one to a 64-bit Java %MIN_JAVA_VERSION% or later." & exit /b 1
set "SERVICE_JAVA_HOME=%SERVICE_JAVA_HOME:"=%"
if "%SERVICE_JAVA_HOME:~-1%"=="\" set "SERVICE_JAVA_HOME=%SERVICE_JAVA_HOME:~0,-1%"
if not exist "%SERVICE_JAVA_HOME%\bin\server\jvm.dll" call :fail "No %SERVICE_JAVA_HOME%\bin\server\jvm.dll: JRE_HOME or JAVA_HOME must be a Java %MIN_JAVA_VERSION%+ JDK or JRE." & exit /b 1
if not exist "%SERVICE_JAVA_HOME%\release" call :fail "No %SERVICE_JAVA_HOME%\release file: cannot tell the Java version." & exit /b 1
set "JAVA_VERSION="
set "JAVA_MAJOR="
set "JAVA_OS_ARCH="
for /f "tokens=1,* delims==" %%k in ('findstr /b /c:"JAVA_VERSION=" /c:"OS_ARCH=" "%SERVICE_JAVA_HOME%\release"') do (
    if "%%k"=="JAVA_VERSION" set "JAVA_VERSION=%%~l"
    if "%%k"=="OS_ARCH" set "JAVA_OS_ARCH=%%~l"
)
for /f "tokens=1 delims=." %%m in ("%JAVA_VERSION%") do set "JAVA_MAJOR=%%m"
if not defined JAVA_MAJOR call :fail "Cannot read the Java version from %SERVICE_JAVA_HOME%\release" & exit /b 1
if %JAVA_MAJOR% LSS %MIN_JAVA_VERSION% call :fail "Java %JAVA_VERSION% found in %SERVICE_JAVA_HOME%; this service needs Java %MIN_JAVA_VERSION% or later." & exit /b 1
rem Procrun loads jvm.dll into its own process: both must be built for this processor.
set "EXPECTED_ARCH=x86_64"
if /i "%PROCESSOR_ARCHITECTURE%"=="ARM64" set "EXPECTED_ARCH=aarch64"
if /i "%JAVA_OS_ARCH%"=="amd64" set "JAVA_OS_ARCH=x86_64"
if /i "%JAVA_OS_ARCH%"=="arm64" set "JAVA_OS_ARCH=aarch64"
if not defined JAVA_OS_ARCH set "JAVA_OS_ARCH=%EXPECTED_ARCH%"
if /i not "%JAVA_OS_ARCH%"=="%EXPECTED_ARCH%" call :fail "The Java in %SERVICE_JAVA_HOME% is %JAVA_OS_ARCH%; this Windows needs a %EXPECTED_ARCH% Java." & exit /b 1
exit /b 0

rem With --rename and a service name other than the default, renames the executables after the
rem service. Nothing to do if an earlier install already did.
:rename_executables
if not defined RENAME exit /b 0
if /i "%SERVICE_NAME%"=="%DEFAULT_SERVICE_NAME%" exit /b 0
if not exist "%APACHEDS_HOME%\bin\%DEFAULT_SERVICE_NAME%.exe" exit /b 0
if exist "%APACHEDS_HOME%\bin\%SERVICE_NAME%.exe" call :fail "%SERVICE_NAME%.exe already exists in %APACHEDS_HOME%\bin: nothing renamed." & exit /b 1
if exist "%APACHEDS_HOME%\bin\%SERVICE_NAME%w.exe" call :fail "%SERVICE_NAME%w.exe already exists in %APACHEDS_HOME%\bin: nothing renamed." & exit /b 1
rename "%APACHEDS_HOME%\bin\%DEFAULT_SERVICE_NAME%.exe" "%SERVICE_NAME%.exe" || (call :fail "Cannot rename %DEFAULT_SERVICE_NAME%.exe to %SERVICE_NAME%.exe" & exit /b 1)
if not exist "%APACHEDS_HOME%\bin\%DEFAULT_SERVICE_NAME%w.exe" goto :renamed
rename "%APACHEDS_HOME%\bin\%DEFAULT_SERVICE_NAME%w.exe" "%SERVICE_NAME%w.exe" || (rename "%APACHEDS_HOME%\bin\%SERVICE_NAME%.exe" "%DEFAULT_SERVICE_NAME%.exe" & call :fail "Cannot rename %DEFAULT_SERVICE_NAME%w.exe to %SERVICE_NAME%w.exe" & exit /b 1)
:renamed
set "EXECUTABLE=%APACHEDS_HOME%\bin\%SERVICE_NAME%.exe"
set "MANAGER=%APACHEDS_HOME%\bin\%SERVICE_NAME%w.exe"
echo   Executables renamed: %SERVICE_NAME%.exe, %SERVICE_NAME%w.exe
exit /b 0

rem After a remove, gives back their default names to executables named after the service.
:restore_executables
if /i "%SERVICE_NAME%"=="%DEFAULT_SERVICE_NAME%" exit /b 0
if not exist "%APACHEDS_HOME%\bin\%SERVICE_NAME%.exe" exit /b 0
if exist "%APACHEDS_HOME%\bin\%DEFAULT_SERVICE_NAME%.exe" exit /b 0
rename "%APACHEDS_HOME%\bin\%SERVICE_NAME%.exe" "%DEFAULT_SERVICE_NAME%.exe" || (call :fail "Cannot rename %SERVICE_NAME%.exe back to %DEFAULT_SERVICE_NAME%.exe" & exit /b 1)
if exist "%APACHEDS_HOME%\bin\%SERVICE_NAME%w.exe" rename "%APACHEDS_HOME%\bin\%SERVICE_NAME%w.exe" "%DEFAULT_SERVICE_NAME%w.exe"
exit /b 0

rem Checks that variable %1 holds letters, digits, dots, dashes and underscores only: service and
rem instance names become file names and unquoted arguments. %2 names it in the message.
:check_name
set %~1 | findstr /r /x /c:"%~1=[A-Za-z0-9_.-][A-Za-z0-9_.-]*" >nul
if errorlevel 1 call :fail "%~2 may hold letters, digits, dots, dashes and underscores only." & exit /b 1
exit /b 0

rem Fails if path %1 holds ; or #, on which procrun splits StartParams, StopParams and JvmOptions.
:check_path
set "PATH_TO_CHECK=%~1"
set "PATH_CHECKED=%PATH_TO_CHECK:;=%"
set "PATH_CHECKED=%PATH_CHECKED:#=%"
if not "%PATH_CHECKED%"=="%PATH_TO_CHECK%" call :fail "%~1 holds a ; or a #, which procrun cannot pass on: install ApacheDS in another folder." & exit /b 1
exit /b 0

rem Returns 0 if %1 is a size in MB from 1 to 999999, else 1, silently.
:is_size
echo %~1| findstr /r /x "[1-9][0-9]*" >nul
if errorlevel 1 exit /b 1
set "SIZE_TO_CHECK=%~1"
if not "%SIZE_TO_CHECK:~6%"=="" exit /b 1
exit /b 0

rem Messages must not hold redirection or pipe characters, nor quotes: echo would parse them.
:fail
echo ERROR: %~1 1>&2
exit /b 1
