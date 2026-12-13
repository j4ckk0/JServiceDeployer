# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 j4ckk0
# Downloads a product's zip, its checksum file and procrun's zip for the Windows CI, in a step of its
# own, so that the workflow caches them even when the tests then fail.
# Usage: get-downloads.ps1 -Product keycloak|apacheds -Version VERSION -Folder DIR
param(
    [Parameter(Mandatory)] [string] $Product,
    [Parameter(Mandatory)] [string] $Version,
    [Parameter(Mandatory)] [string] $Folder
)
. "$PSScriptRoot\ci-helpers.ps1"
$zips = Get-ProductDownloads $Product $Version $Folder
Write-Host "Downloaded: $($zips.Zip), $($zips.Procrun)"
exit 0
