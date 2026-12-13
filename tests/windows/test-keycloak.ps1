# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 j4ckk0
# Windows CI test of deploy-keycloak-service.bat, run by .github/workflows/windows-deployers.yml on a
# GitHub-hosted Windows runner, as administrator. It deploys from this project's release zip, as a
# user would, then checks the running service, a stop and start, and the removal.
# Usage: test-keycloak.ps1 -Version VERSION -ReleaseZip ZIP -Downloads DIR -Logs DIR
param(
    [Parameter(Mandatory)] [string] $Version,
    [Parameter(Mandatory)] [string] $ReleaseZip,
    [Parameter(Mandatory)] [string] $Downloads,
    [Parameter(Mandatory)] [string] $Logs
)
. "$PSScriptRoot\ci-helpers.ps1"
$script:LogsDir = $Logs
New-Item -ItemType Directory -Force -Path $Logs | Out-Null

$KeycloakVersion = $Version
# Test-only credentials, on a throwaway runner. Characters that cmd and keycloak.conf treat specially.
$DbPassword = 'Db p$ss\w&%!1'
$AdminPassword = 'Adm1n $ecret&%!'
# Keycloak 26 needs Java 21; the runner's default JAVA_HOME is older.
if (-not $env:JAVA_HOME_21_X64) { Fail 'The runner has no JAVA_HOME_21_X64' }
$env:JAVA_HOME = $env:JAVA_HOME_21_X64

$zips = Get-ProductDownloads 'keycloak' $Version $Downloads
$keycloakZip = $zips.Zip
$procrunZip = $zips.Procrun
$release = Expand-Release $ReleaseZip (Join-Path $env:RUNNER_TEMP 'release-keycloak')
$deployer = Join-Path $release 'deploy-keycloak-service.bat'

function Get-Token([string] $User, [string] $Password) {
    $body = @{ grant_type = 'password'; client_id = 'admin-cli'; username = $User; password = $Password }
    $response = Invoke-RestMethod -Method Post -Uri 'http://localhost:8080/realms/master/protocol/openid-connect/token' -Body $body
    if (-not $response.access_token) { Fail "No access token for $User" }
}

function Test-Ready {
    $health = Invoke-RestMethod -Uri 'http://localhost:9000/health/ready'
    return $health.status -eq 'UP'
}

function Assert-CleanStop([string] $LogDir, [string] $Service) {
    $stopped = Get-ChildItem -Path (Join-Path $LogDir "$Service-stdout*.log") | Select-String -Pattern 'stopped in' -SimpleMatch
    if (-not $stopped) { Fail "Keycloak did not log that it stopped: no 'stopped in' in $LogDir\$Service-stdout*.log" }
}

# Checks before anything is installed, one scenario each, so that one failure hides none of the others.
# The usage text: without arguments, as /? through call would show CALL's own help.
Invoke-Scenario 'usage text' {
    $result = Invoke-Bat $deployer @() -LogName 'keycloak-usage'
    Assert-Exit $result 1 'the deployer without arguments'
    Assert-Output $result 'Usage' 'the deployer without arguments'
}

# A size check, from deploy-common.bat: the shared subroutines are found and return their code.
Invoke-Scenario 'a check in deploy-common.bat, from the release' {
    $result = Invoke-Bat $deployer @('/heap-max', '0', $keycloakZip, $procrunZip) -LogName 'keycloak-bad-heap'
    Assert-Exit $result 1 '/heap-max 0'
    Assert-Output $result '/heap-max takes a size' '/heap-max 0'
}

Invoke-Scenario 'a check in deploy-common.bat, from the repository' {
    $repoDeployer = Join-Path $PSScriptRoot '..\..\scripts\windows\keycloak\deploy-keycloak-service.bat'
    $result = Invoke-Bat (Resolve-Path $repoDeployer).Path @('/heap-max', '0', $keycloakZip, $procrunZip) -LogName 'keycloak-bad-heap-repository'
    Assert-Exit $result 1 '/heap-max 0, from the repository'
    Assert-Output $result '/heap-max takes a size' '/heap-max 0, from the repository'
}

Invoke-Scenario 'a release without deploy-common.bat' {
    $incomplete = Join-Path $env:RUNNER_TEMP 'release-keycloak-incomplete'
    New-Item -ItemType Directory -Force -Path $incomplete | Out-Null
    Get-ChildItem -LiteralPath $release -File | Where-Object Name -ne 'deploy-common.bat' | Copy-Item -Destination $incomplete
    $result = Invoke-Bat (Join-Path $incomplete 'deploy-keycloak-service.bat') @($keycloakZip, $procrunZip) -LogName 'keycloak-no-common'
    Assert-Exit $result 1 'a release without deploy-common.bat'
    Assert-Output $result 'deploy-common.bat is missing' 'a release without deploy-common.bat'
}

$trialHome = Join-Path ${env:ProgramFiles} "Keycloak\keycloak-$KeycloakVersion"
Invoke-Scenario 'trial setup, as README.txt shows it' {
    $result = Invoke-Bat $deployer @($keycloakZip, $procrunZip) -LogName 'keycloak-trial-deploy'
    Assert-Exit $result 0 'the trial deployment'
    Assert-Output $result 'Keycloak zip: SHA-1 verified' 'the trial deployment'
    Assert-Output $result 'TRIAL SETUP' 'the trial deployment'
    Assert-ServiceRunning 'Keycloak'
    Wait-Until { (Invoke-WebRequest -UseBasicParsing -Uri 'http://localhost:8080/realms/master').StatusCode -eq 200 } 120 'the master realm on port 8080'
    Restart-TestService 'Keycloak'
    Assert-CleanStop "$trialHome\data\log" 'Keycloak'
    Wait-Until { (Invoke-WebRequest -UseBasicParsing -Uri 'http://localhost:8080/realms/master').StatusCode -eq 200 } 180 'the master realm after a restart'
    Remove-TestService "$trialHome\bin\service.bat" 'Keycloak' 'keycloak-trial-remove'
    if (Get-Service -Name 'Keycloak' -ErrorAction SilentlyContinue) { Fail 'The service Keycloak is still there' }
} {
    Save-Logs "$trialHome\data\log" 'keycloak-trial'
    Remove-TestService "$trialHome\bin\service.bat" 'Keycloak' 'keycloak-trial-cleanup'
}

# An install folder with a space, another service name, and options that need a real database.
$optionsRoot = Join-Path $env:RUNNER_TEMP 'kc root'
$optionsHome = Join-Path $optionsRoot "keycloak-$KeycloakVersion"
Invoke-Scenario 'PostgreSQL, first administrator, health, metrics, recovery, delayed start' {
    # The runner's PostgreSQL, disabled by default; user postgres, password root.
    $pg = Get-Service -Name 'postgresql*' | Select-Object -First 1
    if (-not $pg) { Fail 'The runner has no PostgreSQL service' }
    Set-Service -Name $pg.Name -StartupType Manual
    Start-Service -Name $pg.Name
    $sql = Join-Path $env:RUNNER_TEMP 'keycloak-db.sql'
    Set-Content -LiteralPath $sql -Encoding Ascii -Value @(
        "CREATE USER keycloak PASSWORD '$DbPassword';",
        'CREATE DATABASE keycloak OWNER keycloak;')
    $env:PGPASSWORD = 'root'
    & "$env:PGBIN\psql.exe" -h 127.0.0.1 -U postgres -v ON_ERROR_STOP=1 -f $sql
    if ($LASTEXITCODE -ne 0) { Fail 'Cannot create the keycloak database' }

    $arguments = @('/db', 'postgres', '/db-host', '127.0.0.1', '/db-name', 'keycloak', '/db-username', 'keycloak',
        '/admin-user', 'ciadmin', '/health-enabled', '/metrics-enabled', '/recovery', '/startup', 'delayed',
        $keycloakZip, $procrunZip, $optionsRoot, 'KeycloakCI')
    $result = Invoke-Bat $deployer $arguments -Env @{ KC_DB_PASSWORD = $DbPassword; KC_BOOTSTRAP_ADMIN_PASSWORD = $AdminPassword } -LogName 'keycloak-options-deploy'
    Assert-Exit $result 0 'the deployment with options'
    Assert-Output $result 'Temporary administrator ciadmin created' 'the deployment with options'
    Assert-ServiceRunning 'KeycloakCI'
    Wait-Until { Test-Ready } 180 'health/ready on port 9000'
    Get-Token 'ciadmin' $AdminPassword
    # Saved to a file and searched there: PowerShell 5.1 gives the content of a type it does not know
    # as text, such as the metrics format, as bytes. The file is kept with the logs.
    $metricsFile = Join-Path $Logs 'keycloak-options-metrics.txt'
    Invoke-WebRequest -UseBasicParsing -Uri 'http://localhost:9000/metrics' -OutFile $metricsFile
    if (-not (Select-String -LiteralPath $metricsFile -Pattern 'jvm_' -SimpleMatch -Quiet)) { Fail "No JVM metrics on port 9000: see $metricsFile" }
    # Keycloak's tables are in PostgreSQL, so it used the external database.
    # The whole output first: Select-Object -First in the pipeline would stop psql, and its exit code.
    $output = & "$env:PGBIN\psql.exe" -h 127.0.0.1 -U postgres -d keycloak -t -A -c 'SELECT count(*) FROM realm'
    $psqlCode = $LASTEXITCODE
    $realms = "$($output | Select-Object -First 1)".Trim()
    if ($psqlCode -ne 0) { Fail "psql exited with $psqlCode reading the realms: $output" }
    if ([int]$realms -lt 1) { Fail "No realm in PostgreSQL: $realms" }
    Assert-Recovery 'KeycloakCI'
    $config = (& sc.exe qc 'KeycloakCI') -join "`n"
    if ($config -notmatch 'DELAYED') { Fail "KeycloakCI is not a delayed automatic start: $config" }

    Restart-TestService 'KeycloakCI'
    Assert-CleanStop "$optionsHome\data\log" 'KeycloakCI'
    Wait-Until { Test-Ready } 180 'health/ready after a restart'
    Get-Token 'ciadmin' $AdminPassword
    Remove-TestService "$optionsHome\bin\service.bat" 'KeycloakCI' 'keycloak-options-remove'
    if (Get-Service -Name 'KeycloakCI' -ErrorAction SilentlyContinue) { Fail 'The service KeycloakCI is still there' }
} {
    Save-Logs "$optionsHome\data\log" 'keycloak-options'
    Remove-TestService "$optionsHome\bin\service.bat" 'KeycloakCI' 'keycloak-options-cleanup'
}

Complete-Tests
