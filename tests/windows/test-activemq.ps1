# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 j4ckk0
# Windows CI test of deploy-activemq-service.bat, run by .github/workflows/windows-deployers.yml on a
# GitHub-hosted Windows runner, as administrator. It deploys from this project's release zip, as a
# user would, then checks the broker, persistent messages across a stop and start, and the removal.
# Usage: test-activemq.ps1 -Version VERSION -ReleaseZip ZIP -Downloads DIR -Logs DIR
param(
    [Parameter(Mandatory)] [string] $Version,
    [Parameter(Mandatory)] [string] $ReleaseZip,
    [Parameter(Mandatory)] [string] $Downloads,
    [Parameter(Mandatory)] [string] $Logs
)
. "$PSScriptRoot\ci-helpers.ps1"
$script:LogsDir = $Logs
New-Item -ItemType Directory -Force -Path $Logs | Out-Null

$ActiveMqVersion = $Version
$Queue = 'CI.TEST'
$Console = 'http://127.0.0.1:8161'
if (-not $env:JAVA_HOME_21_X64) { Fail 'The runner has no JAVA_HOME_21_X64' }
$env:JAVA_HOME = $env:JAVA_HOME_21_X64

$zips = Get-ProductDownloads 'activemq' $Version $Downloads
$activeMqZip = $zips.Zip
$procrunZip = $zips.Procrun
$release = Expand-Release $ReleaseZip (Join-Path $env:RUNNER_TEMP 'release-activemq')
$deployer = Join-Path $release 'deploy-activemq-service.bat'

# The HTTP status of a GET on Url, with these credentials if given: Invoke-WebRequest throws on 401.
function Get-HttpStatus([string] $Url, [string] $User, [string] $Password) {
    $request = [System.Net.HttpWebRequest]::Create($Url)
    $request.Timeout = 20000
    if ($User) { $request.Credentials = New-Object System.Net.NetworkCredential($User, $Password) }
    try { $response = $request.GetResponse() }
    catch [System.Net.WebException] {
        if (-not $_.Exception.Response) { return 0 }
        $response = $_.Exception.Response
    }
    try { return [int]$response.StatusCode } finally { $response.Close() }
}

# Reads Attribute of MBean through the console's Jolokia API, as admin, and returns Jolokia's
# answer. Its access policy, conf\jolokia-access.xml, takes POST only, with an Origin header
# naming the console; NoOrigin leaves it out.
function Invoke-JolokiaRead([string] $MBean, [string] $Attribute, [switch] $NoOrigin) {
    $client = New-Object System.Net.WebClient
    try {
        if (-not $NoOrigin) { $client.Headers.Add('Origin', $Console) }
        $client.Headers.Add('Content-Type', 'application/json')
        $client.Headers.Add('Authorization', 'Basic ' + [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes('admin:admin')))
        $body = '{"type":"read","mbean":"' + $MBean + '","attribute":"' + $Attribute + '"}'
        return $client.UploadString("$Console/api/jolokia/", $body) | ConvertFrom-Json
    } finally { $client.Dispose() }
}

# The value of Attribute of MBean. Throws, without an annotation, as the restart checks poll it.
function Read-Jolokia([string] $MBean, [string] $Attribute) {
    $answer = Invoke-JolokiaRead $MBean $Attribute
    if ($answer.status -ne 200) { throw "Jolokia could not read $MBean $Attribute`: $($answer.error)" }
    return $answer.value
}

function Get-QueueSize {
    return [int](Read-Jolokia "org.apache.activemq:type=Broker,brokerName=localhost,destinationType=Queue,destinationName=$Queue" 'QueueSize')
}

# Sends or receives Count persistent messages with ActiveMQ's own client, bin\activemq.bat producer or
# consumer. Its data folder is a temporary one, so that it does not log into the broker's.
function Invoke-Client([string] $AmqHome, [string] $Command, [int] $Count, [string] $LogName) {
    $arguments = @($Command, '--destination', "queue://$Queue", '--messageCount', "$Count")
    if ($Command -eq 'producer') { $arguments += @('--persistent', 'true') }
    $clientData = Join-Path $env:RUNNER_TEMP "amq-client-$LogName"
    $result = Invoke-Bat "$AmqHome\bin\activemq.bat" $arguments -Env @{ ACTIVEMQ_DATA = $clientData } -LogName $LogName
    Assert-Exit $result 0 "activemq.bat $Command"
    $done = if ($Command -eq 'producer') { "Produced: $Count messages" } else { "Consumed: $Count messages" }
    Assert-Output $result $done "activemq.bat $Command"
}

# A file the service is writing, read without disturbing it.
function Read-SharedFile([string] $Path) {
    $stream = New-Object System.IO.FileStream($Path, 'Open', 'Read', 'ReadWrite')
    try { return (New-Object System.IO.StreamReader($stream)).ReadToEnd() } finally { $stream.Dispose() }
}

function Get-BrokerLog([string] $AmqHome) { return Read-SharedFile "$AmqHome\data\activemq.log" }

# What the service printed: procrun's stdout logs, where Main start prints the JVM arguments.
function Get-ServiceStdout([string] $AmqHome, [string] $Service) {
    return (Get-ChildItem -Path "$AmqHome\data\$Service-stdout*.log" | ForEach-Object { Read-SharedFile $_.FullName }) -join "`n"
}

# Copies the broker's and procrun's logs, not KahaDB, into the logs folder the workflow uploads.
function Save-BrokerLogs([string] $AmqHome, [string] $Name) {
    $target = Join-Path $script:LogsDir $Name
    New-Item -ItemType Directory -Force -Path $target | Out-Null
    Get-ChildItem -Path "$AmqHome\data\*.log" -ErrorAction SilentlyContinue | Copy-Item -Destination $target -Force
    # Never in the way of the removal that follows it.
    try { Save-TempFolderReport $AmqHome "$target\tmp-folder.txt" } catch { Write-Host "No report on data\tmp: $($_.Exception.Message)" }
}

# Jetty's folders in data\tmp, while the service runs: their permissions, and, if a web application
# failed to start, whether a folder Jetty could not delete is locked or only forbidden to the service.
function Save-TempFolderReport([string] $AmqHome, [string] $Path) {
    $tmp = "$AmqHome\data\tmp"
    $report = New-Object System.Collections.Generic.List[string]
    $report.Add((& icacls.exe $tmp) -join "`n")
    foreach ($folder in Get-ChildItem -LiteralPath $tmp -Directory -Force -ErrorAction SilentlyContinue) {
        $report.Add("--- $($folder.Name), owner $((Get-Acl -LiteralPath $folder.FullName).Owner)")
        $report.Add((& icacls.exe $folder.FullName) -join "`n")
        $report.Add(((Get-ChildItem -LiteralPath $folder.FullName -Recurse -Force | ForEach-Object { $_.FullName }) -join "`n"))
    }
    if ((Get-BrokerLog $AmqHome) -match 'Failed to delete temp dir: (\S+)') {
        $leftover = $Matches[1]
        try { [IO.Directory]::Delete($leftover, $true); $report.Add("Deleted by the test, as an administrator: $leftover") }
        catch { $report.Add("The test could not delete $leftover`: $($_.Exception.Message)") }
    }
    Set-Content -LiteralPath $Path -Value $report -Encoding ASCII
}

# Checks before anything is installed, one scenario each, so that one failure hides none of the others.
# The usage text: without arguments, as /? through call would show CALL's own help.
Invoke-Scenario 'usage text' {
    $result = Invoke-Bat $deployer @() -LogName 'activemq-usage'
    Assert-Exit $result 1 'the deployer without arguments'
    Assert-Output $result 'Usage' 'the deployer without arguments'
}

# A size check, from deploy-common.bat: the shared subroutines are found and return their code.
Invoke-Scenario 'a check in deploy-common.bat, from the release' {
    $result = Invoke-Bat $deployer @('/heap-max', '0', $activeMqZip, $procrunZip) -LogName 'activemq-bad-heap'
    Assert-Exit $result 1 '/heap-max 0'
    Assert-Output $result '/heap-max takes a size' '/heap-max 0'
}

Invoke-Scenario 'a check in deploy-common.bat, from the repository' {
    $repoDeployer = Join-Path $PSScriptRoot '..\..\scripts\windows\activemq\deploy-activemq-service.bat'
    $result = Invoke-Bat (Resolve-Path $repoDeployer).Path @('/heap-max', '0', $activeMqZip, $procrunZip) -LogName 'activemq-bad-heap-repository'
    Assert-Exit $result 1 '/heap-max 0, from the repository'
    Assert-Output $result '/heap-max takes a size' '/heap-max 0, from the repository'
}

# procrun splits its option lists on # and ;: the shared path check refuses them.
Invoke-Scenario 'an install folder with a #' {
    $result = Invoke-Bat $deployer @($activeMqZip, $procrunZip, (Join-Path $env:RUNNER_TEMP 'amq#root')) -LogName 'activemq-hash-root'
    Assert-Exit $result 1 'an install folder with a #'
    Assert-Output $result 'holds a ; or a #' 'an install folder with a #'
}

$defaultHome = Join-Path ${env:ProgramFiles} "ActiveMQ\apache-activemq-$ActiveMqVersion"
Invoke-Scenario 'default broker, as README.txt shows it, with persistent messages across a restart' {
    $result = Invoke-Bat $deployer @($activeMqZip, $procrunZip) -LogName 'activemq-default-deploy'
    Assert-Exit $result 0 'the default deployment'
    Assert-Output $result 'ActiveMQ zip: SHA-512 verified' 'the default deployment'
    Assert-Output $result 'ActiveMQ is running' 'the default deployment'
    Assert-Output $result 'NOT FOR PRODUCTION' 'the default deployment'
    Assert-ServiceRunning 'activemq-broker'
    if (-not (Test-Port '127.0.0.1' 61616)) { Fail 'Nothing listens on the OpenWire port, 61616' }
    # The deployer returns once the broker has started; the console starts later. Its login comes
    # first, so only a logged-in request answers 503 while the console application is not running.
    Wait-Until { (Get-HttpStatus "$Console/admin/" 'admin' 'admin') -notin 0, 503 } 90 'the web console'
    $status = Get-HttpStatus "$Console/admin/"
    if ($status -ne 401) { Fail "The web console answers $status without credentials, not 401" }
    $status = Get-HttpStatus "$Console/admin/" 'admin' 'admin'
    if ($status -ne 200) { Fail "The web console answers $status to admin/admin, not 200" }
    Wait-Until { Read-Jolokia 'org.apache.activemq:type=Broker,brokerName=localhost' 'BrokerVersion' } 60 'Jolokia'
    $brokerVersion = Read-Jolokia 'org.apache.activemq:type=Broker,brokerName=localhost' 'BrokerVersion'
    if ($brokerVersion -ne $ActiveMqVersion) { Fail "The broker is version $brokerVersion, not $ActiveMqVersion" }
    # Refused only if Jolokia read its access file, through the file: URL the service gives it.
    $answer = Invoke-JolokiaRead 'java.lang:type=Runtime' 'SpecVersion' -NoOrigin
    if ($answer.status -ne 403) { Fail "Jolokia answered $($answer.status) to a request without Origin: conf\jolokia-access.xml is not in force" }

    Invoke-Client $defaultHome 'producer' 5 'activemq-produce'
    $size = Get-QueueSize
    if ($size -ne 5) { Fail "$Queue holds $size messages after sending 5" }
    Restart-TestService 'activemq-broker'
    Wait-Until { (Get-QueueSize) -eq 5 } 120 "the 5 messages of $Queue after a restart"
    $log = Get-BrokerLog $defaultHome
    if ($log -notmatch 'is shutdown') { Fail 'The broker log has no clean shutdown' }
    if ($log -match 'unclean shutdown') { Fail 'KahaDB recovered from an unclean shutdown after a service stop' }
    Invoke-Client $defaultHome 'consumer' 5 'activemq-consume'
    $size = Get-QueueSize
    if ($size -ne 0) { Fail "$Queue still holds $size messages after receiving 5" }

    Remove-TestService "$defaultHome\bin\service.bat" 'activemq-broker' 'activemq-default-remove'
    if (Get-Service -Name 'activemq-broker' -ErrorAction SilentlyContinue) { Fail 'The service activemq-broker is still there' }
    if (-not (Test-Path -LiteralPath "$defaultHome\data\kahadb")) { Fail 'The removal deleted the messages, data\kahadb' }
} {
    Save-BrokerLogs $defaultHome 'activemq-default'
    Remove-TestService "$defaultHome\bin\service.bat" 'activemq-broker' 'activemq-default-cleanup'
}

# An install folder with a space, another service name, another Java, and the options.
$optionsRoot = Join-Path $env:RUNNER_TEMP 'amq root'
$optionsHome = Join-Path $optionsRoot "apache-activemq-$ActiveMqVersion"
$optionsJava = $env:JAVA_HOME_25_X64
$optionsJavaMajor = '25'
if (-not $optionsJava) { $optionsJava = $env:JAVA_HOME_17_X64; $optionsJavaMajor = '17' }
Invoke-Scenario "Java $optionsJavaMajor, a smaller heap, delayed start, recovery" {
    # /heap-max alone, below the default 1024: the minimum follows it down.
    $arguments = @('/java-home', $optionsJava, '/heap-max', '512', '/startup', 'delayed', '/recovery',
        $activeMqZip, $procrunZip, $optionsRoot, 'ActiveMQCI')
    $result = Invoke-Bat $deployer $arguments -LogName 'activemq-options-deploy'
    Assert-Exit $result 0 'the deployment with options'
    Assert-Output $result 'Executables renamed: ActiveMQCI.exe' 'the deployment with options'
    Assert-Output $result 'ActiveMQ is running' 'the deployment with options'
    if ($result.Output -match 'WARNING: ActiveMQ supports Java') { Fail "Java $optionsJavaMajor was reported as unsupported" }
    Assert-ServiceRunning 'ActiveMQCI'
    Wait-Until { Read-Jolokia 'java.lang:type=Runtime' 'SpecVersion' } 90 'Jolokia'
    $javaVersion = [string](Read-Jolokia 'java.lang:type=Runtime' 'SpecVersion')
    if ($javaVersion -ne $optionsJavaMajor) { Fail "The broker runs on Java $javaVersion, not $optionsJavaMajor" }
    # Jolokia's policy forbids reading the heap; Main start prints the JVM arguments, procrun's -Xms and -Xmx.
    $stdout = Get-ServiceStdout $optionsHome 'ActiveMQCI'
    if ($stdout -notmatch '-Xms512m' -or $stdout -notmatch '-Xmx512m') { Fail 'The broker does not run with -Xms512m and -Xmx512m' }
    $config = (& sc.exe qc 'ActiveMQCI') -join "`n"
    if ($config -notmatch 'DELAYED') { Fail "ActiveMQCI does not start delayed: $config" }
    Assert-Recovery 'ActiveMQCI'

    Restart-TestService 'ActiveMQCI'
    Wait-Until { (Read-Jolokia 'org.apache.activemq:type=Broker,brokerName=localhost' 'BrokerVersion') -eq $ActiveMqVersion } 120 'the broker after a restart'
    Remove-TestService "$optionsHome\bin\service.bat" 'ActiveMQCI' 'activemq-options-remove'
    if (Get-Service -Name 'ActiveMQCI' -ErrorAction SilentlyContinue) { Fail 'The service ActiveMQCI is still there' }
} {
    Save-BrokerLogs $optionsHome 'activemq-options'
    Remove-TestService "$optionsHome\bin\service.bat" 'ActiveMQCI' 'activemq-options-cleanup'
}

Complete-Tests
