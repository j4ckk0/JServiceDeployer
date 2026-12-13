@echo off
rem SPDX-License-Identifier: Apache-2.0
rem Copyright 2026 j4ckk0
rem ---------------------------------------------------------------------------
rem Stops and removes a Keycloak service deployed by deploy-keycloak-service.bat, with Keycloak's
rem bin\service.bat remove, as for Tomcat.
rem Also deletes the firewall rules the deployer's /firewall, /firewall-management and
rem /firewall-http made.
rem Keycloak's files, including its configuration, data and logs, are left in place.
rem
rem Usage, from a command prompt opened as Administrator:
rem   undeploy-keycloak-service.bat [SERVICE_NAME]      (default: Keycloak)
rem ---------------------------------------------------------------------------
setlocal EnableExtensions DisableDelayedExpansion

set "SERVICE_NAME=Keycloak"
if not "%~1"=="" set "SERVICE_NAME=%~1"
if "%~1"=="/?" goto :usage

fltmc >nul 2>&1
if errorlevel 1 call :fail "Run this script from a command prompt opened as Administrator." & exit /b 1

sc query "%SERVICE_NAME%" >nul 2>&1
if errorlevel 1 call :fail "There is no service named %SERVICE_NAME%." & exit /b 1

rem The service's command line, "<Keycloak folder>\bin\<executable>" //RS//<name>, tells which
rem Keycloak folder holds the bin\service.bat to remove it with.
set "IMAGE_PATH="
for /f "skip=2 tokens=2,*" %%a in ('reg query "HKLM\SYSTEM\CurrentControlSet\Services\%SERVICE_NAME%" /v ImagePath 2^>nul') do set "IMAGE_PATH=%%b"
set "PRUNSRV="
if defined IMAGE_PATH for %%x in (%IMAGE_PATH%) do if not defined PRUNSRV set "PRUNSRV=%%~x"
if not defined PRUNSRV goto :no_procrun
if not exist "%PRUNSRV%" goto :no_procrun
echo %IMAGE_PATH% | findstr /i /c:"//RS//" >nul
if errorlevel 1 goto :no_procrun

for %%d in ("%PRUNSRV%\..\..") do set "KC_HOME=%%~fd"
if not exist "%KC_HOME%\bin\service.bat" call :fail "No %KC_HOME%\bin\service.bat to remove the service with." & exit /b 1
call :remove_service
if errorlevel 1 call :fail "bin\service.bat could not remove the service %SERVICE_NAME%." & exit /b 1

rem The rules the deployer names after the service; netsh fails, quietly, if there is none.
call :close_firewall "Keycloak %SERVICE_NAME% HTTPS"
call :close_firewall "Keycloak %SERVICE_NAME% management"
call :close_firewall "Keycloak %SERVICE_NAME% HTTP"

echo.
echo Service %SERVICE_NAME% removed. Keycloak's files are still in:
echo   %KC_HOME%
echo Delete that folder yourself once you no longer need its configuration, data and logs.
exit /b 0

rem Runs 'bin\service.bat remove' on this Keycloak folder, which stops and removes the service,
rem and gives the executables back their default names.
:remove_service
setlocal
set "KEYCLOAK_HOME=%KC_HOME%"
call "%KC_HOME%\bin\service.bat" remove %SERVICE_NAME%
exit /b %errorlevel%

:close_firewall
netsh advfirewall firewall delete rule name="%~1" >nul 2>&1
if not errorlevel 1 echo Firewall rule removed: %~1
exit /b 0

:no_procrun
call :fail "%SERVICE_NAME% does not look like a procrun service; see: sc qc %SERVICE_NAME%" & exit /b 1

:usage
echo Stops and removes a Keycloak service deployed by deploy-keycloak-service.bat.
echo.
echo Usage, as Administrator:
echo   %~nx0 [SERVICE_NAME]      (default: Keycloak)
exit /b 1

:fail
echo.
rem Messages must not hold redirection or pipe characters, nor quotes: echo would parse them.
echo ERROR: %~1 1>&2
exit /b 1
