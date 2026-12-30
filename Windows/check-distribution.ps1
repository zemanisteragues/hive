#Requires -Version 7.2
# Run after building both architectures. No certificate or Windows SDK required.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$version = [version](Get-Content -LiteralPath (Join-Path $PSScriptRoot VERSION) -Raw).Trim()
$quad = "$($version.Major + 1).$($version.Minor).$($version.Build).0"
foreach ($arch in 'x64', 'arm64') {
    $lines = & (Join-Path $PSScriptRoot msix.ps1) -Arch $arch -MetadataOnly
    [xml]$manifest = $lines[-2]
    [xml]$feed = $lines[-1]
    $identity = $manifest.Package.Identity
    $package = $feed.AppInstaller.MainPackage
    if ($identity.Version -cne $quad -or $identity.ProcessorArchitecture -cne $arch -or
        $manifest.Package.Applications.Application.Executable -cne 'HiveStudio.exe') {
        throw "Incorrect package identity for $arch"
    }
    foreach ($name in 'Name', 'Publisher', 'Version', 'ProcessorArchitecture') {
        if (!$identity.GetAttribute($name) -or $package.GetAttribute($name) -cne $identity.GetAttribute($name)) {
            throw "Feed and package disagree on $name"
        }
    }
    if ($feed.AppInstaller.Version -cne $quad -or
        $feed.AppInstaller.Uri -cne "https://validation.invalid/Hive-Studio-$arch.appinstaller" -or
        $package.Uri -cne "https://validation.invalid/Hive-Studio-$version-$arch.msix" -or
        $feed.AppInstaller.UpdateSettings.OnLaunch.HoursBetweenUpdateChecks -ne '24') {
        throw "Incorrect App Installer feed for $arch"
    }
    $association = $manifest.Package.Applications.Application.Extensions.Extension.FileTypeAssociation
    if ($association.Parameters -cne '"%1"' -or
        ($association.SupportedFileTypes.FileType -join ',') -cne '.hive,.hivepack') {
        throw 'Missing associations or incorrectly quoted file path'
    }
    Write-Output "PASS $arch manifest, file activation, MSIX version $quad and daily update feed"
}
