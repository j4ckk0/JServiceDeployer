# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 j4ckk0
# Helpers for the Windows CI tests of the deployers, dot-sourced by test-<product>.ps1. Windows
# PowerShell 5.1, as the deployers' own PowerShell code runs in it; ASCII only, as 5.1 reads a
# file without BOM in the ANSI code page.

$ErrorActionPreference = 'Stop'
$script:Failures = New-Object System.Collections.Generic.List[string]

function Write-Group([string] $Title) { Write-Host "::group::$Title" }
function Write-EndGroup { Write-Host '::endgroup::' }

# Fails the current scenario, with an annotation on the run's page.
function Fail([string] $Message) {
    Write-Host "::error::$Message"
    throw $Message
}

# Runs a scenario: a failure is recorded, then the next scenario runs. Cleanup always runs.
function Invoke-Scenario([string] $Name, [scriptblock] $Body, [scriptblock] $Cleanup) {
    Write-Host "=== Scenario: $Name"
    try { & $Body; Write-Host "PASS: $Name" }
    catch { $script:Failures.Add("$Name - $($_.Exception.Message)"); Write-Host "FAIL: $Name - $($_.Exception.Message)" }
    finally { if ($Cleanup) { try { & $Cleanup } catch { Write-Host "Cleanup of ${Name}: $($_.Exception.Message)" } } }
}

function Complete-Tests {
    if ($script:Failures.Count -eq 0) { Write-Host 'All scenarios passed.'; exit 0 }
    Write-Host "$($script:Failures.Count) scenario(s) failed:"
    $script:Failures | ForEach-Object { Write-Host "  $_" }
    exit 1
}

# Downloads Url into Folder, unless a previous run's cache has it; returns the file's path.
function Get-Download([string] $Url, [string] $Folder) {
    New-Item -ItemType Directory -Force -Path $Folder | Out-Null
    $path = Join-Path $Folder ([IO.Path]::GetFileName($Url))
    if (Test-Path -LiteralPath $path) { return $path }
    Write-Host "Downloading $Url"
    & curl.exe -fsSL --retry 3 -o "$path.part" $Url
    if ($LASTEXITCODE -ne 0) { Fail "Download failed: $Url" }
    Move-Item -LiteralPath "$path.part" -Destination $path
    return $path
}

# Procrun's zip, from the URL this repository pins; the deployer checks its SHA-512.
function Get-Procrun([string] $Folder) {
    $properties = Join-Path $PSScriptRoot '..\..\scripts\windows\procrun-release.properties'
    $url = (Get-Content -LiteralPath $properties | Where-Object { $_ -like 'PROCRUN_URL=*' }) -replace '^PROCRUN_URL=', ''
    if (-not $url) { Fail "No PROCRUN_URL in $properties" }
    return Get-Download $url $Folder
}

# The product's zip and its checksum file, from its publisher, and procrun's zip; the deployers
# check them. Returns the paths of the two zips the deployer takes.
function Get-ProductDownloads([string] $Product, [string] $Version, [string] $Folder) {
    switch ($Product) {
        'keycloak' { $url = "https://github.com/keycloak/keycloak/releases/download/$Version/keycloak-$Version.zip"; $checksum = "$url.sha1" }
        'apacheds' { $url = "https://archive.apache.org/dist/directory/apacheds/dist/$Version/apacheds-$Version.zip"; $checksum = "$url.sha512" }
        'activemq' { $url = "https://archive.apache.org/dist/activemq/$Version/apache-activemq-$Version-bin.zip"; $checksum = "$url.sha512" }
        default { Fail "Unknown product $Product" }
    }
    $zip = Get-Download $url $Folder
    $null = Get-Download $checksum $Folder
    return [pscustomobject]@{ Zip = $zip; Procrun = (Get-Procrun $Folder) }
}

# Unzips this project's release zip, built by the CI's first job, as a user would.
function Expand-Release([string] $Zip, [string] $Destination) {
    if (-not (Test-Path -LiteralPath $Zip)) { Fail "No release zip $Zip" }
    Expand-Archive -LiteralPath $Zip -DestinationPath $Destination -Force
    $folder = Get-ChildItem -LiteralPath $Destination -Directory | Select-Object -First 1
    $names = (Get-ChildItem -LiteralPath $folder.FullName -File).Name | Sort-Object
    Write-Host "Release $($folder.Name): $($names -join ', ')"
    return $folder.FullName
}

# Runs a .bat with the given arguments, from an elevated cmd.exe, as an administrator would. Its
# input is NUL, so that a prompt fails at once instead of hanging the run. Environment variables
# from Env are set for this run only. Returns the exit code and the output, which it also prints
# and saves into the logs folder as LogName.txt.
function Invoke-Bat([string] $Bat, [string[]] $Arguments, [hashtable] $Env = @{}, [string] $LogName) {
    $quoted = $Arguments | ForEach-Object { if ($_ -match '[\s&^]') { '"' + $_ + '"' } else { $_ } }
    $output = Join-Path $env:RUNNER_TEMP "$LogName.txt"
    $cmdFile = Join-Path $env:RUNNER_TEMP "$LogName.cmd"
    $line = '@call "' + $Bat + '" ' + ($quoted -join ' ') + ' <NUL >"' + $output + '" 2>&1'
    Set-Content -LiteralPath $cmdFile -Value @($line, '@exit /b %errorlevel%') -Encoding Ascii
    foreach ($name in $Env.Keys) { Set-Item -Path "Env:$name" -Value $Env[$name] }
    try {
        & $env:ComSpec /d /c $cmdFile
        $code = $LASTEXITCODE
    } finally {
        foreach ($name in $Env.Keys) { Remove-Item -Path "Env:$name" -ErrorAction SilentlyContinue }
    }
    $text = if (Test-Path -LiteralPath $output) { Get-Content -LiteralPath $output -Raw } else { '' }
    Write-Group "$LogName (exit code $code)"
    Write-Host $text
    Write-EndGroup
    if ($script:LogsDir) { Copy-Item -LiteralPath $output -Destination $script:LogsDir -Force }
    return [pscustomobject]@{ Code = $code; Output = [string]$text }
}

function Assert-Exit($Result, [int] $Expected, [string] $What) {
    if ($Result.Code -ne $Expected) { Fail "$What exited with $($Result.Code), not $Expected" }
}

function Assert-Output($Result, [string] $Pattern, [string] $What) {
    if ($Result.Output -notmatch $Pattern) { Fail "$What did not print '$Pattern'" }
}

# Waits until Condition returns true, polling every 2 seconds, for up to Seconds.
function Wait-Until([scriptblock] $Condition, [int] $Seconds, [string] $What) {
    $deadline = (Get-Date).AddSeconds($Seconds)
    $lastError = $null
    while ((Get-Date) -lt $deadline) {
        try { if (& $Condition) { return } } catch { $lastError = $_.Exception.Message }
        Start-Sleep -Seconds 2
    }
    if ($lastError) { Fail "Timed out after $Seconds s waiting for $What; last error: $lastError" }
    Fail "Timed out after $Seconds s waiting for $What"
}

function Test-Port([string] $HostName, [int] $Port) {
    $client = New-Object System.Net.Sockets.TcpClient
    try { $client.Connect($HostName, $Port); return $true } catch { return $false } finally { $client.Dispose() }
}

function Assert-ServiceRunning([string] $Name) {
    $service = Get-Service -Name $Name -ErrorAction SilentlyContinue
    if (-not $service) { Fail "No service $Name" }
    if ($service.Status -ne 'Running') { Fail "Service $Name is $($service.Status), not Running" }
}

# Stops the service and waits for it, as Windows does at shutdown; then starts it again.
function Restart-TestService([string] $Name, [int] $StopSeconds = 90) {
    Write-Host "Stopping $Name"
    & sc.exe stop $Name | Out-Null
    try { (Get-Service -Name $Name).WaitForStatus('Stopped', [TimeSpan]::FromSeconds($StopSeconds)) }
    catch { Fail "Service $Name did not stop within $StopSeconds s" }
    Write-Host "Starting $Name"
    Start-Service -Name $Name
    Assert-ServiceRunning $Name
}

function Assert-Recovery([string] $Name) {
    $failure = (& sc.exe qfailure $Name) -join "`n"
    if ($failure -notmatch 'RESTART') { Fail "Service $Name has no restart recovery action: $failure" }
}

# Removes the service with the product's bin\service.bat, as documented; sc.exe delete if that
# fails, so that the next scenario starts clean.
function Remove-TestService([string] $ServiceBat, [string] $Name, [string] $LogName) {
    if (-not (Get-Service -Name $Name -ErrorAction SilentlyContinue)) { return }
    if (Test-Path -LiteralPath $ServiceBat) {
        $result = Invoke-Bat $ServiceBat @('remove', $Name) -LogName $LogName
        if ($result.Code -ne 0) { Write-Host "::warning::service.bat remove $Name exited with $($result.Code)" }
    }
    if (Get-Service -Name $Name -ErrorAction SilentlyContinue) {
        & sc.exe stop $Name | Out-Null
        Start-Sleep -Seconds 5
        & sc.exe delete $Name | Out-Null
        Fail "service.bat remove left the service $Name"
    }
}

# Copies a product's log folder into the logs folder, which the workflow uploads.
function Save-Logs([string] $From, [string] $Name) {
    if ($script:LogsDir -and (Test-Path -LiteralPath $From)) {
        Copy-Item -LiteralPath $From -Destination (Join-Path $script:LogsDir $Name) -Recurse -Force
    }
}
