@echo off
rem SPDX-License-Identifier: Apache-2.0
rem Copyright 2026 j4ckk0
rem ---------------------------------------------------------------------------
rem Deploys Keycloak as a Windows service run by Apache Commons Daemon procrun, from the two zips
rem given: Keycloak's and procrun's, downloaded beforehand from their publishers (see
rem README.txt). Downloads nothing. Unzips, secures and configures Keycloak, then
rem copies procrun and service.bat into its bin\ folder and runs 'bin\service.bat install', which
rem then manages the service as Tomcat's does.
rem
rem Usage, as Administrator: deploy-keycloak-service.bat [OPTIONS] KEYCLOAK_ZIP PROCRUN_ZIP
rem                          [INSTALL_ROOT] [SERVICE_NAME]
rem Options: run with /?. Documentation: https://github.com/j4ckk0/windows-service-scripts
rem Given only the two zips, it installs a trial setup: plain HTTP on port 8080, embedded database,
rem not for production. /conf, /cert, /keystore or /hostname make it a production setup.
rem Needs service.bat and procrun-release.properties next to this script (in the repository, the
rem latter one folder up), 64-bit Windows 10 1803 / Server 2019 or later, and a 64-bit Java 21+, found through JAVA_HOME, else through java on PATH.
rem Exit codes: 0 done; 1 not installed; 3 installed, but Keycloak stopped while starting.
rem ---------------------------------------------------------------------------
setlocal EnableExtensions DisableDelayedExpansion

rem Read before the argument loop: shift moves %0 too.
set "SCRIPT_DIR=%~dp0"
set "SCRIPT_NAME=%~nx0"


set "MIN_JAVA_VERSION=21"
rem Well-known SIDs, as account names are localized: LocalService, SYSTEM, Administrators, Users.
set "SID_SERVICE=*S-1-5-19"
set "SID_SYSTEM=*S-1-5-18"
set "SID_ADMINS=*S-1-5-32-544"
set "SID_USERS=*S-1-5-32-545"
rem Seconds to wait for Keycloak's "started in" log line after starting the service.
set "START_TIMEOUT=180"

set "WORK_DIR="
set "EXTRACT_DIR="
set "CREATED_HOME="

rem --- Arguments --------------------------------------------------------------
set "START_SERVICE=1"
set "KC_ZIP="
set "PROCRUN_ZIP_PATH="
set "KC_CONF="
set "KC_CERT="
set "KC_KEY="
set "KC_KEYSTORE="
set "TRUSTSTORE_COUNT=0"
set "CLIENT_CA_COUNT=0"
set "CLIENT_AUTH="
set "MGMT_CLIENT_AUTH="
set "MGMT_PORT="
set "HTTPS_PORT="
set "FIREWALL_HTTPS="
set "FIREWALL_MGMT="
set "FIREWALL_HTTP="
rem Not named KC_...: Keycloak reads every KC_ variable as an option.
set "SERVER_HOSTNAME="
set "ENABLE_HTTP="
set "HTTP_PORT="
set "PROXY_HEADERS="
set "HEAP_MIN="
set "HEAP_MAX="
set "STARTUP="
set "RECOVERY="
set "DB_VENDOR="
set "DB_HOST="
set "DB_PORT="
set "DB_NAME="
set "DB_URL_GIVEN="
set "DB_USER_GIVEN="
set "ADMIN_USER="
set "HEALTH_ENABLED="
set "METRICS_ENABLED="
set "FEATURES="
set "FEATURES_DISABLED="
set "PROXY_TRUSTED="
set "HOSTNAME_ADMIN="
set "PROVIDER_COUNT=0"
rem Free-form values, which may hold characters cmd parses: never echoed, written by PowerShell.
set "KCSS_DB_URL="
set "KCSS_DB_USERNAME="
set "INSTALL_ROOT="
set "SERVICE_NAME="
:parse_args
if "%~1"=="" goto :args_parsed
set "ARG=%~1"
if "%ARG%"=="/?" goto :usage
if /i "%ARG%"=="/nostart" set "START_SERVICE=" & shift & goto :parse_args
if /i "%ARG%"=="/conf" if "%~2"=="" call :fail "/conf needs the path of a keycloak.conf file." & exit /b 1
if /i "%ARG%"=="/conf" set "KC_CONF=%~f2" & shift & shift & goto :parse_args
if /i "%ARG%"=="/cert" if "%~2"=="" call :fail "/cert needs the path of a PEM certificate file." & exit /b 1
if /i "%ARG%"=="/cert" set "KC_CERT=%~f2" & shift & shift & goto :parse_args
if /i "%ARG%"=="/key" if "%~2"=="" call :fail "/key needs the path of a PEM private key file." & exit /b 1
if /i "%ARG%"=="/key" set "KC_KEY=%~f2" & shift & shift & goto :parse_args
if /i "%ARG%"=="/keystore" if "%~2"=="" call :fail "/keystore needs the path of a .p12, .pfx or .jks file." & exit /b 1
if /i "%ARG%"=="/keystore" set "KC_KEYSTORE=%~f2" & shift & shift & goto :parse_args
if /i "%ARG%"=="/truststore" if "%~2"=="" call :fail "/truststore needs the path of a PEM certificate file." & exit /b 1
if /i "%ARG%"=="/truststore" call :add_truststore "%~f2" & shift & shift & goto :parse_args
if /i "%ARG%"=="/client-ca" if "%~2"=="" call :fail "/client-ca needs the path of a PEM certificate file." & exit /b 1
if /i "%ARG%"=="/client-ca" call :add_client_ca "%~f2" & shift & shift & goto :parse_args
if /i "%ARG%"=="/client-auth" if "%~2"=="" call :fail "/client-auth needs request or required." & exit /b 1
if /i "%ARG%"=="/client-auth" set "CLIENT_AUTH=%~2" & shift & shift & goto :parse_args
if /i "%ARG%"=="/management-client-auth" if "%~2"=="" call :fail "/management-client-auth needs none, request or required." & exit /b 1
if /i "%ARG%"=="/management-client-auth" set "MGMT_CLIENT_AUTH=%~2" & shift & shift & goto :parse_args
if /i "%ARG%"=="/management-port" if "%~2"=="" call :fail "/management-port needs a port number." & exit /b 1
if /i "%ARG%"=="/management-port" set "MGMT_PORT=%~2" & shift & shift & goto :parse_args
if /i "%ARG%"=="/https-port" if "%~2"=="" call :fail "/https-port needs a port number." & exit /b 1
if /i "%ARG%"=="/https-port" set "HTTPS_PORT=%~2" & shift & shift & goto :parse_args
for %%o in (/hostname /http-port /proxy-headers /java-home /heap-min /heap-max /startup /db /db-url /db-host /db-port /db-name /db-username /admin-user /features /features-disabled /proxy-trusted-addresses /hostname-admin /provider) do if /i "%ARG%"=="%%o" if "%~2"=="" call :fail "%%o needs a value; run %SCRIPT_NAME% alone for help." & exit /b 1
if /i "%ARG%"=="/hostname" set "SERVER_HOSTNAME=%~2" & shift & shift & goto :parse_args
if /i "%ARG%"=="/http-enabled" set "ENABLE_HTTP=1" & shift & goto :parse_args
if /i "%ARG%"=="/http-port" set "HTTP_PORT=%~2" & shift & shift & goto :parse_args
if /i "%ARG%"=="/proxy-headers" set "PROXY_HEADERS=%~2" & shift & shift & goto :parse_args
if /i "%ARG%"=="/java-home" set "JAVA_HOME=%~f2" & shift & shift & goto :parse_args
if /i "%ARG%"=="/heap-min" set "HEAP_MIN=%~2" & shift & shift & goto :parse_args
if /i "%ARG%"=="/heap-max" set "HEAP_MAX=%~2" & shift & shift & goto :parse_args
if /i "%ARG%"=="/startup" set "STARTUP=%~2" & shift & shift & goto :parse_args
if /i "%ARG%"=="/recovery" set "RECOVERY=1" & shift & goto :parse_args
if /i "%ARG%"=="/firewall" set "FIREWALL_HTTPS=1" & shift & goto :parse_args
if /i "%ARG%"=="/firewall-management" set "FIREWALL_MGMT=1" & shift & goto :parse_args
if /i "%ARG%"=="/firewall-http" set "FIREWALL_HTTP=1" & shift & goto :parse_args
if /i "%ARG%"=="/db" set "DB_VENDOR=%~2" & shift & shift & goto :parse_args
if /i "%ARG%"=="/db-url" set "KCSS_DB_URL=%~2" & set "DB_URL_GIVEN=1" & shift & shift & goto :parse_args
if /i "%ARG%"=="/db-host" set "DB_HOST=%~2" & shift & shift & goto :parse_args
if /i "%ARG%"=="/db-port" set "DB_PORT=%~2" & shift & shift & goto :parse_args
if /i "%ARG%"=="/db-name" set "DB_NAME=%~2" & shift & shift & goto :parse_args
if /i "%ARG%"=="/db-username" set "KCSS_DB_USERNAME=%~2" & set "DB_USER_GIVEN=1" & shift & shift & goto :parse_args
if /i "%ARG%"=="/admin-user" set "ADMIN_USER=%~2" & shift & shift & goto :parse_args
if /i "%ARG%"=="/health-enabled" set "HEALTH_ENABLED=1" & shift & goto :parse_args
if /i "%ARG%"=="/metrics-enabled" set "METRICS_ENABLED=1" & shift & goto :parse_args
if /i "%ARG%"=="/features" set "FEATURES=%~2" & shift & shift & goto :parse_args
if /i "%ARG%"=="/features-disabled" set "FEATURES_DISABLED=%~2" & shift & shift & goto :parse_args
if /i "%ARG%"=="/proxy-trusted-addresses" set "PROXY_TRUSTED=%~2" & shift & shift & goto :parse_args
if /i "%ARG%"=="/hostname-admin" set "HOSTNAME_ADMIN=%~2" & shift & shift & goto :parse_args
if /i "%ARG%"=="/provider" call :add_provider "%~f2" & shift & shift & goto :parse_args
if "%ARG:~0,1%"=="/" call :fail "Unknown option %ARG%; run %SCRIPT_NAME% alone for help." & exit /b 1
if not defined KC_ZIP set "KC_ZIP=%~f1" & shift & goto :parse_args
if not defined PROCRUN_ZIP_PATH set "PROCRUN_ZIP_PATH=%~f1" & shift & goto :parse_args
if not defined INSTALL_ROOT set "INSTALL_ROOT=%~f1" & shift & goto :parse_args
if not defined SERVICE_NAME set "SERVICE_NAME=%~1" & shift & goto :parse_args
call :fail "Too many arguments; run %SCRIPT_NAME% alone for help." & exit /b 1
:args_parsed
if not defined KC_ZIP goto :usage
if not defined PROCRUN_ZIP_PATH goto :usage
if not defined INSTALL_ROOT set "INSTALL_ROOT=%ProgramFiles%\Keycloak"
if not defined SERVICE_NAME set "SERVICE_NAME=Keycloak"
call :check_service_name || exit /b 1

if not exist "%KC_ZIP%" call :fail "Keycloak zip not found: %KC_ZIP%" & exit /b 1
if not exist "%PROCRUN_ZIP_PATH%" call :fail "Procrun zip not found: %PROCRUN_ZIP_PATH%" & exit /b 1
if not defined KC_CONF goto :conf_checked
if not exist "%KC_CONF%" call :fail "Configuration file not found: %KC_CONF%" & exit /b 1
if exist "%KC_CONF%\" call :fail "/conf needs a file, not a folder: %KC_CONF%" & exit /b 1
:conf_checked
if not defined KC_CERT if not defined KC_KEY goto :cert_checked
if not defined KC_CERT call :fail "/key needs /cert: give the certificate too." & exit /b 1
if not defined KC_KEY call :fail "/cert needs /key: give the private key too." & exit /b 1
call :check_pem "%KC_CERT%" /cert "BEGIN CERTIFICATE" "certificate" || exit /b 1
call :check_pem "%KC_KEY%" /key "PRIVATE KEY-----" "private key" || exit /b 1
:cert_checked

if not defined KC_KEYSTORE goto :keystore_checked
if defined KC_CERT call :fail "/keystore replaces /cert and /key: give one or the other." & exit /b 1
if not exist "%KC_KEYSTORE%" call :fail "/keystore file not found: %KC_KEYSTORE%" & exit /b 1
if exist "%KC_KEYSTORE%\" call :fail "/keystore needs a file, not a folder: %KC_KEYSTORE%" & exit /b 1
rem The type is set explicitly in keycloak.conf, from the extension, as keytool needs it too.
set "KEYSTORE_TYPE="
for %%f in ("%KC_KEYSTORE%") do set "KEYSTORE_EXT=%%~xf"
if /i "%KEYSTORE_EXT%"==".p12" set "KEYSTORE_TYPE=PKCS12" & set "KEYSTORE_NAME=server.p12"
if /i "%KEYSTORE_EXT%"==".pfx" set "KEYSTORE_TYPE=PKCS12" & set "KEYSTORE_NAME=server.p12"
if /i "%KEYSTORE_EXT%"==".jks" set "KEYSTORE_TYPE=JKS" & set "KEYSTORE_NAME=server.jks"
if not defined KEYSTORE_TYPE call :fail "/keystore needs a .p12, .pfx or .jks file: %KC_KEYSTORE%" & exit /b 1
:keystore_checked

rem Two values for the same option would leave it unclear which certificate Keycloak uses.
if not defined KC_CONF goto :tls_checked
if not defined KC_CERT if not defined KC_KEYSTORE goto :tls_checked
findstr /r /i /c:"^ *https-certificate-file *=" /c:"^ *https-certificate-key-file *=" /c:"^ *https-key-store-[a-z]* *=" /c:"^ *https-management-certificate-[a-z-]* *=" /c:"^ *https-management-key-store-[a-z]* *=" "%KC_CONF%" >nul
if not errorlevel 1 call :fail "%KC_CONF% already sets an HTTPS certificate or keystore: remove those lines, or leave out /cert, /key and /keystore." & exit /b 1
:tls_checked
for /l %%i in (1,1,%TRUSTSTORE_COUNT%) do call :check_truststore %%i || exit /b 1

if "%CLIENT_CA_COUNT%"=="0" if defined CLIENT_AUTH call :fail "/client-auth needs /client-ca: the CAs whose client certificates to accept." & exit /b 1
if "%CLIENT_CA_COUNT%"=="0" goto :client_ca_checked
if not defined CLIENT_AUTH set "CLIENT_AUTH=request"
if /i "%CLIENT_AUTH%"=="request" set "CLIENT_AUTH=request" & goto :client_auth_checked
if /i "%CLIENT_AUTH%"=="required" set "CLIENT_AUTH=required" & goto :client_auth_checked
call :fail "/client-auth takes request or required, not %CLIENT_AUTH%." & exit /b 1
:client_auth_checked
for /l %%i in (1,1,%CLIENT_CA_COUNT%) do call :check_client_ca %%i || exit /b 1
if not defined KC_CONF goto :client_ca_checked
findstr /r /i /c:"^ *https-trust-store-[a-z]* *=" /c:"^ *https-client-auth *=" "%KC_CONF%" >nul
if not errorlevel 1 call :fail "%KC_CONF% already sets an HTTPS trust store or client authentication: remove those lines, or leave out /client-ca and /client-auth." & exit /b 1
:client_ca_checked

if not defined MGMT_CLIENT_AUTH goto :mgmt_client_auth_checked
if /i "%MGMT_CLIENT_AUTH%"=="none" set "MGMT_CLIENT_AUTH=none" & goto :mgmt_client_auth_valid
if /i "%MGMT_CLIENT_AUTH%"=="request" set "MGMT_CLIENT_AUTH=request" & goto :mgmt_client_auth_valid
if /i "%MGMT_CLIENT_AUTH%"=="required" set "MGMT_CLIENT_AUTH=required" & goto :mgmt_client_auth_valid
call :fail "/management-client-auth takes none, request or required, not %MGMT_CLIENT_AUTH%." & exit /b 1
:mgmt_client_auth_valid
rem The management interface checks client certificates against the main trust store, /client-ca.
if not "%MGMT_CLIENT_AUTH%"=="none" if "%CLIENT_CA_COUNT%"=="0" call :fail "/management-client-auth %MGMT_CLIENT_AUTH% needs /client-ca: the CAs whose client certificates to accept." & exit /b 1
if not defined KC_CONF goto :mgmt_client_auth_checked
findstr /r /i /c:"^ *https-management-client-auth *=" "%KC_CONF%" >nul
if not errorlevel 1 call :fail "%KC_CONF% already sets https-management-client-auth: remove that line, or leave out /management-client-auth." & exit /b 1
:mgmt_client_auth_checked

if defined MGMT_PORT call :check_port "%MGMT_PORT%" /management-port http-management-port || exit /b 1
if defined HTTPS_PORT call :check_port "%HTTPS_PORT%" /https-port https-port || exit /b 1
if defined HTTP_PORT call :check_port "%HTTP_PORT%" /http-port http-port || exit /b 1
rem Trial setup: with none of the settings a production Keycloak needs, a setup that runs at once,
rem on plain HTTP, without a fixed hostname, on the embedded database. Windows Firewall keeps it
rem local unless /firewall-http opens it.
set "TRIAL="
if not defined KC_CONF if not defined KC_CERT if not defined KC_KEYSTORE if not defined SERVER_HOSTNAME set "TRIAL=1"
if defined TRIAL set "ENABLE_HTTP=1"
if defined TRIAL if not "%CLIENT_CA_COUNT%"=="0" call :fail "/client-ca needs HTTPS: give /cert and /key, or /keystore, and /hostname or /conf." & exit /b 1
if defined TRIAL if defined FIREWALL_HTTPS call :fail "A trial setup has no HTTPS port to open: use /firewall-http, or give /cert and /key, or /keystore." & exit /b 1

rem The ports Keycloak will use: this script's options, else the /conf file's, else its defaults.
set "MGMT_PORT_USED=9000"
set "HTTPS_PORT_USED=8443"
set "HTTP_PORT_USED=8080"
set "HTTP_ENABLED=false"
if defined KC_CONF call :conf_value "%KC_CONF%" http-management-port MGMT_PORT_USED
if defined KC_CONF call :conf_value "%KC_CONF%" https-port HTTPS_PORT_USED
if defined KC_CONF call :conf_value "%KC_CONF%" http-port HTTP_PORT_USED
if defined KC_CONF call :conf_value "%KC_CONF%" http-enabled HTTP_ENABLED
if defined MGMT_PORT set "MGMT_PORT_USED=%MGMT_PORT%"
if defined HTTPS_PORT set "HTTPS_PORT_USED=%HTTPS_PORT%"
if defined HTTP_PORT set "HTTP_PORT_USED=%HTTP_PORT%"
if defined ENABLE_HTTP set "HTTP_ENABLED=true"

rem Clashes are checked when this script sets a port; those of the /conf file alone are its own.
if not defined MGMT_PORT if not defined HTTPS_PORT if not defined HTTP_PORT if not defined ENABLE_HTTP goto :ports_checked
if "%MGMT_PORT_USED%"=="%HTTPS_PORT_USED%" call :fail "The HTTPS port and the management port would both be %HTTPS_PORT_USED%: give them different ports." & exit /b 1
if /i not "%HTTP_ENABLED%"=="true" goto :ports_checked
if "%HTTP_PORT_USED%"=="%HTTPS_PORT_USED%" call :fail "The HTTP port and the HTTPS port would both be %HTTP_PORT_USED%: give them different ports." & exit /b 1
if "%HTTP_PORT_USED%"=="%MGMT_PORT_USED%" call :fail "The HTTP port and the management port would both be %HTTP_PORT_USED%: give them different ports." & exit /b 1
:ports_checked

if defined FIREWALL_HTTPS call :is_port "%HTTPS_PORT_USED%" || (call :fail "Cannot open the HTTPS port: https-port in %KC_CONF% is not a port number." & exit /b 1)
if defined FIREWALL_MGMT call :is_port "%MGMT_PORT_USED%" || (call :fail "Cannot open the management port: http-management-port in %KC_CONF% is not a port number." & exit /b 1)
if not defined FIREWALL_HTTP goto :firewall_checked
if /i not "%HTTP_ENABLED%"=="true" call :fail "/firewall-http needs /http-enabled, or a /conf file that sets http-enabled=true: Keycloak does not listen on its HTTP port otherwise." & exit /b 1
call :is_port "%HTTP_PORT_USED%" || (call :fail "Cannot open the HTTP port: http-port in %KC_CONF% is not a port number." & exit /b 1)
:firewall_checked

if not defined SERVER_HOSTNAME goto :hostname_checked
if not "%SERVER_HOSTNAME%"=="%SERVER_HOSTNAME: =%" call :fail "/hostname takes a hostname or URL, without spaces." & exit /b 1
call :check_conf_unset hostname /hostname || exit /b 1
:hostname_checked
if defined ENABLE_HTTP call :check_conf_unset http-enabled /http-enabled || exit /b 1
if not defined PROXY_HEADERS goto :proxy_headers_checked
if /i "%PROXY_HEADERS%"=="forwarded" set "PROXY_HEADERS=forwarded" & goto :proxy_headers_valid
if /i "%PROXY_HEADERS%"=="xforwarded" set "PROXY_HEADERS=xforwarded" & goto :proxy_headers_valid
call :fail "/proxy-headers takes forwarded or xforwarded, not %PROXY_HEADERS%." & exit /b 1
:proxy_headers_valid
call :check_conf_unset proxy-headers /proxy-headers || exit /b 1
:proxy_headers_checked

rem Database: a build option, written before the build; the trial setup's embedded one otherwise.
rem Free-form values are checked, then written, by PowerShell: cmd would parse their characters.
if not defined DB_VENDOR goto :db_vendor_checked
set "DB_VENDOR_VALID="
for %%v in (postgres mariadb mysql mssql oracle) do if /i "%DB_VENDOR%"=="%%v" set "DB_VENDOR=%%v" & set "DB_VENDOR_VALID=1"
if not defined DB_VENDOR_VALID call :fail "/db takes postgres, mariadb, mysql, mssql or oracle, not %DB_VENDOR%." & exit /b 1
call :check_conf_unset db /db || exit /b 1
for %%o in (db-url db-url-host db-url-port db-url-database db-username db-password) do call :check_conf_unset %%o /db || exit /b 1
:db_vendor_checked
set "DB_DETAIL="
for %%v in (DB_URL_GIVEN DB_HOST DB_PORT DB_NAME DB_USER_GIVEN) do if defined %%v set "DB_DETAIL=1"
if defined DB_DETAIL if not defined DB_VENDOR call :fail "/db-url, /db-host, /db-port, /db-name and /db-username need /db, the database vendor." & exit /b 1
if defined DB_URL_GIVEN if defined DB_HOST call :fail "/db-url replaces /db-host, /db-port and /db-name: give one or the other." & exit /b 1
if defined DB_URL_GIVEN if defined DB_PORT call :fail "/db-url replaces /db-host, /db-port and /db-name: give one or the other." & exit /b 1
if defined DB_URL_GIVEN if defined DB_NAME call :fail "/db-url replaces /db-host, /db-port and /db-name: give one or the other." & exit /b 1
if defined DB_PORT call :is_port "%DB_PORT%" || (call :fail "/db-port takes a port number from 1 to 65535, not %DB_PORT%." & exit /b 1)
if defined DB_HOST call :check_value DB_HOST /db-host "[0-9A-Za-z._:-]" "a host name or an IP address" || exit /b 1
if defined DB_NAME call :check_value DB_NAME /db-name "[0-9A-Za-z._-]" "a database name: letters, digits, dots, dashes and underscores" || exit /b 1

if defined ADMIN_USER call :check_value ADMIN_USER /admin-user "[0-9A-Za-z._@-]" "a user name: letters, digits, dots, dashes, underscores and @" || exit /b 1
if defined HEALTH_ENABLED call :check_conf_unset health-enabled /health-enabled || exit /b 1
if defined METRICS_ENABLED call :check_conf_unset metrics-enabled /metrics-enabled || exit /b 1
if defined FEATURES call :check_value FEATURES /features "[0-9A-Za-z:,_-]" "feature names, separated by commas" || exit /b 1
if defined FEATURES call :check_conf_unset features /features || exit /b 1
if defined FEATURES_DISABLED call :check_value FEATURES_DISABLED /features-disabled "[0-9A-Za-z:,_-]" "feature names, separated by commas" || exit /b 1
if defined FEATURES_DISABLED call :check_conf_unset features-disabled /features-disabled || exit /b 1

rem Both need a setting this script or /conf gives: proxy headers, and a hostname.
if not defined PROXY_TRUSTED goto :proxy_trusted_checked
call :check_value PROXY_TRUSTED /proxy-trusted-addresses "[0-9A-Za-z.:/,_-]" "addresses or CIDR ranges, separated by commas" || exit /b 1
call :check_conf_unset proxy-trusted-addresses /proxy-trusted-addresses || exit /b 1
set "PROXY_HEADERS_USED=%PROXY_HEADERS%"
if defined KC_CONF if not defined PROXY_HEADERS_USED call :conf_value "%KC_CONF%" proxy-headers PROXY_HEADERS_USED
if not defined PROXY_HEADERS_USED call :fail "/proxy-trusted-addresses needs /proxy-headers, or proxy-headers in /conf." & exit /b 1
:proxy_trusted_checked
if not defined HOSTNAME_ADMIN goto :hostname_admin_checked
call :check_value HOSTNAME_ADMIN /hostname-admin "[0-9A-Za-z.:/_-]" "a URL, such as https://admin.example.com" || exit /b 1
call :check_conf_unset hostname-admin /hostname-admin || exit /b 1
set "HOSTNAME_USED=%SERVER_HOSTNAME%"
if defined KC_CONF if not defined HOSTNAME_USED call :conf_value "%KC_CONF%" hostname HOSTNAME_USED
if not defined HOSTNAME_USED call :fail "/hostname-admin needs /hostname, or hostname in /conf." & exit /b 1
rem Keycloak refuses to start otherwise.
set "HOSTNAME_IS_URL="
if /i "%HOSTNAME_USED:~0,7%"=="http://" set "HOSTNAME_IS_URL=1"
if /i "%HOSTNAME_USED:~0,8%"=="https://" set "HOSTNAME_IS_URL=1"
if not defined HOSTNAME_IS_URL call :fail "/hostname-admin needs the hostname as a URL, such as https://sso.example.com, not %HOSTNAME_USED%." & exit /b 1
:hostname_admin_checked
for /l %%i in (1,1,%PROVIDER_COUNT%) do call :check_provider %%i || exit /b 1

rem Java heap in MB, given to service.bat as JvmMs and JvmMx; kc.bat's -Xms64m -Xmx512m by default.
if defined HEAP_MIN call :is_size "%HEAP_MIN%" || (call :fail "/heap-min takes a size in MB, from 1 to 999999, not %HEAP_MIN%." & exit /b 1)
set "HEAP_MIN_GIVEN="
if defined HEAP_MIN set "HEAP_MIN_GIVEN=1"
set "HEAP_MAX_GIVEN="
if defined HEAP_MAX set "HEAP_MAX_GIVEN=1"
if defined HEAP_MAX call :is_size "%HEAP_MAX%" || (call :fail "/heap-max takes a size in MB, from 1 to 999999, not %HEAP_MAX%." & exit /b 1)
if not defined HEAP_MAX set "HEAP_MAX=512"
if not defined HEAP_MIN set "HEAP_MIN=64"
rem A /heap-max under the default minimum lowers the minimum with it, and a /heap-min over the
rem default maximum raises the maximum: only two given sizes can contradict each other.
if %HEAP_MIN% GTR %HEAP_MAX% if not "%HEAP_MIN_GIVEN%"=="1" set "HEAP_MIN=%HEAP_MAX%"
if %HEAP_MIN% GTR %HEAP_MAX% if not "%HEAP_MAX_GIVEN%"=="1" set "HEAP_MAX=%HEAP_MIN%"
if %HEAP_MIN% GTR %HEAP_MAX% call :fail "The minimum heap, %HEAP_MIN% MB, is larger than the maximum, %HEAP_MAX% MB." & exit /b 1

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
if not errorlevel 1 call :fail "A service named %SERVICE_NAME% already exists. Remove it first, with service.bat remove %SERVICE_NAME% in its Keycloak bin folder." & exit /b 1

call :check_java || exit /b 1

rem --- Procrun ----------------------------------------------------------------
set "WORK_DIR=%TEMP%\keycloak-service-install-%RANDOM%%RANDOM%"
mkdir "%WORK_DIR%" || (call :fail "Cannot create %WORK_DIR%" & exit /b 1)
if defined KC_KEYSTORE call :keystore_password || exit /b 1
if defined DB_VENDOR call :db_lines || exit /b 1

call :hash_file "%PROCRUN_ZIP_PATH%" SHA512
if /i not "%FILE_HASH%"=="%PROCRUN_SHA512%" call :fail "%PROCRUN_ZIP_PATH% does not match the SHA-512 in procrun-release.properties: it is not the procrun %PROCRUN_VERSION% release." & exit /b 1
echo Procrun %PROCRUN_VERSION%: SHA-512 verified.

call :unzip "%PROCRUN_ZIP_PATH%" "%WORK_DIR%\procrun" || (call :fail "Cannot unzip %PROCRUN_ZIP_PATH%" & exit /b 1)
set "PROCRUN_SRV=%WORK_DIR%\procrun\%PROCRUN_ARCH%\prunsrv.exe"
rem The service manager GUI is 32-bit on amd64, which is fine: it only edits the service's settings.
set "PROCRUN_MGR=%WORK_DIR%\procrun\prunmgr.exe"
if "%PROCRUN_ARCH%"=="arm64" set "PROCRUN_MGR=%WORK_DIR%\procrun\arm64\prunmgr.exe"
if not exist "%PROCRUN_SRV%" call :fail "%PROCRUN_ZIP_PATH% has no %PROCRUN_ARCH%\prunsrv.exe" & exit /b 1

rem --- Keycloak files ---------------------------------------------------------
if not exist "%KC_ZIP%.sha1" goto :kc_zip_checked
set "EXPECTED_SHA1="
for /f "usebackq tokens=1" %%h in ("%KC_ZIP%.sha1") do if not defined EXPECTED_SHA1 set "EXPECTED_SHA1=%%h"
call :hash_file "%KC_ZIP%" SHA1
if /i not "%FILE_HASH%"=="%EXPECTED_SHA1%" call :fail "SHA-1 mismatch for %KC_ZIP%" & exit /b 1
echo Keycloak zip: SHA-1 verified.
:kc_zip_checked

if not exist "%INSTALL_ROOT%" mkdir "%INSTALL_ROOT%" || (call :fail "Cannot create %INSTALL_ROOT%" & exit /b 1)
rem Unzip next to the final folder, so that moving it into place is a rename.
set "EXTRACT_DIR=%INSTALL_ROOT%\.extract-%RANDOM%%RANDOM%"
echo Unzipping %KC_ZIP%
call :unzip "%KC_ZIP%" "%EXTRACT_DIR%" || (call :fail "Cannot unzip %KC_ZIP%" & exit /b 1)

rem The zip holds one keycloak-<version>\ folder; take the name from it, not from the zip's
rem file name, which a browser may have changed into "keycloak-x.y.z (1).zip".
set "KC_DIRNAME="
for /d %%d in ("%EXTRACT_DIR%\keycloak-*") do set "KC_DIRNAME=%%~nxd"
if not defined KC_DIRNAME call :fail "%KC_ZIP% does not hold a keycloak-VERSION folder." & exit /b 1
if not exist "%EXTRACT_DIR%\%KC_DIRNAME%\bin\kc.bat" call :fail "%KC_ZIP% is not a Keycloak server distribution." & exit /b 1
if not exist "%EXTRACT_DIR%\%KC_DIRNAME%\lib\quarkus-run.jar" call :fail "%KC_ZIP% is not a Keycloak server distribution." & exit /b 1
set "KC_VERSION=%KC_DIRNAME:~9%"
set "KC_HOME=%INSTALL_ROOT%\%KC_DIRNAME%"
if exist "%KC_HOME%" call :fail "%KC_HOME% already exists; remove it or choose another INSTALL_ROOT." & exit /b 1

move "%EXTRACT_DIR%\%KC_DIRNAME%" "%KC_HOME%" >nul || (call :fail "Cannot move Keycloak to %KC_HOME%" & exit /b 1)
set "CREATED_HOME=1"
rd /s /q "%EXTRACT_DIR%"
set "EXTRACT_DIR="
echo Keycloak %KC_VERSION% unzipped to %KC_HOME%

rem --- Permissions ------------------------------------------------------------
if not exist "%KC_HOME%\data\log" mkdir "%KC_HOME%\data\log"
rem Nothing inherited: under a drive root, inherited rights would let any user replace the code
rem the service runs. data\ holds the database, with its keys and secrets, and conf\ the
rem passwords: only administrators and the service may read them.
icacls "%KC_HOME%" /inheritance:r /grant:r "%SID_ADMINS%:(OI)(CI)F" "%SID_SYSTEM%:(OI)(CI)F" "%SID_SERVICE%:(OI)(CI)RX" "%SID_USERS%:(OI)(CI)RX" >nul || (call :fail "Cannot set permissions on %KC_HOME%" & exit /b 1)
icacls "%KC_HOME%\data" /inheritance:r /grant:r "%SID_ADMINS%:(OI)(CI)F" "%SID_SYSTEM%:(OI)(CI)F" "%SID_SERVICE%:(OI)(CI)M" >nul || (call :fail "Cannot set permissions on %KC_HOME%\data" & exit /b 1)
icacls "%KC_HOME%\conf" /inheritance:r /grant:r "%SID_ADMINS%:(OI)(CI)F" "%SID_SYSTEM%:(OI)(CI)F" "%SID_SERVICE%:(OI)(CI)RX" >nul || (call :fail "Cannot set permissions on %KC_HOME%\conf" & exit /b 1)

rem --- Configuration ----------------------------------------------------------
rem Copied after conf\ is restricted, so that the copy inherits its permissions: it may hold
rem passwords. Copied before the build, which reads its build options.
if not defined KC_CONF goto :conf_installed
move /y "%KC_HOME%\conf\keycloak.conf" "%KC_HOME%\conf\keycloak.conf.orig" >nul || (call :fail "Cannot rename %KC_HOME%\conf\keycloak.conf" & exit /b 1)
copy /y "%KC_CONF%" "%KC_HOME%\conf\keycloak.conf" >nul || (call :fail "Cannot copy %KC_CONF% into %KC_HOME%\conf" & exit /b 1)
echo Configuration %KC_CONF% installed as conf\keycloak.conf
:conf_installed

rem Under the names of the zip's own keycloak.conf sample, and in conf\, whose restricted
rem permissions protect the private key.
if not defined KC_CERT goto :cert_installed
set "CONF_FILE=%KC_HOME%\conf\keycloak.conf"
copy /y "%KC_CERT%" "%KC_HOME%\conf\server.crt.pem" >nul || (call :fail "Cannot copy %KC_CERT% into %KC_HOME%\conf" & exit /b 1)
copy /y "%KC_KEY%" "%KC_HOME%\conf\server.key.pem" >nul || (call :fail "Cannot copy %KC_KEY% into %KC_HOME%\conf" & exit /b 1)
if not exist "%CONF_FILE%.orig" copy /y "%CONF_FILE%" "%CONF_FILE%.orig" >nul
rem The blank line first, in case the file does not end with a line break.
>>"%CONF_FILE%" echo.
>>"%CONF_FILE%" echo # HTTPS certificate, added by deploy-keycloak-service.bat
>>"%CONF_FILE%" echo https-certificate-file=${kc.home.dir}/conf/server.crt.pem
>>"%CONF_FILE%" echo https-certificate-key-file=${kc.home.dir}/conf/server.key.pem
if errorlevel 1 call :fail "Cannot update %CONF_FILE%" & exit /b 1
echo HTTPS certificate installed as conf\server.crt.pem and conf\server.key.pem
:cert_installed

if not defined KC_KEYSTORE goto :keystore_installed
set "CONF_FILE=%KC_HOME%\conf\keycloak.conf"
copy /y "%KC_KEYSTORE%" "%KC_HOME%\conf\%KEYSTORE_NAME%" >nul || (call :fail "Cannot copy %KC_KEYSTORE% into %KC_HOME%\conf" & exit /b 1)
if not exist "%CONF_FILE%.orig" copy /y "%CONF_FILE%" "%CONF_FILE%.orig" >nul
>>"%CONF_FILE%" echo.
>>"%CONF_FILE%" echo # HTTPS keystore, added by deploy-keycloak-service.bat
>>"%CONF_FILE%" echo https-key-store-file=${kc.home.dir}/conf/%KEYSTORE_NAME%
>>"%CONF_FILE%" echo https-key-store-type=%KEYSTORE_TYPE%
rem The password lines, written by :keystore_password; type copies them byte for byte.
type "%KEYSTORE_PASSWORD_LINE%" >>"%CONF_FILE%"
if errorlevel 1 call :fail "Cannot update %CONF_FILE%" & exit /b 1
del /q "%KEYSTORE_PASSWORD_LINE%"
echo HTTPS keystore installed as conf\%KEYSTORE_NAME%
:keystore_installed

rem Keycloak adds every file of conf\truststores\ to the certificates it trusts, on top of
rem truststore-paths: no keycloak.conf change is needed.
if not exist "%KC_HOME%\conf\truststores" mkdir "%KC_HOME%\conf\truststores"
for /l %%i in (1,1,%TRUSTSTORE_COUNT%) do call :install_truststore %%i || exit /b 1

rem One PEM file holds every /client-ca certificate: https-trust-store-file takes a single file.
rem Written before the build, which needs https-client-auth: it is a build option.
if "%CLIENT_CA_COUNT%"=="0" goto :client_ca_installed
set "CONF_FILE=%KC_HOME%\conf\keycloak.conf"
set "CLIENT_CA_PEM=%KC_HOME%\conf\client-ca.pem"
type nul >"%CLIENT_CA_PEM%" || (call :fail "Cannot create %CLIENT_CA_PEM%" & exit /b 1)
for /l %%i in (1,1,%CLIENT_CA_COUNT%) do call :append_client_ca %%i || exit /b 1
if not exist "%CONF_FILE%.orig" copy /y "%CONF_FILE%" "%CONF_FILE%.orig" >nul
>>"%CONF_FILE%" echo.
>>"%CONF_FILE%" echo # HTTPS client certificates (mutual TLS), added by deploy-keycloak-service.bat
>>"%CONF_FILE%" echo https-trust-store-file=${kc.home.dir}/conf/client-ca.pem
>>"%CONF_FILE%" echo https-client-auth=%CLIENT_AUTH%
if errorlevel 1 call :fail "Cannot update %CONF_FILE%" & exit /b 1
echo Client certificate CAs installed as conf\client-ca.pem, client authentication: %CLIENT_AUTH%
:client_ca_installed

if not defined MGMT_CLIENT_AUTH goto :mgmt_client_auth_installed
set "CONF_FILE=%KC_HOME%\conf\keycloak.conf"
if not exist "%CONF_FILE%.orig" copy /y "%CONF_FILE%" "%CONF_FILE%.orig" >nul
>>"%CONF_FILE%" echo.
>>"%CONF_FILE%" echo # Client authentication on the management interface, added by deploy-keycloak-service.bat
>>"%CONF_FILE%" echo https-management-client-auth=%MGMT_CLIENT_AUTH%
if errorlevel 1 call :fail "Cannot update %CONF_FILE%" & exit /b 1
echo Management interface client authentication: %MGMT_CLIENT_AUTH%
:mgmt_client_auth_installed

rem A runtime option: it can be changed later in keycloak.conf without rebuilding.
if not defined MGMT_PORT goto :mgmt_port_installed
set "CONF_FILE=%KC_HOME%\conf\keycloak.conf"
if not exist "%CONF_FILE%.orig" copy /y "%CONF_FILE%" "%CONF_FILE%.orig" >nul
>>"%CONF_FILE%" echo.
>>"%CONF_FILE%" echo # Management interface port, added by deploy-keycloak-service.bat
>>"%CONF_FILE%" echo http-management-port=%MGMT_PORT%
if errorlevel 1 call :fail "Cannot update %CONF_FILE%" & exit /b 1
echo Management interface port: %MGMT_PORT%
:mgmt_port_installed

rem A runtime option too.
if not defined HTTPS_PORT goto :https_port_installed
set "CONF_FILE=%KC_HOME%\conf\keycloak.conf"
if not exist "%CONF_FILE%.orig" copy /y "%CONF_FILE%" "%CONF_FILE%.orig" >nul
>>"%CONF_FILE%" echo.
>>"%CONF_FILE%" echo # HTTPS port, added by deploy-keycloak-service.bat
>>"%CONF_FILE%" echo https-port=%HTTPS_PORT%
if errorlevel 1 call :fail "Cannot update %CONF_FILE%" & exit /b 1
echo HTTPS port: %HTTPS_PORT%
:https_port_installed

set "CONF_FILE=%KC_HOME%\conf\keycloak.conf"
if defined SERVER_HOSTNAME call :append_conf "Hostname" "hostname=%SERVER_HOSTNAME%" || exit /b 1
if defined ENABLE_HTTP call :append_conf "Plain HTTP" "http-enabled=true" || exit /b 1
if defined HTTP_PORT call :append_conf "HTTP port" "http-port=%HTTP_PORT%" || exit /b 1
if defined PROXY_HEADERS call :append_conf "Reverse proxy headers" "proxy-headers=%PROXY_HEADERS%" || exit /b 1
if defined TRIAL call :append_conf "Trial setup, not for production: no fixed hostname" "hostname-strict=false" || exit /b 1
if defined TRIAL if not defined DB_VENDOR call :append_conf "Trial setup, not for production: the embedded database, in data\h2" "db=dev-file" || exit /b 1
rem Build options, which the build in bin\service.bat install reads.
if defined DB_VENDOR call :append_conf "Database" "db=%DB_VENDOR%" || exit /b 1
if defined DB_HOST call :append_conf "Database host" "db-url-host=%DB_HOST%" || exit /b 1
if defined DB_PORT call :append_conf "Database port" "db-url-port=%DB_PORT%" || exit /b 1
if defined DB_NAME call :append_conf "Database name" "db-url-database=%DB_NAME%" || exit /b 1
if not defined DB_VENDOR goto :db_installed
rem The URL, user name and password lines, written by :db_lines; type copies them byte for byte.
>>"%CONF_FILE%" echo.
>>"%CONF_FILE%" echo # Database connection, added by deploy-keycloak-service.bat
type "%DB_LINES%" >>"%CONF_FILE%"
if errorlevel 1 call :fail "Cannot update %CONF_FILE%" & exit /b 1
del /q "%DB_LINES%"
echo Database: %DB_VENDOR%
:db_installed
if defined HEALTH_ENABLED call :append_conf "Health checks, on the management interface" "health-enabled=true" || exit /b 1
if defined METRICS_ENABLED call :append_conf "Metrics, on the management interface" "metrics-enabled=true" || exit /b 1
if defined FEATURES call :append_conf "Features enabled" "features=%FEATURES%" || exit /b 1
if defined FEATURES_DISABLED call :append_conf "Features disabled" "features-disabled=%FEATURES_DISABLED%" || exit /b 1
if defined PROXY_TRUSTED call :append_conf "Reverse proxies whose headers are trusted" "proxy-trusted-addresses=%PROXY_TRUSTED%" || exit /b 1
if defined HOSTNAME_ADMIN call :append_conf "Address of the admin console" "hostname-admin=%HOSTNAME_ADMIN%" || exit /b 1
rem Read by the build too: providers and drivers, such as Oracle's JDBC driver, go in providers\.
for /l %%i in (1,1,%PROVIDER_COUNT%) do call :install_provider %%i || exit /b 1

rem --- Service: Keycloak's bin\service.bat, as Tomcat's ------------------------------------
rem Procrun goes into bin\ under service.bat's default names, with its licence and notice, which the
rem Apache License asks to travel with the binaries.
copy /y "%PROCRUN_SRV%" "%KC_HOME%\bin\keycloak.exe" >nul || (call :fail "Cannot copy prunsrv.exe into %KC_HOME%\bin" & exit /b 1)
copy /y "%PROCRUN_MGR%" "%KC_HOME%\bin\keycloakw.exe" >nul || (call :fail "Cannot copy prunmgr.exe into %KC_HOME%\bin" & exit /b 1)
copy /y "%WORK_DIR%\procrun\LICENSE.txt" "%KC_HOME%\bin\commons-daemon-LICENSE.txt" >nul
copy /y "%WORK_DIR%\procrun\NOTICE.txt" "%KC_HOME%\bin\commons-daemon-NOTICE.txt" >nul
copy /y "%SERVICE_BAT%" "%KC_HOME%\bin\service.bat" >nul || (call :fail "Cannot copy service.bat into %KC_HOME%\bin" & exit /b 1)
call :install_service || (call :fail "bin\service.bat could not install the service %SERVICE_NAME%." & exit /b 1)
rem Where service.bat left the executables: renamed after the service unless it is Keycloak.
set "PRUNSRV=%KC_HOME%\bin\keycloak.exe"
set "PRUNMGR=%KC_HOME%\bin\keycloakw.exe"
if /i not "%SERVICE_NAME%"=="Keycloak" set "PRUNSRV=%KC_HOME%\bin\%SERVICE_NAME%.exe" & set "PRUNMGR=%KC_HOME%\bin\%SERVICE_NAME%w.exe"
set "CREATED_HOME="
call :cleanup
set "LOG_DIR=%KC_HOME%\data\log"
rem Before the first start: Keycloak then creates the master realm with this administrator.
set "ADMIN_CREATED="
if defined ADMIN_USER call :bootstrap_admin

rem The service is installed by now: a rule that cannot be made is reported, not rolled back.
if defined FIREWALL_HTTPS call :open_firewall "Keycloak %SERVICE_NAME% HTTPS" %HTTPS_PORT_USED%
if defined FIREWALL_MGMT call :open_firewall "Keycloak %SERVICE_NAME% management" %MGMT_PORT_USED%
if defined FIREWALL_HTTP call :open_firewall "Keycloak %SERVICE_NAME% HTTP" %HTTP_PORT_USED%
if defined RECOVERY call :set_recovery

echo.
echo Service %SERVICE_NAME% installed: Keycloak %KC_VERSION% in %KC_HOME%
if "%STARTUP%"=="auto" echo It starts automatically with Windows.
if "%STARTUP%"=="delayed" echo It starts automatically with Windows, after the other automatic services.
if "%STARTUP%"=="manual" echo It starts only when started by hand: sc start %SERVICE_NAME%
if not defined START_SERVICE goto :report_not_started

call :start_service
if errorlevel 3 goto :report_still_starting
if errorlevel 1 goto :report_start_failed
if defined ADMIN_CREATED goto :report_running_admin
echo Keycloak is running. If it has no administrator yet, stop the service, then create one:
echo   sc stop %SERVICE_NAME%
echo   "%KC_HOME%\bin\kc.bat" bootstrap-admin user --optimized
echo   sc start %SERVICE_NAME%
goto :report_running_trial
:report_running_admin
echo Keycloak is running, with the temporary administrator %ADMIN_USER%: log in with it, then
echo create a permanent administrator, as the admin console asks.
:report_running_trial
call :report_trial
call :report_paths
exit /b 0

rem In a trial setup, says where the admin console is, and that it is not for production.
:report_trial
if not defined TRIAL exit /b 0
echo.
if defined DB_VENDOR echo TRIAL SETUP, NOT FOR PRODUCTION: plain HTTP, no fixed hostname.
if not defined DB_VENDOR echo TRIAL SETUP, NOT FOR PRODUCTION: plain HTTP, no fixed hostname, embedded database.
echo   Admin console, from this server: http://localhost:%HTTP_PORT_USED%/admin
echo   For production, deploy again with /conf, and /cert and /key or /keystore: see /?.
exit /b 0

:report_still_starting
echo WARNING: the service is running, but Keycloak has not logged that it started after
echo %START_TIMEOUT% seconds. Check the logs below.
call :report_paths
exit /b 0

:report_start_failed
echo.
echo ERROR: Keycloak stopped while starting. Last lines of its logs: 1>&2
powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-ChildItem -Path '%LOG_DIR%\%SERVICE_NAME%-std*.log' | ForEach-Object { '--- ' + $_.Name; Get-Content -Tail 15 -LiteralPath $_.FullName }" 1>&2
echo. 1>&2
if defined KC_CONF echo Fix "%KC_HOME%\conf\keycloak.conf", copied from %KC_CONF%. If you change a 1>&2
if defined KC_CONF echo build option, run "%KC_HOME%\bin\kc.bat" build. Then: sc start %SERVICE_NAME% 1>&2
if defined KC_CONF goto :report_start_failed_paths
echo With the keycloak.conf from the zip this is expected: a production Keycloak needs at least 1>&2
echo a hostname and HTTPS. Follow these steps, then start the service again. 1>&2
call :report_steps
:report_start_failed_paths
call :report_paths
exit /b 3

:report_not_started
if defined TRIAL echo It is not started yet: start it with  sc start %SERVICE_NAME%
if defined TRIAL call :report_trial
if defined TRIAL call :report_paths
if defined TRIAL exit /b 0
echo It is not started yet. Before starting it:
call :report_steps
call :report_paths
exit /b 0

:report_steps
echo.
echo   1. Configure "%KC_HOME%\conf\keycloak.conf": at least hostname and HTTPS
echo      (https-certificate-file and https-certificate-key-file), and the database (db, db-url,
echo      db-username, db-password). Without a db option, Keycloak uses a local H2 database,
echo      which is not meant for production.
echo   2. If you changed a build option (db, features, health-enabled, metrics-enabled...), rebuild:
echo        "%KC_HOME%\bin\kc.bat" build
if defined ADMIN_CREATED echo   3. Start the service:   sc start %SERVICE_NAME%
if defined ADMIN_CREATED exit /b 0
echo   3. Create the first administrator; it asks for the password:
echo        "%KC_HOME%\bin\kc.bat" bootstrap-admin user --optimized
echo   4. Start the service:   sc start %SERVICE_NAME%
exit /b 0

:report_paths
echo.
echo Logs: "%LOG_DIR%"  (procrun.*.log, %SERVICE_NAME%-stdout.*.log, %SERVICE_NAME%-stderr.*.log)
echo Settings (heap, JVM options, account): "%PRUNMGR%"
echo Service commands, as with Tomcat: "%KC_HOME%\bin\service.bat" install^|remove %SERVICE_NAME%
exit /b 0


rem --- Subroutines -------------------------------------------------------------

:usage
echo Deploys Keycloak from its zip as a Windows service run by Apache Commons Daemon procrun.
echo.
echo Usage, as Administrator:
echo   %SCRIPT_NAME% [/conf FILE] [/cert FILE /key FILE] [/keystore FILE]
echo       [/truststore FILE]... [/client-ca FILE]... [/client-auth MODE]
echo       [/management-client-auth MODE] [/management-port PORT] [/https-port PORT]
echo       [/firewall] [/firewall-management] [/firewall-http] [/hostname NAME]
echo       [/http-enabled] [/http-port PORT] [/proxy-headers MODE] [/java-home DIR]
echo       [/hostname-admin URL] [/proxy-trusted-addresses "LIST"]
echo       [/db VENDOR [/db-url URL ^| /db-host HOST /db-port PORT /db-name NAME] [/db-username USER]]
echo       [/admin-user NAME] [/health-enabled] [/metrics-enabled] [/features "LIST"]
echo       [/features-disabled "LIST"] [/provider FILE]...
echo       [/heap-min MB] [/heap-max MB] [/startup MODE] [/recovery] [/nostart]
echo       KEYCLOAK_ZIP PROCRUN_ZIP [INSTALL_ROOT] [SERVICE_NAME]
echo.
echo   /conf FILE    keycloak.conf to install in place of the zip's, before 'kc.bat build'
echo   /cert FILE    HTTPS certificate, or certificate chain, in PEM format
echo   /key FILE     its private key, in PEM format; /cert and /key go together
echo   /keystore FILE  HTTPS keystore instead of /cert and /key: .p12, .pfx or .jks. Its password
echo                 comes from KC_HTTPS_KEY_STORE_PASSWORD if set, else from a prompt.
echo   /truststore FILE  PEM certificate(s) to trust for outgoing connections; repeatable
echo   /client-ca FILE  PEM certificate(s) of the CAs of accepted HTTPS client certificates
echo                 (mutual TLS); repeatable
echo   /client-auth MODE  request (default with /client-ca) or required
echo   /management-client-auth MODE  none, request or required on the management interface;
echo                 inherited from /client-auth if not given
echo   /management-port PORT  port of the management interface (default: 9000)
echo   /https-port PORT  HTTPS port (default: 8443)
echo   /firewall     opens the HTTPS port in Windows Firewall, for Keycloak only
echo   /firewall-management  opens the management port the same way
echo   /firewall-http  opens the HTTP port the same way; needs /http-enabled, or
echo                 http-enabled=true in /conf
echo   /hostname NAME  hostname, or URL, at which Keycloak is reached
echo   /http-enabled  enables plain HTTP, for instance behind a reverse proxy
echo   /http-port PORT  HTTP port (default: 8080)
echo   /proxy-headers MODE  forwarded or xforwarded, as sent by the reverse proxy
echo   /proxy-trusted-addresses "LIST"  addresses or CIDR ranges of the reverse proxies whose
echo                 headers are trusted, separated by commas; needs proxy headers
echo   /hostname-admin URL  separate URL of the admin console; needs the hostname as a URL
echo   /db VENDOR    database: postgres, mariadb, mysql, mssql or oracle. Oracle's JDBC driver
echo                 is not in Keycloak's zip: give it with /provider.
echo   /db-url URL   its JDBC URL, quoted; or /db-host, /db-port and /db-name, each optional
echo   /db-username USER  database user. Its password comes from KC_DB_PASSWORD if set, else
echo                 from a prompt. It is written to conf\keycloak.conf, which only
echo                 Administrators and the service account can read.
echo   /admin-user NAME  creates this temporary administrator before the first start. Its
echo                 password comes from KC_BOOTSTRAP_ADMIN_PASSWORD if set, else from a prompt.
echo   /health-enabled, /metrics-enabled  health checks and metrics on the management port
echo   /features "LIST", /features-disabled "LIST"  Keycloak features to turn on or off,
echo                 separated by commas, such as "token-exchange,admin-fine-grained-authz"
echo   /provider FILE  provider or driver .jar to copy into providers\; repeatable
echo   /java-home DIR  Java to use, instead of JAVA_HOME
echo   /heap-min MB, /heap-max MB  Java heap sizes (defaults: 64 and 512)
echo   /startup MODE  auto (default), delayed or manual
echo   /recovery     Windows restarts the service when it fails
echo   /nostart      install the service without starting it (it is started by default)
echo.
echo With none of /conf, /cert, /keystore and /hostname: a trial setup, plain HTTP on port 8080,
echo embedded database unless /db is given, not for production.
echo   KEYCLOAK_ZIP  keycloak-^<version^>.zip from https://www.keycloak.org/downloads
echo   PROCRUN_ZIP   commons-daemon-^<version^>-bin-windows.zip, from Apache Commons Daemon
echo                 (where to download both zips: README.txt)
echo   INSTALL_ROOT  folder that receives keycloak-^<version^> (default: %ProgramFiles%\Keycloak)
echo   SERVICE_NAME  service name, without spaces (default: Keycloak)
echo.
echo Requires a 64-bit Java %MIN_JAVA_VERSION% or later: JAVA_HOME, /java-home, or java on PATH.
exit /b 1

rem Checks that file %1, given with option %2, exists and holds the PEM marker %3 of a %~4.
:check_pem
if not exist "%~1" call :fail "%~2 file not found: %~1" & exit /b 1
if exist "%~1\" call :fail "%~2 needs a file, not a folder: %~1" & exit /b 1
findstr /c:%3 "%~1" >nul
if errorlevel 1 call :fail "%~1 is not a %~4 in PEM format, given with %~2." & exit /b 1
exit /b 0

rem Checks port %1, given with option %2: a port number, and not already set as option %3 in
rem the /conf file.
:check_port
call :is_port "%~1" || (call :fail "%~2 takes a port number from 1 to 65535, not %~1." & exit /b 1)
if not defined KC_CONF exit /b 0
findstr /r /i /c:"^ *%~3 *=" "%KC_CONF%" >nul
if not errorlevel 1 call :fail "%KC_CONF% already sets %~3: remove that line, or leave out %~2." & exit /b 1
exit /b 0

rem Runs 'bin\service.bat install' with this script's choices, given the way Tomcat's
rem service.bat takes them: environment variables. JRE_HOME is cleared, as service.bat would
rem prefer it to the JAVA_HOME this script checked.
:install_service
setlocal
set "KEYCLOAK_HOME=%KC_HOME%"
set "JRE_HOME="
set "SERVICE_STARTUP_MODE=%STARTUP%"
set "JvmMs=%HEAP_MIN%"
set "JvmMx=%HEAP_MAX%"
set "RENAME_ARG="
if /i not "%SERVICE_NAME%"=="Keycloak" set "RENAME_ARG=--rename"
call "%KC_HOME%\bin\service.bat" install %SERVICE_NAME% %RENAME_ARG%
exit /b %errorlevel%

rem Checks that variable %1, given with option %2, holds only characters of findstr class %3:
rem it is then safe to echo into keycloak.conf. %4 says what the option takes.
:check_value
set %~1 | findstr /r /x /c:"%~1=%~3%~3*" >nul
if errorlevel 1 call :fail "%~2 takes %~4." & exit /b 1
exit /b 0

rem Records /provider file %1 as PROVIDER_1, PROVIDER_2..., as :add_truststore does.
:add_provider
set /a "PROVIDER_COUNT+=1"
set "PROVIDER_%PROVIDER_COUNT%=%~1"
exit /b 0

rem Checks /provider file number %1: a jar.
:check_provider
call set "PROVIDER_FILE=%%PROVIDER_%~1%%"
if not exist "%PROVIDER_FILE%" call :fail "/provider file not found: %PROVIDER_FILE%" & exit /b 1
for %%f in ("%PROVIDER_FILE%") do if /i not "%%~xf"==".jar" call :fail "/provider takes a .jar file: %PROVIDER_FILE%" & exit /b 1
exit /b 0

rem Copies /provider file number %1 into providers\, under its own name.
:install_provider
call set "PROVIDER_FILE=%%PROVIDER_%~1%%"
for %%f in ("%PROVIDER_FILE%") do set "PROVIDER_NAME=%%~nxf"
if exist "%KC_HOME%\providers\%PROVIDER_NAME%" call :fail "Two /provider files are named %PROVIDER_NAME%: rename one." & exit /b 1
copy /y "%PROVIDER_FILE%" "%KC_HOME%\providers\%PROVIDER_NAME%" >nul || (call :fail "Cannot copy %PROVIDER_FILE% into %KC_HOME%\providers" & exit /b 1)
echo Provider installed: providers\%PROVIDER_NAME%
exit /b 0

rem Writes the db-url, db-username and db-password lines into the work folder, with the password
rem from KC_DB_PASSWORD, else from a hidden prompt; a password is asked only with /db-username.
rem PowerShell does it all: neither value meets cmd's parsing. Keycloak reads them once, so \ and
rem $ are doubled; a \ before a $ and edge spaces cannot be written, and are refused.
:db_lines
set "DB_LINES=%WORK_DIR%\db.conf"
setlocal
set "KCSS_DB_LINES=%DB_LINES%"
set "PS_DB=$ErrorActionPreference = 'Stop'; $lines = @(); $u = $env:KCSS_DB_URL; $n = $env:KCSS_DB_USERNAME; $p = $null; if ($n) { $p = $env:KC_DB_PASSWORD; if (-not $p) { $s = Read-Host -AsSecureString -Prompt ('Password of the database user ' + $n); $p = [Runtime.InteropServices.Marshal]::PtrToStringBSTR([Runtime.InteropServices.Marshal]::SecureStringToBSTR($s)) }; if (-not $p) { exit 2 } };"
set "PS_DB_CHECK=foreach ($v in @($u, $n, $p)) { if ($v) { if ($v.Contains('\$')) { exit 3 }; if ($v -ne $v.Trim()) { exit 5 } } };"
set "PS_DB_WRITE=function Esc($v) { $v.Replace('\', '\\').Replace('$', '$$') }; if ($u) { $lines += 'db-url=' + (Esc $u) }; if ($n) { $lines += 'db-username=' + (Esc $n); $lines += 'db-password=' + (Esc $p) }; $nl = [Environment]::NewLine; [IO.File]::WriteAllText($env:KCSS_DB_LINES, ($lines -join $nl) + $nl, (New-Object Text.UTF8Encoding $false)); exit 0"
powershell -NoProfile -ExecutionPolicy Bypass -Command "%PS_DB% %PS_DB_CHECK% %PS_DB_WRITE%"
set "DB_CHECK=%errorlevel%"
endlocal & set "DB_CHECK=%DB_CHECK%"
if "%DB_CHECK%"=="0" exit /b 0
if "%DB_CHECK%"=="2" call :fail "No database password given." & exit /b 1
if "%DB_CHECK%"=="3" call :fail "The database URL, user name or password holds a backslash just before a dollar sign, which Keycloak cannot read back from keycloak.conf." & exit /b 1
if "%DB_CHECK%"=="5" call :fail "The database URL, user name or password starts or ends with a space, which Keycloak drops when reading keycloak.conf." & exit /b 1
call :fail "Could not read the database password. Without a console, set KC_DB_PASSWORD." & exit /b 1

rem Creates the temporary administrator ADMIN_USER with 'kc.bat bootstrap-admin user', before the
rem first start. Its password comes from KC_BOOTSTRAP_ADMIN_PASSWORD, Keycloak's own variable,
rem passed on under another name, else from Keycloak's prompt. Every KC_ variable is cleared, as for
rem the build: Keycloak reads them as options. Delayed expansion copies the password without
rem parsing it. A failure is reported, not rolled back: the service is installed.
:bootstrap_admin
echo Creating the temporary administrator %ADMIN_USER%...
setlocal EnableDelayedExpansion
set "KCSS_ADMIN_PASSWORD=!KC_BOOTSTRAP_ADMIN_PASSWORD!"
setlocal DisableDelayedExpansion
set "BOOTSTRAP_KC_BAT=%KC_HOME%\bin\kc.bat"
set "PASSWORD_ARGS="
if defined KCSS_ADMIN_PASSWORD set "PASSWORD_ARGS=--password:env KCSS_ADMIN_PASSWORD --no-prompt"
for /f "delims==" %%v in ('set KC_ 2^>nul') do set "%%v="
call "%BOOTSTRAP_KC_BAT%" bootstrap-admin user --username %ADMIN_USER% %PASSWORD_ARGS% --optimized
set "BOOTSTRAP_RESULT=%errorlevel%"
endlocal & endlocal & set "BOOTSTRAP_RESULT=%BOOTSTRAP_RESULT%"
if "%BOOTSTRAP_RESULT%"=="0" set "ADMIN_CREATED=1"
if "%BOOTSTRAP_RESULT%"=="0" echo Temporary administrator %ADMIN_USER% created.
if not "%BOOTSTRAP_RESULT%"=="0" echo WARNING: kc.bat bootstrap-admin failed: create the administrator later, as below. 1>&2
exit /b 0

rem Fails if the /conf file already sets option %1, which option %2 of this script sets.
:check_conf_unset
if not defined KC_CONF exit /b 0
findstr /r /i /c:"^ *%~1 *=" "%KC_CONF%" >nul
if not errorlevel 1 call :fail "%KC_CONF% already sets %~1: remove that line, or leave out %~2." & exit /b 1
exit /b 0

rem Appends line %2 to CONF_FILE, under the comment %1, keeping the zip's keycloak.conf as .orig.
:append_conf
if not exist "%CONF_FILE%.orig" copy /y "%CONF_FILE%" "%CONF_FILE%.orig" >nul
>>"%CONF_FILE%" echo.
>>"%CONF_FILE%" echo # %~1, added by deploy-keycloak-service.bat
>>"%CONF_FILE%" echo %~2
if errorlevel 1 call :fail "Cannot update %CONF_FILE%" & exit /b 1
exit /b 0

rem Returns 0 if %1 is a size in MB from 1 to 999999, else 1, silently.
:is_size
echo %~1| findstr /r /x "[1-9][0-9]*" >nul
if errorlevel 1 exit /b 1
set "SIZE_TO_CHECK=%~1"
if not "%SIZE_TO_CHECK:~6%"=="" exit /b 1
exit /b 0

rem Makes Windows restart the service when it fails: when its process dies, or when Keycloak
rem exits with an error, which procrun reports as a service-specific error (hence failureflag).
rem The failure count resets after a day; a clean stop is no failure. sc output is localized,
rem so only its exit codes are read.
:set_recovery
sc failure "%SERVICE_NAME%" reset= 86400 actions= restart/60000/restart/60000/restart/300000 >nul
if errorlevel 1 echo WARNING: could not set the recovery actions of %SERVICE_NAME%. 1>&2
if errorlevel 1 exit /b 1
sc failureflag "%SERVICE_NAME%" 1 >nul
if errorlevel 1 echo WARNING: could not make %SERVICE_NAME% restart when Keycloak exits with an error. 1>&2
if errorlevel 1 exit /b 1
echo Recovery: Windows restarts %SERVICE_NAME% 1 minute after each of its first two failures of the day, then 5 minutes after each further one.
exit /b 0

rem Service names become file names, bin\<name>.exe, and unquoted arguments: letters, digits, dots,
rem dashes and underscores only, and not the name of a bin\ script that the .exe would shadow.
:check_service_name
set SERVICE_NAME | findstr /r /x /c:"SERVICE_NAME=[A-Za-z0-9_.-][A-Za-z0-9_.-]*" >nul
if errorlevel 1 call :fail "The service name may hold letters, digits, dots, dashes and underscores only." & exit /b 1
for %%n in (kc kcadm kcreg service) do if /i "%SERVICE_NAME%"=="%%n" call :fail "The service name %SERVICE_NAME% would shadow bin\%%n.bat: choose another." & exit /b 1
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

rem Returns 0 if %1 is a port number from 1 to 65535, else 1, silently. Digits only, no leading
rem zero, at most 5 digits: only then can the range test compare numbers.
:is_port
echo %~1| findstr /r /x "[1-9][0-9]*" >nul
if errorlevel 1 exit /b 1
set "PORT_TO_CHECK=%~1"
if not "%PORT_TO_CHECK:~5%"=="" exit /b 1
if %PORT_TO_CHECK% GTR 65535 exit /b 1
exit /b 0

rem Sets variable %3 to the value of option %2 in keycloak.conf file %1, if the file sets it, the
rem last time, as Keycloak reads it; spaces removed. Leaves %3 alone otherwise.
:conf_value
for /f "tokens=1,* delims==" %%a in ('findstr /r /i /c:"^ *%~2 *=" "%~1"') do set "%~3=%%b"
call set "CONF_VALUE=%%%~3%%"
set "%~3=%CONF_VALUE: =%"
exit /b 0

rem Creates the inbound firewall rule %1 for TCP port %2, for the service's program only,
rem replacing a rule of that name left by an earlier install. netsh's output is localized, so
rem only its exit code is read.
:open_firewall
netsh advfirewall firewall delete rule name="%~1" >nul 2>&1
netsh advfirewall firewall add rule name="%~1" dir=in action=allow protocol=TCP localport=%~2 program="%PRUNSRV%" enable=yes profile=any >nul
if errorlevel 1 echo WARNING: could not create the firewall rule %~1 for port %~2. 1>&2
if errorlevel 1 exit /b 1
echo Firewall: port %~2 open for Keycloak (rule: %~1)
exit /b 0

rem Records /truststore file %1 as TRUSTSTORE_1, TRUSTSTORE_2...: one variable each, so that
rem paths with spaces or parentheses need no quoting rules.
:add_truststore
set /a "TRUSTSTORE_COUNT+=1"
set "TRUSTSTORE_%TRUSTSTORE_COUNT%=%~1"
exit /b 0

rem Checks /truststore file number %1.
:check_truststore
call set "TRUSTSTORE_FILE=%%TRUSTSTORE_%~1%%"
call :check_certificates "%TRUSTSTORE_FILE%" /truststore
exit /b %errorlevel%

rem Checks that file %1, given with option %2, holds PEM certificates. Keycloak also reads
rem PKCS12 truststores, but silently skips one that has a password, as keytool always makes them.
:check_certificates
for %%f in ("%~1") do set "CERT_FILE_EXT=%%~xf"
set "CERT_FILE_IS_STORE="
for %%x in (.p12 .pfx .pkcs12 .jks) do if /i "%CERT_FILE_EXT%"=="%%x" set "CERT_FILE_IS_STORE=1"
if not defined CERT_FILE_IS_STORE goto :check_certificates_pem
call :fail "%~1 is a keystore; %~2 takes its certificates in PEM format."
echo Export each with: keytool -exportcert -rfc -alias ALIAS -keystore FILE -file CA.pem 1>&2
exit /b 1
:check_certificates_pem
call :check_pem "%~1" %2 "BEGIN CERTIFICATE" "certificate" && exit /b 0
echo A DER certificate converts to PEM with: certutil -encode CA.cer CA.pem 1>&2
exit /b 1

rem Records /client-ca file %1 as CLIENT_CA_1, CLIENT_CA_2..., as :add_truststore does.
:add_client_ca
set /a "CLIENT_CA_COUNT+=1"
set "CLIENT_CA_%CLIENT_CA_COUNT%=%~1"
exit /b 0

rem Checks /client-ca file number %1.
:check_client_ca
call set "CLIENT_CA_FILE=%%CLIENT_CA_%~1%%"
call :check_certificates "%CLIENT_CA_FILE%" /client-ca
exit /b %errorlevel%

rem Appends /client-ca file number %1 to CLIENT_CA_PEM, then a line break, in case the file
rem does not end with one: PEM blocks must start on their own line.
:append_client_ca
call set "CLIENT_CA_FILE=%%CLIENT_CA_%~1%%"
type "%CLIENT_CA_FILE%" >>"%CLIENT_CA_PEM%" || (call :fail "Cannot copy %CLIENT_CA_FILE% into %CLIENT_CA_PEM%" & exit /b 1)
>>"%CLIENT_CA_PEM%" echo.
exit /b 0

rem Copies /truststore file number %1 into conf\truststores\, under its own name.
:install_truststore
call set "TRUSTSTORE_FILE=%%TRUSTSTORE_%~1%%"
for %%f in ("%TRUSTSTORE_FILE%") do set "TRUSTSTORE_NAME=%%~nxf"
if exist "%KC_HOME%\conf\truststores\%TRUSTSTORE_NAME%" call :fail "Two /truststore files are named %TRUSTSTORE_NAME%: rename one." & exit /b 1
copy /y "%TRUSTSTORE_FILE%" "%KC_HOME%\conf\truststores\%TRUSTSTORE_NAME%" >nul || (call :fail "Cannot copy %TRUSTSTORE_FILE% into %KC_HOME%\conf\truststores" & exit /b 1)
echo Trusted certificate installed: conf\truststores\%TRUSTSTORE_NAME%
exit /b 0

rem Gets the keystore password (KC_HTTPS_KEY_STORE_PASSWORD, else a hidden prompt), checks that it
rem opens the keystore with keytool, and writes the main and management password lines into the
rem work folder. PowerShell does it all: the password never meets cmd's parsing or a command line.
rem Keycloak reads the value twice, so \ is doubled and $ quadrupled; a \ before a $ and edge
rem spaces cannot be written, and are refused. See the project's README.md, "Details and limits".
rem keytool runs with -nowarn, and its stderr is not fatal: Windows PowerShell 5.1 makes it errors.
:keystore_password
set "KEYTOOL=%JAVA_HOME%\bin\keytool.exe"
if not exist "%KEYTOOL%" call :fail "No %KEYTOOL%: it is needed to check the keystore password." & exit /b 1
set "KEYSTORE_PASSWORD_LINE=%WORK_DIR%\keystore-password.conf"
set "KC_INSTALL_KEYTOOL=%KEYTOOL%"
set "KC_INSTALL_KEYSTORE=%KC_KEYSTORE%"
set "KC_INSTALL_KEYSTORE_TYPE=%KEYSTORE_TYPE%"
set "KC_INSTALL_OUTPUT=%KEYSTORE_PASSWORD_LINE%"
set "PS_READ=$p = $env:KC_HTTPS_KEY_STORE_PASSWORD; if (-not $p) { $s = Read-Host -AsSecureString -Prompt 'Password of the keystore'; $p = [Runtime.InteropServices.Marshal]::PtrToStringBSTR([Runtime.InteropServices.Marshal]::SecureStringToBSTR($s)) }; if (-not $p) { exit 2 };"
set "PS_CHECK=if ($p.Contains('\$')) { exit 3 }; if ($p -ne $p.Trim()) { exit 5 }; $env:KC_INSTALL_STOREPASS = $p; $ErrorActionPreference = 'Continue'; & $env:KC_INSTALL_KEYTOOL -list -nowarn -keystore $env:KC_INSTALL_KEYSTORE -storetype $env:KC_INSTALL_KEYSTORE_TYPE -storepass:env KC_INSTALL_STOREPASS *> $null; $code = $LASTEXITCODE; $ErrorActionPreference = 'Stop'; if ($code -ne 0) { exit 4 };"
set "PS_WRITE=$e = $p.Replace('\', '\\').Replace('$', '$$$$'); $n = [Environment]::NewLine; [IO.File]::WriteAllText($env:KC_INSTALL_OUTPUT, 'https-key-store-password=' + $e + $n + 'https-management-key-store-password=' + $e + $n, (New-Object Text.UTF8Encoding $false)); exit 0"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference = 'Stop'; %PS_READ% %PS_CHECK% %PS_WRITE%"
set "KEYSTORE_CHECK=%errorlevel%"
set "KC_INSTALL_KEYTOOL="
set "KC_INSTALL_KEYSTORE="
set "KC_INSTALL_KEYSTORE_TYPE="
set "KC_INSTALL_OUTPUT="
if "%KEYSTORE_CHECK%"=="0" echo Keystore password checked: it opens %KC_KEYSTORE%.
if "%KEYSTORE_CHECK%"=="0" exit /b 0
if "%KEYSTORE_CHECK%"=="2" call :fail "No keystore password given." & exit /b 1
if "%KEYSTORE_CHECK%"=="3" call :fail "The keystore password holds a backslash just before a dollar sign, which Keycloak cannot read back from keycloak.conf. Change it, with: keytool -storepasswd -keystore FILE" & exit /b 1
if "%KEYSTORE_CHECK%"=="5" call :fail "The keystore password starts or ends with a space, which Keycloak drops when reading keycloak.conf. Change it, with: keytool -storepasswd -keystore FILE" & exit /b 1
if "%KEYSTORE_CHECK%"=="4" call :fail "keytool cannot open %KC_KEYSTORE% as %KEYSTORE_TYPE% with that password." & exit /b 1
call :fail "Could not read the keystore password. Without a console, set KC_HTTPS_KEY_STORE_PASSWORD." & exit /b 1

rem Starts the service, then waits for Keycloak: procrun reports the service running as soon as
rem the JVM is up, while Keycloak takes several seconds more and may still fail, for instance on
rem missing configuration, and stop the service.
rem Returns 0 once Keycloak logged that it started, 1 if the service did not start or stopped,
rem 3 if it is still running without that log line after START_TIMEOUT seconds.
:start_service
echo Starting service %SERVICE_NAME%...
"%PRUNSRV%" //ES//%SERVICE_NAME%
if errorlevel 1 exit /b 1
set /a "WAIT_LEFT=START_TIMEOUT"
:start_service_wait
rem ping waits about 2 seconds; 'timeout' fails when the script's input is redirected.
ping -n 3 127.0.0.1 >nul
findstr /m /c:") started in " "%LOG_DIR%\%SERVICE_NAME%-stdout.*.log" >nul 2>&1
if not errorlevel 1 exit /b 0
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
if %JAVA_MAJOR% LSS %MIN_JAVA_VERSION% call :fail "Java %JAVA_VERSION% found in %JAVA_HOME%; Keycloak needs Java %MIN_JAVA_VERSION% or later." & exit /b 1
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

rem Prints the error, removes this run's temporary folders, and the Keycloak folder this run
rem created if no service uses it yet. The caller then exits.
:fail
echo.
rem Messages must not hold redirection or pipe characters, nor quotes: echo would parse them.
echo ERROR: %~1 1>&2
call :cleanup
if not defined CREATED_HOME exit /b 1
echo Removing %KC_HOME% 1>&2
rd /s /q "%KC_HOME%"
exit /b 1

:cleanup
if defined WORK_DIR if exist "%WORK_DIR%" rd /s /q "%WORK_DIR%"
if defined EXTRACT_DIR if exist "%EXTRACT_DIR%" rd /s /q "%EXTRACT_DIR%"
exit /b 0
