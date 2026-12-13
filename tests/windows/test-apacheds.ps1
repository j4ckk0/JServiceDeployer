# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 j4ckk0
# Windows CI test of deploy-apacheds-service.bat, run by .github/workflows/windows-deployers.yml on a
# GitHub-hosted Windows runner, as administrator. It deploys from this project's release zip, as a
# user would, then checks LDAP, a stop and start, and the removal.
# Usage: test-apacheds.ps1 -Version VERSION -ReleaseZip ZIP -Downloads DIR -Logs DIR
param(
    [Parameter(Mandatory)] [string] $Version,
    [Parameter(Mandatory)] [string] $ReleaseZip,
    [Parameter(Mandatory)] [string] $Downloads,
    [Parameter(Mandatory)] [string] $Logs
)
. "$PSScriptRoot\ci-helpers.ps1"
$script:LogsDir = $Logs
New-Item -ItemType Directory -Force -Path $Logs | Out-Null
Add-Type -AssemblyName System.DirectoryServices.Protocols

$ApacheDsVersion = $Version
$AdminDn = 'uid=admin,ou=system'
# Test-only credentials, on a throwaway runner. Characters that cmd treats specially.
$AdminPassword = 'N3w $ecret, "ok" &%!x'
$KeystorePassword = 'Ks p$ss&%!2'
if (-not $env:JAVA_HOME_21_X64) { Fail 'The runner has no JAVA_HOME_21_X64' }
$env:JAVA_HOME = $env:JAVA_HOME_21_X64

$zips = Get-ProductDownloads 'apacheds' $Version $Downloads
$apacheDsZip = $zips.Zip
$procrunZip = $zips.Procrun
$release = Expand-Release $ReleaseZip (Join-Path $env:RUNNER_TEMP 'release-apacheds')
$deployer = Join-Path $release 'deploy-apacheds-service.bat'

function New-Ldap([int] $Port) {
    $connection = New-Object System.DirectoryServices.Protocols.LdapConnection (New-Object System.DirectoryServices.Protocols.LdapDirectoryIdentifier('127.0.0.1', $Port))
    $connection.SessionOptions.ProtocolVersion = 3
    $connection.Timeout = [TimeSpan]::FromSeconds(20)
    return $connection
}

# True if the password binds, false if ApacheDS refuses it (invalid credentials); throws otherwise,
# so that an unreachable server is not taken for a refused password.
function Test-AdminBind([int] $Port, [string] $Password) {
    $connection = New-Ldap $Port
    $connection.AuthType = [System.DirectoryServices.Protocols.AuthType]::Basic
    try { $connection.Bind((New-Object System.Net.NetworkCredential($AdminDn, $Password))); return $true }
    catch [System.DirectoryServices.Protocols.LdapException] { if ($_.Exception.ErrorCode -eq 49) { return $false } throw }
    finally { $connection.Dispose() }
}

function Test-AnonymousSearch([int] $Port) {
    $connection = New-Ldap $Port
    $connection.AuthType = [System.DirectoryServices.Protocols.AuthType]::Anonymous
    try {
        $request = New-Object System.DirectoryServices.Protocols.SearchRequest('ou=system', '(objectClass=*)', [System.DirectoryServices.Protocols.SearchScope]::Base)
        $response = $connection.SendRequest($request)
        return $response.Entries.Count -gt 0
    } catch { return $false } finally { $connection.Dispose() }
}

# The subject of the certificate served on Port, whatever it is: the test checks which one it is.
function Get-ServedCertificate([int] $Port) {
    $client = New-Object System.Net.Sockets.TcpClient('127.0.0.1', $Port)
    try {
        $ssl = New-Object System.Net.Security.SslStream($client.GetStream(), $false, { $true })
        $ssl.AuthenticateAsClient('localhost')
        return $ssl.RemoteCertificate.Subject
    } finally { $client.Dispose() }
}

# Checks before anything is installed, one scenario each, so that one failure hides none of the others.
# The usage text: without arguments, as /? through call would show CALL's own help.
Invoke-Scenario 'usage text' {
    $result = Invoke-Bat $deployer @() -LogName 'apacheds-usage'
    Assert-Exit $result 1 'the deployer without arguments'
    Assert-Output $result 'Usage' 'the deployer without arguments'
}

# A port check, from deploy-common.bat: the shared subroutines are found and return their code.
Invoke-Scenario 'a check in deploy-common.bat, from the release' {
    $result = Invoke-Bat $deployer @('/ldap-port', '70000', $apacheDsZip, $procrunZip) -LogName 'apacheds-bad-port'
    Assert-Exit $result 1 '/ldap-port 70000'
    Assert-Output $result '/ldap-port takes a port number' '/ldap-port 70000'
}

Invoke-Scenario 'a check in deploy-common.bat, from the repository' {
    $repoDeployer = Join-Path $PSScriptRoot '..\..\scripts\windows\apacheds\deploy-apacheds-service.bat'
    $result = Invoke-Bat (Resolve-Path $repoDeployer).Path @('/heap-max', '0', $apacheDsZip, $procrunZip) -LogName 'apacheds-bad-heap-repository'
    Assert-Exit $result 1 '/heap-max 0, from the repository'
    Assert-Output $result '/heap-max takes a size' '/heap-max 0, from the repository'
}

Invoke-Scenario '/firewall without /admin-password' {
    $result = Invoke-Bat $deployer @('/firewall', $apacheDsZip, $procrunZip) -LogName 'apacheds-firewall-alone'
    Assert-Exit $result 1 '/firewall without /admin-password'
    Assert-Output $result '/firewall needs /admin-password' '/firewall without /admin-password'
}

$defaultHome = Join-Path ${env:ProgramFiles} "ApacheDS\apacheds-$ApacheDsVersion"
Invoke-Scenario 'default instance, as README.txt shows it' {
    $result = Invoke-Bat $deployer @($apacheDsZip, $procrunZip) -LogName 'apacheds-default-deploy'
    Assert-Exit $result 0 'the default deployment'
    Assert-Output $result 'ApacheDS zip: SHA-512 verified' 'the default deployment'
    Assert-Output $result 'NOT FOR PRODUCTION' 'the default deployment'
    Assert-ServiceRunning 'apacheds-default'
    if (-not (Test-AdminBind 10389 'secret')) { Fail 'The administrator does not bind with secret' }
    Restart-TestService 'apacheds-default'
    Wait-Until { Test-Port '127.0.0.1' 10389 } 120 'LDAP on port 10389 after a restart'
    Wait-Until { Test-AdminBind 10389 'secret' } 60 'an administrator bind after a restart'
    Remove-TestService "$defaultHome\bin\service.bat" 'apacheds-default' 'apacheds-default-remove'
    if (Get-Service -Name 'apacheds-default' -ErrorAction SilentlyContinue) { Fail 'The service apacheds-default is still there' }
} {
    Save-Logs "$defaultHome\instances\default\log" 'apacheds-default'
    Remove-TestService "$defaultHome\bin\service.bat" 'apacheds-default' 'apacheds-default-cleanup'
}

# An install folder with a space, another service name, and every option.
$optionsRoot = Join-Path $env:RUNNER_TEMP 'ads root'
$optionsHome = Join-Path $optionsRoot "apacheds-$ApacheDsVersion"
$ruleLdap = 'ApacheDS ApacheDSCI LDAP'
$ruleLdaps = 'ApacheDS ApacheDSCI LDAPS'
Invoke-Scenario 'ports, no anonymous access, LDAPS keystore, new password, firewall, recovery' {
    $keystore = Join-Path $env:RUNNER_TEMP 'ci-ldaps.p12'
    $ErrorActionPreference = 'Continue'
    & "$env:JAVA_HOME\bin\keytool.exe" -genkeypair -alias ldaps -keyalg RSA -keysize 2048 -dname 'CN=ci-ldaps' -validity 7 -storetype PKCS12 -keystore $keystore -storepass $KeystorePassword -keypass $KeystorePassword -noprompt 2>&1 | Out-Host
    $ErrorActionPreference = 'Stop'
    if ($LASTEXITCODE -ne 0) { Fail 'keytool could not create the test keystore' }

    $arguments = @('/ldap-port', '11389', '/ldaps-port', '11636', '/no-anonymous', '/keystore', $keystore,
        '/admin-password', '/firewall', '/firewall-ldaps', '/recovery', $apacheDsZip, $procrunZip, $optionsRoot, 'ApacheDSCI')
    $result = Invoke-Bat $deployer $arguments -Env @{ APACHEDS_ADMIN_PASSWORD = $AdminPassword; APACHEDS_KEYSTORE_PASSWORD = $KeystorePassword } -LogName 'apacheds-options-deploy'
    Assert-Exit $result 0 'the deployment with options'
    Assert-Output $result 'no longer accepts secret' 'the deployment with options'
    Assert-ServiceRunning 'ApacheDSCI'
    if (-not (Test-AdminBind 11389 $AdminPassword)) { Fail 'The new administrator password does not bind' }
    if (Test-AdminBind 11389 'secret') { Fail 'secret still binds' }
    if (Test-AnonymousSearch 11389) { Fail 'Anonymous searches are allowed' }
    $subject = Get-ServedCertificate 11636
    if ($subject -notmatch 'CN=ci-ldaps') { Fail "LDAPS serves $subject, not the given keystore's certificate" }
    if (Test-Port '127.0.0.1' 10389) { Fail 'Something still listens on the default LDAP port' }
    foreach ($rule in @($ruleLdap, $ruleLdaps)) {
        & netsh.exe advfirewall firewall show rule name="$rule" | Out-Null
        if ($LASTEXITCODE -ne 0) { Fail "No firewall rule $rule" }
    }
    Assert-Recovery 'ApacheDSCI'

    Restart-TestService 'ApacheDSCI'
    Wait-Until { Test-Port '127.0.0.1' 11389 } 120 'LDAP on port 11389 after a restart'
    Wait-Until { Test-AdminBind 11389 $AdminPassword } 60 'the new password after a restart'
    if (Test-AdminBind 11389 'secret') { Fail 'secret binds after a restart' }
    Remove-TestService "$optionsHome\bin\service.bat" 'ApacheDSCI' 'apacheds-options-remove'
    if (Get-Service -Name 'ApacheDSCI' -ErrorAction SilentlyContinue) { Fail 'The service ApacheDSCI is still there' }
} {
    Save-Logs "$optionsHome\instances\default\log" 'apacheds-options'
    Remove-TestService "$optionsHome\bin\service.bat" 'ApacheDSCI' 'apacheds-options-cleanup'
    # service.bat remove keeps the firewall rules, as documented: the test removes them.
    foreach ($rule in @($ruleLdap, $ruleLdaps)) { & netsh.exe advfirewall firewall delete rule name="$rule" | Out-Null }
}

Complete-Tests
