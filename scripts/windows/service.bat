@echo off
rem SPDX-License-Identifier: Apache-2.0
rem Copyright 2026 j4ckk0
rem ---------------------------------------------------------------------------
rem Installs or removes Keycloak as a Windows service run by Apache Commons Daemon procrun.
rem It takes the commands, arguments and environment variables of Apache Tomcat's bin\service.bat,
rem so that Keycloak is managed as Tomcat is; its code is this project's own.
rem
rem Usage, as Administrator: service.bat install|remove [service_name [--rename]] [--user username]
rem Environment: KEYCLOAK_HOME, JRE_HOME or JAVA_HOME, SERVICE_STARTUP_MODE, JvmMs, JvmMx.
rem Details: run with no argument. Documentation: https://github.com/j4ckk0/windows-service-scripts-for-keycloak
rem
rem Lives in Keycloak's bin\, next to keycloak.exe and keycloakw.exe: procrun's prunsrv.exe and
rem prunmgr.exe, renamed. The service runs as NT AUTHORITY\LocalService, procrun's default
rem account, which must be able to write in Keycloak's data\ folder.
rem ---------------------------------------------------------------------------
setlocal EnableExtensions DisableDelayedExpansion

rem Read before the argument loop: shift moves %0 too.
set "SELF=%~f0"
set "SCRIPT_DIR=%~dp0"
set "DEFAULT_SERVICE_NAME=Keycloak"
set "SERVICE_NAME=%DEFAULT_SERVICE_NAME%"
set "RENAME="
set "RUN_AS="
set "MIN_JAVA_VERSION=21"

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
call :check_service_name || exit /b 1
if defined RUN_AS goto :run_as_user
if /i "%SERVICE_CMD%"=="install" goto :find_home
if /i "%SERVICE_CMD%"=="remove" goto :find_home
if /i "%SERVICE_CMD%"=="uninstall" set "SERVICE_CMD=remove" & goto :find_home
echo Unknown command: %SERVICE_CMD% 1>&2
goto :usage

rem --- Keycloak and procrun -------------------------------------------------------
:find_home
if defined KEYCLOAK_HOME goto :home_found
for %%d in ("%SCRIPT_DIR%..") do set "KEYCLOAK_HOME=%%~fd"
:home_found
set "KEYCLOAK_HOME=%KEYCLOAK_HOME:"=%"
if "%KEYCLOAK_HOME:~-1%"=="\" set "KEYCLOAK_HOME=%KEYCLOAK_HOME:~0,-1%"
if not exist "%KEYCLOAK_HOME%\bin\kc.bat" call :fail "No Keycloak in %KEYCLOAK_HOME%: set KEYCLOAK_HOME, or keep this script in Keycloak's bin folder." & exit /b 1

rem The executables are either still under their default names, or named after the service by
rem an earlier 'install --rename'.
set "EXECUTABLE=%KEYCLOAK_HOME%\bin\%DEFAULT_SERVICE_NAME%.exe"
set "MANAGER=%KEYCLOAK_HOME%\bin\%DEFAULT_SERVICE_NAME%w.exe"
if exist "%EXECUTABLE%" goto :executable_found
set "EXECUTABLE=%KEYCLOAK_HOME%\bin\%SERVICE_NAME%.exe"
set "MANAGER=%KEYCLOAK_HOME%\bin\%SERVICE_NAME%w.exe"
if exist "%EXECUTABLE%" goto :executable_found
call :fail "Neither keycloak.exe nor %SERVICE_NAME%.exe is in %KEYCLOAK_HOME%\bin: copy procrun's prunsrv.exe there as keycloak.exe, and prunmgr.exe as keycloakw.exe." & exit /b 1
:executable_found

rem fltmc needs an elevated prompt, and unlike 'net session' works without the Server service.
fltmc >nul 2>&1
if errorlevel 1 call :fail "Run this script from a command prompt opened as Administrator, or with --user." & exit /b 1

if "%SERVICE_CMD%"=="remove" goto :remove

rem --- install --------------------------------------------------------------------
:install
echo Installing the service %SERVICE_NAME%...
call :find_java || exit /b 1
echo   KEYCLOAK_HOME: %KEYCLOAK_HOME%
echo   Java:          %JAVA_VERSION% in %SERVICE_JAVA_HOME%

if not defined SERVICE_STARTUP_MODE set "SERVICE_STARTUP_MODE=manual"
set "STARTUP_VALID="
for %%m in (auto delayed manual) do if /i "%SERVICE_STARTUP_MODE%"=="%%m" set "STARTUP_VALID=1"
if not defined STARTUP_VALID call :fail "SERVICE_STARTUP_MODE must be auto, delayed or manual, not %SERVICE_STARTUP_MODE%." & exit /b 1
if not defined JvmMs set "JvmMs=64"
if not defined JvmMx set "JvmMx=512"
call :is_size "%JvmMs%" || (call :fail "JvmMs must be a size in MB, from 1 to 999999, not %JvmMs%." & exit /b 1)
call :is_size "%JvmMx%" || (call :fail "JvmMx must be a size in MB, from 1 to 999999, not %JvmMx%." & exit /b 1)
if %JvmMs% GTR %JvmMx% call :fail "JvmMs, %JvmMs% MB, is larger than JvmMx, %JvmMx% MB." & exit /b 1

sc query "%SERVICE_NAME%" >nul 2>&1
if not errorlevel 1 call :fail "A service named %SERVICE_NAME% already exists: remove it first, with service.bat remove %SERVICE_NAME%" & exit /b 1

call :rename_executables || exit /b 1

rem The service runs 'start --optimized': it does not rebuild Keycloak when build options change,
rem as kc.bat start does, since kc.bat then relaunches Java itself, which a service cannot do.
echo Building Keycloak (kc.bat build)...
call :build_keycloak
if errorlevel 1 call :fail "kc.bat build failed." & exit /b 1

if not exist "%KEYCLOAK_HOME%\data\log" mkdir "%KEYCLOAK_HOME%\data\log"
set "KEYCLOAK_HOME_SLASHES=%KEYCLOAK_HOME:\=/%"

rem The JVM runs inside procrun (StartMode jvm), with the options kc.bat 26.8.2 passes to java:
rem compare them with bin\kc.bat for another Keycloak version. To stop, procrun calls
rem System.exit(0) (StopClass java.lang.System), which runs Keycloak's shutdown hooks: a clean
rem shutdown, as with Ctrl+C. No --ServiceUser: procrun's default, NT AUTHORITY\LocalService.
"%EXECUTABLE%" //IS//%SERVICE_NAME% ^
  --DisplayName "Keycloak %SERVICE_NAME%" ^
  --Description "Keycloak identity and access management server, run by Apache Commons Daemon procrun - https://www.keycloak.org/" ^
  --Install "%EXECUTABLE%" ^
  --Startup %SERVICE_STARTUP_MODE% ^
  --LogPath "%KEYCLOAK_HOME%\data\log" ^
  --LogPrefix procrun ^
  --LogLevel Info ^
  --StdOutput auto ^
  --StdError auto ^
  --StartPath "%KEYCLOAK_HOME%" ^
  --JavaHome "%SERVICE_JAVA_HOME%" ^
  --Jvm "%SERVICE_JAVA_HOME%\bin\server\jvm.dll" ^
  --Classpath "%KEYCLOAK_HOME%\lib\quarkus-run.jar" ^
  --StartMode jvm ^
  --StartClass io.quarkus.bootstrap.runner.QuarkusEntryPoint ^
  --StartMethod main ^
  --StartParams "start;--optimized" ^
  --StopMode jvm ^
  --StopClass java.lang.System ^
  --StopParams 0 ^
  --StopTimeout 60 ^
  --JvmMs %JvmMs% ^
  --JvmMx %JvmMx% ^
  --JvmOptions "-Djava.util.concurrent.ForkJoinPool.common.threadFactory=io.quarkus.bootstrap.forkjoin.QuarkusForkJoinWorkerThreadFactory" ^
  ++JvmOptions "-XX:MetaspaceSize=96M" ^
  ++JvmOptions "-XX:MaxMetaspaceSize=256m" ^
  ++JvmOptions "-Dfile.encoding=UTF-8" ^
  ++JvmOptions "-Dsun.stdout.encoding=UTF-8" ^
  ++JvmOptions "-Dsun.err.encoding=UTF-8" ^
  ++JvmOptions "-Dstdout.encoding=UTF-8" ^
  ++JvmOptions "-Dstderr.encoding=UTF-8" ^
  ++JvmOptions "-XX:+ExitOnOutOfMemoryError" ^
  ++JvmOptions "-XX:+UseG1GC" ^
  ++JvmOptions "-XX:FlightRecorderOptions=stackdepth=512" ^
  ++JvmOptions "-Djdk.tls.rejectClientInitiatedRenegotiation=true" ^
  ++JvmOptions "-Duser.language=en" ^
  ++JvmOptions "-Duser.country=US" ^
  ++JvmOptions "-Dprogram.name=kc.bat" ^
  ++JvmOptions "-Dkc.home.dir=%KEYCLOAK_HOME_SLASHES%" ^
  ++JvmOptions "-Djboss.server.config.dir=%KEYCLOAK_HOME%\conf" ^
  ++JvmOptions "-Dkeycloak.theme.dir=%KEYCLOAK_HOME%\themes" ^
  ++JvmOptions "-Djava.util.logging.manager=org.jboss.logmanager.LogManager" ^
  ++JvmOptions "-Dquarkus-log-max-startup-records=10000" ^
  ++JvmOptions "-Dpicocli.disable.closures=true" ^
  ++JvmOptions "-Dkc.config.built=true" ^
  --JvmOptions9 "--add-opens=java.base/java.util=ALL-UNNAMED" ^
  ++JvmOptions9 "--add-opens=java.base/java.util.concurrent=ALL-UNNAMED" ^
  ++JvmOptions9 "--add-opens=java.base/java.security=ALL-UNNAMED" ^
  ++JvmOptions9 "--add-opens=java.base/java.lang=ALL-UNNAMED" ^
  ++JvmOptions9 "--enable-native-access=ALL-UNNAMED"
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
"%EXECUTABLE%" //DS//%SERVICE_NAME% --LogPath "%KEYCLOAK_HOME%\data\log"
if errorlevel 1 call :fail "Procrun could not remove the service %SERVICE_NAME%." & exit /b 1
call :restore_executables || exit /b 1
echo Service %SERVICE_NAME% removed. Keycloak's files are still in %KEYCLOAK_HOME%
exit /b 0


rem --- Subroutines ----------------------------------------------------------------

:usage
echo Installs or removes Keycloak as a Windows service run by Apache Commons Daemon procrun.
echo.
echo Usage, as Administrator:
echo   service.bat install^|remove [service_name [--rename]] [--user username]
echo.
echo   install       builds Keycloak and installs the service; does not start it
echo   remove        stops and removes the service
echo   service_name  service name, without spaces (default: %DEFAULT_SERVICE_NAME%)
echo   --rename      names bin\keycloak.exe and bin\keycloakw.exe after the service
echo   --user NAME   runs this script as that Windows user; with UAC, an account whose token
echo                 is not filtered, such as the built-in Administrator
echo.
echo Environment: KEYCLOAK_HOME, JRE_HOME or JAVA_HOME (Java %MIN_JAVA_VERSION%+, 64-bit),
echo SERVICE_STARTUP_MODE (manual, auto or delayed; default manual), JvmMs and JvmMx (MB).
exit /b 1

rem Sets SERVICE_JAVA_HOME to JRE_HOME, else JAVA_HOME, and JAVA_VERSION; checks that it is a
rem 64-bit Java 21 or later, from its release file, with the server jvm.dll procrun loads.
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
if %JAVA_MAJOR% LSS %MIN_JAVA_VERSION% call :fail "Java %JAVA_VERSION% found in %SERVICE_JAVA_HOME%; Keycloak needs Java %MIN_JAVA_VERSION% or later." & exit /b 1
rem Procrun loads jvm.dll into its own process: both must be built for this processor.
set "EXPECTED_ARCH=x86_64"
if /i "%PROCESSOR_ARCHITECTURE%"=="ARM64" set "EXPECTED_ARCH=aarch64"
if /i "%JAVA_OS_ARCH%"=="amd64" set "JAVA_OS_ARCH=x86_64"
if /i "%JAVA_OS_ARCH%"=="arm64" set "JAVA_OS_ARCH=aarch64"
if not defined JAVA_OS_ARCH set "JAVA_OS_ARCH=%EXPECTED_ARCH%"
if /i not "%JAVA_OS_ARCH%"=="%EXPECTED_ARCH%" call :fail "The Java in %SERVICE_JAVA_HOME% is %JAVA_OS_ARCH%; this Windows needs a %EXPECTED_ARCH% Java." & exit /b 1
exit /b 0

rem With --rename and a service name other than the default, renames keycloak.exe and
rem keycloakw.exe after the service. Nothing to do if an earlier install already did.
:rename_executables
if not defined RENAME exit /b 0
if /i "%SERVICE_NAME%"=="%DEFAULT_SERVICE_NAME%" exit /b 0
if not exist "%KEYCLOAK_HOME%\bin\%DEFAULT_SERVICE_NAME%.exe" exit /b 0
if exist "%KEYCLOAK_HOME%\bin\%SERVICE_NAME%.exe" call :fail "%SERVICE_NAME%.exe already exists in %KEYCLOAK_HOME%\bin: nothing renamed." & exit /b 1
if exist "%KEYCLOAK_HOME%\bin\%SERVICE_NAME%w.exe" call :fail "%SERVICE_NAME%w.exe already exists in %KEYCLOAK_HOME%\bin: nothing renamed." & exit /b 1
rename "%KEYCLOAK_HOME%\bin\%DEFAULT_SERVICE_NAME%.exe" "%SERVICE_NAME%.exe" || (call :fail "Cannot rename keycloak.exe to %SERVICE_NAME%.exe" & exit /b 1)
if not exist "%KEYCLOAK_HOME%\bin\%DEFAULT_SERVICE_NAME%w.exe" goto :renamed
rename "%KEYCLOAK_HOME%\bin\%DEFAULT_SERVICE_NAME%w.exe" "%SERVICE_NAME%w.exe" || (rename "%KEYCLOAK_HOME%\bin\%SERVICE_NAME%.exe" "%DEFAULT_SERVICE_NAME%.exe" & call :fail "Cannot rename keycloakw.exe to %SERVICE_NAME%w.exe" & exit /b 1)
:renamed
set "EXECUTABLE=%KEYCLOAK_HOME%\bin\%SERVICE_NAME%.exe"
set "MANAGER=%KEYCLOAK_HOME%\bin\%SERVICE_NAME%w.exe"
echo   Executables renamed: %SERVICE_NAME%.exe, %SERVICE_NAME%w.exe
exit /b 0

rem After a remove, gives back their default names to executables named after the service.
:restore_executables
if /i "%SERVICE_NAME%"=="%DEFAULT_SERVICE_NAME%" exit /b 0
if not exist "%KEYCLOAK_HOME%\bin\%SERVICE_NAME%.exe" exit /b 0
if exist "%KEYCLOAK_HOME%\bin\%DEFAULT_SERVICE_NAME%.exe" exit /b 0
rename "%KEYCLOAK_HOME%\bin\%SERVICE_NAME%.exe" "%DEFAULT_SERVICE_NAME%.exe" || (call :fail "Cannot rename %SERVICE_NAME%.exe back to keycloak.exe" & exit /b 1)
if exist "%KEYCLOAK_HOME%\bin\%SERVICE_NAME%w.exe" rename "%KEYCLOAK_HOME%\bin\%SERVICE_NAME%w.exe" "%DEFAULT_SERVICE_NAME%w.exe"
exit /b 0

rem Runs 'kc.bat build' with every KC_ variable cleared: Keycloak reads them as options, and the
rem service, which does not see this prompt's variables, must run on the options built from
rem keycloak.conf alone. kc.bat uses JAVA_HOME: it gets the service's Java.
:build_keycloak
setlocal
for /f "delims==" %%v in ('set KC_ 2^>nul') do set "%%v="
set "JAVA_HOME=%SERVICE_JAVA_HOME%"
call "%KEYCLOAK_HOME%\bin\kc.bat" build
exit /b %errorlevel%

rem Service names become file names, bin\<name>.exe, and unquoted arguments: letters, digits, dots,
rem dashes and underscores only, and not the name of a bin\ script that the .exe would shadow.
:check_service_name
set SERVICE_NAME | findstr /r /x /c:"SERVICE_NAME=[A-Za-z0-9_.-][A-Za-z0-9_.-]*" >nul
if errorlevel 1 call :fail "The service name may hold letters, digits, dots, dashes and underscores only." & exit /b 1
for %%n in (kc kcadm kcreg service) do if /i "%SERVICE_NAME%"=="%%n" call :fail "The service name %SERVICE_NAME% would shadow bin\%%n.bat: choose another." & exit /b 1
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
