@echo off
rem SPDX-License-Identifier: Apache-2.0
rem Copyright 2026 j4ckk0
rem ---------------------------------------------------------------------------
rem Installs or removes an Apache ActiveMQ Classic broker as a Windows service run by Apache Commons
rem Daemon procrun. It takes the commands, arguments and environment variables of Apache Tomcat's
rem bin\service.bat, so that ActiveMQ is managed as Tomcat is; its code is this project's own.
rem
rem Usage, as Administrator: service.bat install|remove [service_name [--rename]] [--user username]
rem Environment: ACTIVEMQ_HOME, JRE_HOME or JAVA_HOME, SERVICE_STARTUP_MODE, JvmMs, JvmMx. Details:
rem run with no argument. Documentation: https://github.com/j4ckk0/windows-service-scripts
rem
rem Lives in ActiveMQ's bin\, next to activemq-broker.exe and activemq-brokerw.exe: procrun's
rem prunsrv.exe and prunmgr.exe, renamed. The service runs as NT AUTHORITY\LocalService, procrun's
rem default account, which must be able to write in data\.
rem
rem The service's Java options come from ActiveMQ Classic 6.4.0's bin\activemq.bat, bin\activemq
rem and bin\win64\wrapper.conf (Apache License 2.0), whose NOTICE reads:
rem   Apache ActiveMQ
rem   Copyright 2005-2026 The Apache Software Foundation
rem   This product includes software developed by
rem   The Apache Software Foundation (http://www.apache.org/).
rem ---------------------------------------------------------------------------
setlocal EnableExtensions DisableDelayedExpansion

rem Read before the argument loop: shift moves %0 too.
set "SELF=%~f0"
set "SCRIPT_DIR=%~dp0"
rem Not "ActiveMQ", the name bin\win64\InstallService.bat gives its own service: bin\activemq.exe
rem would shadow bin\activemq.bat.
set "DEFAULT_SERVICE_NAME=activemq-broker"
set "SERVICE_NAME=%DEFAULT_SERVICE_NAME%"
set "RENAME="
set "RUN_AS="
set "MIN_JAVA_VERSION=17"
set "MAIN_CLASS=org.apache.activemq.console.Main"
rem ActiveMQ's launchers give the broker 1 GB, -Xms1G -Xmx1G.
set "DEFAULT_HEAP_MB=1024"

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
for %%n in (activemq activemq-admin service) do if /i "%SERVICE_NAME%"=="%%n" call :fail "The service name %SERVICE_NAME% would shadow bin\%%n.bat: choose another." & exit /b 1
if defined RUN_AS goto :run_as_user
if /i "%SERVICE_CMD%"=="install" goto :find_home
if /i "%SERVICE_CMD%"=="remove" goto :find_home
if /i "%SERVICE_CMD%"=="uninstall" set "SERVICE_CMD=remove" & goto :find_home
echo Unknown command: %SERVICE_CMD% 1>&2
goto :usage

rem --- ActiveMQ and procrun -------------------------------------------------------
:find_home
if defined ACTIVEMQ_HOME goto :home_found
for %%d in ("%SCRIPT_DIR%..") do set "ACTIVEMQ_HOME=%%~fd"
:home_found
set "ACTIVEMQ_HOME=%ACTIVEMQ_HOME:"=%"
if "%ACTIVEMQ_HOME:~-1%"=="\" set "ACTIVEMQ_HOME=%ACTIVEMQ_HOME:~0,-1%"
if not exist "%ACTIVEMQ_HOME%\bin\activemq.jar" call :fail "No ActiveMQ in %ACTIVEMQ_HOME%: set ACTIVEMQ_HOME, or keep this script in ActiveMQ's bin folder." & exit /b 1
rem Procrun splits its parameter lists on both characters.
call :check_path "%ACTIVEMQ_HOME%" || exit /b 1
set "CONF_DIR=%ACTIVEMQ_HOME%\conf"
set "DATA_DIR=%ACTIVEMQ_HOME%\data"

rem The executables are either still under their default names, or named after the service by
rem an earlier 'install --rename'.
set "EXECUTABLE=%ACTIVEMQ_HOME%\bin\%DEFAULT_SERVICE_NAME%.exe"
set "MANAGER=%ACTIVEMQ_HOME%\bin\%DEFAULT_SERVICE_NAME%w.exe"
if exist "%EXECUTABLE%" goto :executable_found
set "EXECUTABLE=%ACTIVEMQ_HOME%\bin\%SERVICE_NAME%.exe"
set "MANAGER=%ACTIVEMQ_HOME%\bin\%SERVICE_NAME%w.exe"
if exist "%EXECUTABLE%" goto :executable_found
call :fail "Neither %DEFAULT_SERVICE_NAME%.exe nor %SERVICE_NAME%.exe is in %ACTIVEMQ_HOME%\bin: copy procrun's prunsrv.exe there as %DEFAULT_SERVICE_NAME%.exe, and prunmgr.exe as %DEFAULT_SERVICE_NAME%w.exe." & exit /b 1
:executable_found

rem fltmc needs an elevated prompt, and unlike 'net session' works without the Server service.
fltmc >nul 2>&1
if errorlevel 1 call :fail "Run this script from a command prompt opened as Administrator, or with --user." & exit /b 1

if "%SERVICE_CMD%"=="remove" goto :remove

rem --- install --------------------------------------------------------------------
:install
echo Installing the service %SERVICE_NAME%...
if not exist "%CONF_DIR%\activemq.xml" call :fail "No %CONF_DIR%\activemq.xml: the broker has no configuration." & exit /b 1
call :find_java || exit /b 1
echo   ACTIVEMQ_HOME: %ACTIVEMQ_HOME%
echo   Java:          %JAVA_VERSION% in %SERVICE_JAVA_HOME%

if not defined SERVICE_STARTUP_MODE set "SERVICE_STARTUP_MODE=manual"
set "STARTUP_VALID="
for %%m in (auto delayed manual) do if /i "%SERVICE_STARTUP_MODE%"=="%%m" set "STARTUP_VALID=1"
if not defined STARTUP_VALID call :fail "SERVICE_STARTUP_MODE must be auto, delayed or manual, not %SERVICE_STARTUP_MODE%." & exit /b 1
set "HEAP_MS=%JvmMs%"
set "HEAP_MX=%JvmMx%"
if not defined HEAP_MS set "HEAP_MS=%DEFAULT_HEAP_MB%"
if not defined HEAP_MX set "HEAP_MX=%DEFAULT_HEAP_MB%"
call :is_size "%HEAP_MS%" || (call :fail "JvmMs must be a size in MB, from 1 to 999999, not %HEAP_MS%." & exit /b 1)
call :is_size "%HEAP_MX%" || (call :fail "JvmMx must be a size in MB, from 1 to 999999, not %HEAP_MX%." & exit /b 1)
rem One size given, across the other's default: the other follows it, as no other was asked.
if not defined JvmMx if %HEAP_MS% GTR %HEAP_MX% set "HEAP_MX=%HEAP_MS%"
if not defined JvmMs if %HEAP_MX% LSS %HEAP_MS% set "HEAP_MS=%HEAP_MX%"
if %HEAP_MS% GTR %HEAP_MX% call :fail "JvmMs, %HEAP_MS% MB, is larger than JvmMx, %HEAP_MX% MB." & exit /b 1

sc query "%SERVICE_NAME%" >nul 2>&1
if not errorlevel 1 call :fail "A service named %SERVICE_NAME% already exists: remove it first, with service.bat remove %SERVICE_NAME%" & exit /b 1

call :rename_executables || exit /b 1

if not exist "%DATA_DIR%\tmp" mkdir "%DATA_DIR%\tmp"
rem A file: URL with doubled backslashes, as bin\activemq.bat gives it.
set "JOLOKIA_CONF=file:%CONF_DIR%\jolokia-access.xml"
set "JOLOKIA_CONF=%JOLOKIA_CONF:\=\\%"

rem The JVM runs inside procrun (StartMode jvm), with the options of ActiveMQ 6.4.0's launchers:
rem bin\activemq.bat's system properties, as absolute paths, as a service has no useful current
rem folder; the module options and -XX:+ExitOnOutOfMemoryError of bin\activemq, which
rem bin\activemq.bat lacks. Compare them with those files for another ActiveMQ version. Main start
rem returns only when the broker has stopped; to stop, procrun calls System.exit(0) (StopClass
rem java.lang.System), which runs the shutdown hook Main start set: the broker closes its
rem connectors and its KahaDB store, as with Ctrl+C. activemq.classpath has one folder: procrun
rem would split a list. No --ServiceUser: procrun's default, NT AUTHORITY\LocalService.
"%EXECUTABLE%" //IS//%SERVICE_NAME% ^
  --DisplayName "ActiveMQ %SERVICE_NAME%" ^
  --Description "Apache ActiveMQ Classic message broker, run by Apache Commons Daemon procrun - https://activemq.apache.org/components/classic/" ^
  --Install "%EXECUTABLE%" ^
  --Startup %SERVICE_STARTUP_MODE% ^
  --LogPath "%DATA_DIR%" ^
  --LogPrefix procrun ^
  --LogLevel Info ^
  --StdOutput auto ^
  --StdError auto ^
  --StartPath "%ACTIVEMQ_HOME%" ^
  --JavaHome "%SERVICE_JAVA_HOME%" ^
  --Jvm "%SERVICE_JAVA_HOME%\bin\server\jvm.dll" ^
  --Classpath "%ACTIVEMQ_HOME%\bin\activemq.jar" ^
  --StartMode jvm ^
  --StartClass %MAIN_CLASS% ^
  --StartMethod main ^
  --StartParams start ^
  --StopMode jvm ^
  --StopClass java.lang.System ^
  --StopParams 0 ^
  --StopTimeout 60 ^
  --JvmMs %HEAP_MS% ^
  --JvmMx %HEAP_MX% ^
  --JvmOptions "-XX:+ExitOnOutOfMemoryError" ^
  ++JvmOptions "-Dcom.sun.management.jmxremote" ^
  ++JvmOptions "-Djava.util.logging.config.file=%CONF_DIR%\logging.properties" ^
  ++JvmOptions "-Djava.security.auth.login.config=%CONF_DIR%\login.config" ^
  ++JvmOptions "-Dactivemq.classpath=%CONF_DIR%" ^
  ++JvmOptions "-Dactivemq.home=%ACTIVEMQ_HOME%" ^
  ++JvmOptions "-Dactivemq.base=%ACTIVEMQ_HOME%" ^
  ++JvmOptions "-Dactivemq.conf=%CONF_DIR%" ^
  ++JvmOptions "-Dactivemq.data=%DATA_DIR%" ^
  ++JvmOptions "-Djolokia.conf=%JOLOKIA_CONF%" ^
  ++JvmOptions "-Djava.io.tmpdir=%DATA_DIR%\tmp" ^
  --JvmOptions9 "--add-reads=java.xml=java.logging" ^
  ++JvmOptions9 "--add-opens=java.base/java.security=ALL-UNNAMED" ^
  ++JvmOptions9 "--add-opens=java.base/java.net=ALL-UNNAMED" ^
  ++JvmOptions9 "--add-opens=java.base/java.lang=ALL-UNNAMED" ^
  ++JvmOptions9 "--add-opens=java.base/java.util=ALL-UNNAMED" ^
  ++JvmOptions9 "--add-opens=java.naming/javax.naming.spi=ALL-UNNAMED" ^
  ++JvmOptions9 "--add-opens=java.rmi/sun.rmi.transport.tcp=ALL-UNNAMED" ^
  ++JvmOptions9 "--add-opens=java.base/java.util.concurrent=ALL-UNNAMED" ^
  ++JvmOptions9 "--add-opens=java.base/java.util.concurrent.atomic=ALL-UNNAMED" ^
  ++JvmOptions9 "--add-opens=java.base/sun.nio.ch=ALL-UNNAMED" ^
  ++JvmOptions9 "--add-exports=java.base/sun.net.www.protocol.http=ALL-UNNAMED" ^
  ++JvmOptions9 "--add-exports=java.base/sun.net.www.protocol.https=ALL-UNNAMED" ^
  ++JvmOptions9 "--add-exports=java.base/sun.net.www.protocol.jar=ALL-UNNAMED" ^
  ++JvmOptions9 "--add-exports=jdk.xml.dom/org.w3c.dom.html=ALL-UNNAMED" ^
  ++JvmOptions9 "--add-exports=jdk.naming.rmi/com.sun.jndi.url.rmi=ALL-UNNAMED"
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
"%EXECUTABLE%" //DS//%SERVICE_NAME% --LogPath "%DATA_DIR%"
if errorlevel 1 call :fail "Procrun could not remove the service %SERVICE_NAME%." & exit /b 1
call :restore_executables || exit /b 1
echo Service %SERVICE_NAME% removed. ActiveMQ's files and data are still in %ACTIVEMQ_HOME%
exit /b 0


rem --- Subroutines ----------------------------------------------------------------

:usage
echo Installs or removes an ActiveMQ Classic broker as a Windows service run by Apache Commons Daemon procrun.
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
echo Environment: ACTIVEMQ_HOME, JRE_HOME or JAVA_HOME (Java %MIN_JAVA_VERSION%+, 64-bit),
echo SERVICE_STARTUP_MODE (manual, auto or delayed; default manual), JvmMs and JvmMx (MB;
echo default: %DEFAULT_HEAP_MB% each, as ActiveMQ's launchers).
exit /b 1

rem Sets SERVICE_JAVA_HOME to JRE_HOME, else JAVA_HOME, and JAVA_VERSION; checks that it is a
rem 64-bit Java 17 or later, from its release file, with the server jvm.dll procrun loads.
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
if not exist "%ACTIVEMQ_HOME%\bin\%DEFAULT_SERVICE_NAME%.exe" exit /b 0
if exist "%ACTIVEMQ_HOME%\bin\%SERVICE_NAME%.exe" call :fail "%SERVICE_NAME%.exe already exists in %ACTIVEMQ_HOME%\bin: nothing renamed." & exit /b 1
if exist "%ACTIVEMQ_HOME%\bin\%SERVICE_NAME%w.exe" call :fail "%SERVICE_NAME%w.exe already exists in %ACTIVEMQ_HOME%\bin: nothing renamed." & exit /b 1
rename "%ACTIVEMQ_HOME%\bin\%DEFAULT_SERVICE_NAME%.exe" "%SERVICE_NAME%.exe" || (call :fail "Cannot rename %DEFAULT_SERVICE_NAME%.exe to %SERVICE_NAME%.exe" & exit /b 1)
if not exist "%ACTIVEMQ_HOME%\bin\%DEFAULT_SERVICE_NAME%w.exe" goto :renamed
rename "%ACTIVEMQ_HOME%\bin\%DEFAULT_SERVICE_NAME%w.exe" "%SERVICE_NAME%w.exe" || (rename "%ACTIVEMQ_HOME%\bin\%SERVICE_NAME%.exe" "%DEFAULT_SERVICE_NAME%.exe" & call :fail "Cannot rename %DEFAULT_SERVICE_NAME%w.exe to %SERVICE_NAME%w.exe" & exit /b 1)
:renamed
set "EXECUTABLE=%ACTIVEMQ_HOME%\bin\%SERVICE_NAME%.exe"
set "MANAGER=%ACTIVEMQ_HOME%\bin\%SERVICE_NAME%w.exe"
echo   Executables renamed: %SERVICE_NAME%.exe, %SERVICE_NAME%w.exe
exit /b 0

rem After a remove, gives back their default names to executables named after the service.
:restore_executables
if /i "%SERVICE_NAME%"=="%DEFAULT_SERVICE_NAME%" exit /b 0
if not exist "%ACTIVEMQ_HOME%\bin\%SERVICE_NAME%.exe" exit /b 0
if exist "%ACTIVEMQ_HOME%\bin\%DEFAULT_SERVICE_NAME%.exe" exit /b 0
rename "%ACTIVEMQ_HOME%\bin\%SERVICE_NAME%.exe" "%DEFAULT_SERVICE_NAME%.exe" || (call :fail "Cannot rename %SERVICE_NAME%.exe back to %DEFAULT_SERVICE_NAME%.exe" & exit /b 1)
if exist "%ACTIVEMQ_HOME%\bin\%SERVICE_NAME%w.exe" rename "%ACTIVEMQ_HOME%\bin\%SERVICE_NAME%w.exe" "%DEFAULT_SERVICE_NAME%w.exe"
exit /b 0

rem Checks that variable %1 holds letters, digits, dots, dashes and underscores only: service names
rem become file names and unquoted arguments. %2 names it in the message.
:check_name
set %~1 | findstr /r /x /c:"%~1=[A-Za-z0-9_.-][A-Za-z0-9_.-]*" >nul
if errorlevel 1 call :fail "%~2 may hold letters, digits, dots, dashes and underscores only." & exit /b 1
exit /b 0

rem Fails if path %1 holds ; or #, on which procrun splits StartParams, StopParams and JvmOptions.
:check_path
set "PATH_TO_CHECK=%~1"
set "PATH_CHECKED=%PATH_TO_CHECK:;=%"
set "PATH_CHECKED=%PATH_CHECKED:#=%"
if not "%PATH_CHECKED%"=="%PATH_TO_CHECK%" call :fail "%~1 holds a ; or a #, which procrun cannot pass on: install ActiveMQ in another folder." & exit /b 1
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
