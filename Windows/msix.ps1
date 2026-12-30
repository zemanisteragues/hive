#Requires -Version 7.2
# With no signing arguments, validate an unsigned package without installing it or generating a live feed.
[CmdletBinding(DefaultParameterSetName = 'Validate')]
param(
    [ValidateSet('x64', 'arm64')] [string]$Arch = 'x64',
    [ValidatePattern('^[A-Za-z0-9.-]{3,50}$')] [string]$IdentityName = 'HiveStudio.Desktop',
    [Parameter(ParameterSetName = 'Validate')] [switch]$MetadataOnly,
    [Parameter(ParameterSetName = 'Signed', Mandatory)] [ValidatePattern('^[0-9a-fA-F]{40}$')]
    [string]$Thumbprint,
    [Parameter(ParameterSetName = 'Signed', Mandatory)] [uri]$TimestampUrl,
    [Parameter(ParameterSetName = 'Signed', Mandatory)] [uri]$BaseUrl
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$Arch = $Arch.ToLowerInvariant()
$dist = Join-Path (Split-Path $PSScriptRoot) 'dist'
$zip = Join-Path $dist "Hive-Windows-$Arch-preview.zip"
$python = if ($IsWindows) { 'python' } else { 'python3' }
& $python (Join-Path $PSScriptRoot 'package.py') --arch $Arch --verify $zip
if ($LASTEXITCODE -ne 0) { throw 'Build and verify the matching portable ZIP first.' }

$version = (Get-Content (Join-Path $PSScriptRoot 'VERSION') -Raw).Trim()
if ($version -notmatch '^\d+\.\d+\.\d+$') { throw 'Expected a major.minor.patch Studio version.' }
$v = [version]$version
# Store packages require a positive major version and reserve the fourth field.
if ($v.Major -ge 65535 -or $v.Minor -gt 65535 -or $v.Build -gt 65535) { throw 'Version does not fit MSIX.' }
$quad = "$($v.Major + 1).$($v.Minor).$($v.Build).0"
$sign = $PSCmdlet.ParameterSetName -eq 'Signed'
$baseName = "Hive-Studio-$version-$Arch"
$feedName = "Hive-Studio-$Arch.appinstaller"
[xml]$manifest = Get-Content (Join-Path $PSScriptRoot 'AppxManifest.xml') -Raw
$identity = $manifest.Package.Identity
$identity.SetAttribute('Version', $quad)
$identity.SetAttribute('Name', $IdentityName)
$identity.SetAttribute('ProcessorArchitecture', $Arch)
if ($Arch -eq 'arm64') {
    $manifest.Package.Dependencies.TargetDeviceFamily.SetAttribute('MinVersion', '10.0.22621.0')
}
if ($sign) {
    foreach ($url in $BaseUrl, $TimestampUrl) {
        if (!$url.IsAbsoluteUri -or $url.Scheme -ne 'https' -or $url.UserInfo -or $url.Query -or $url.Fragment) {
            throw 'Use public HTTPS URLs without credentials, query strings or fragments.'
        }
    }
    if (!$BaseUrl.AbsolutePath.EndsWith('/')) { throw 'BaseUrl must end with a slash.' }
    $cert = Get-Item -LiteralPath "Cert:\CurrentUser\My\$Thumbprint"
    if (!$cert.HasPrivateKey -or $cert.NotAfter -le (Get-Date)) { throw 'Missing signing key or expired certificate.' }
    $identity.SetAttribute('Publisher', $cert.Subject)
} else {
    $BaseUrl = [uri]'https://validation.invalid/'
}

[xml]$feed = @'
<?xml version="1.0" encoding="utf-8"?>
<AppInstaller xmlns="http://schemas.microsoft.com/appx/appinstaller/2018">
  <MainPackage />
  <UpdateSettings>
    <OnLaunch HoursBetweenUpdateChecks="24" />
  </UpdateSettings>
</AppInstaller>
'@
$mainPackage = $feed.GetElementsByTagName('MainPackage')[0]
$feed.AppInstaller.SetAttribute('Version', $quad)
$feed.AppInstaller.SetAttribute('Uri', [uri]::new($BaseUrl, $feedName).AbsoluteUri)
$mainPackage.SetAttribute('Uri', [uri]::new($BaseUrl, "$baseName.msix").AbsoluteUri)
foreach ($name in 'Name', 'Publisher', 'Version', 'ProcessorArchitecture') {
    $mainPackage.SetAttribute($name, $identity.GetAttribute($name))
}

if ($MetadataOnly) {
    $manifest.OuterXml
    $feed.OuterXml
    return
}

if (!$IsWindows) { throw 'Use Windows with the Windows 11 SDK to create an MSIX.' }
$kitRoot = (Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows Kits\Installed Roots').KitsRoot10
$tools = Get-ChildItem (Join-Path $kitRoot 'bin') -Directory |
    Where-Object { $_.Name -match '^10\.0\.\d+\.0$' -and (Test-Path (Join-Path $_.FullName 'x64\makeappx.exe')) } |
    Sort-Object { [version]$_.Name } -Descending | Select-Object -First 1
if (!$tools) { throw 'Install the Windows 11 SDK with MakeAppx and SignTool.' }
$makeappx = Join-Path $tools.FullName 'x64\makeappx.exe'
$signtool = Join-Path $tools.FullName 'x64\signtool.exe'
$work = Join-Path $dist ('.msix-' + [guid]::NewGuid().ToString('N'))
New-Item -Path $work -ItemType Directory | Out-Null
try {
    Expand-Archive -LiteralPath $zip -DestinationPath $work
    $root = Join-Path $work 'Hive Studio'
    # The portable ZIP's installation guide doesn't apply to an installed MSIX.
    Remove-Item -LiteralPath (Join-Path $root 'Readme.txt')
    $manifest.Save((Join-Path $root 'AppxManifest.xml'))
    $assets = New-Item -ItemType Directory -Path (Join-Path $root 'Assets')
    Add-Type -AssemblyName System.Drawing
    $icon = [System.Drawing.Icon]::new((Join-Path $PSScriptRoot 'Hive.ico'), 256, 256)
    $source = $icon.ToBitmap()
    try {
        foreach ($item in @{ Small = 44; StoreLogo = 50; Tile = 150 }.GetEnumerator()) {
            $image = [System.Drawing.Bitmap]::new($source, $item.Value, $item.Value)
            try {
                $image.Save((Join-Path $assets.FullName ($item.Key + '.png')), [System.Drawing.Imaging.ImageFormat]::Png)
            } finally { $image.Dispose() }
        }
    } finally {
        $source.Dispose()
        $icon.Dispose()
    }
    $suffix = if ($sign) { '.msix' } else { '.unsigned.msix' }
    $package = Join-Path $work ($baseName + $suffix)
    & $makeappx pack /d $root /p $package /h SHA256 /o
    if ($LASTEXITCODE -ne 0) { throw 'MakeAppx rejected the package.' }
    if ($sign) {
        & $signtool sign /sha1 $Thumbprint /fd SHA256 /tr $TimestampUrl.AbsoluteUri /td SHA256 $package
        if ($LASTEXITCODE -ne 0) { throw 'Package signing failed.' }
        & $signtool verify /pa /all /tw $package
        if ($LASTEXITCODE -ne 0) { throw 'Signature or timestamp verification failed.' }
    }
    $unpacked = Join-Path $work 'Unpacked'
    & $makeappx unpack /p $package /d $unpacked /o
    if ($LASTEXITCODE -ne 0) { throw 'MakeAppx unpack failed.' }
    foreach ($f in Get-ChildItem -LiteralPath $root -File -Recurse) {
        $copy = Join-Path $unpacked ([IO.Path]::GetRelativePath($root, $f.FullName))
        if ((Get-FileHash -LiteralPath $f.FullName).Hash -ne (Get-FileHash -LiteralPath $copy).Hash) {
            throw "MSIX payload mismatch for $copy"
        }
    }
    $out = Join-Path $dist $(if ($sign) { 'signed' } else { 'validation' })
    New-Item -ItemType Directory -Path $out -Force | Out-Null
    $digest = (Get-FileHash -LiteralPath $package).Hash.ToLowerInvariant()
    "$digest  $baseName$suffix" | Set-Content -LiteralPath "$package.sha256" -Encoding utf8NoBOM
    Move-Item -LiteralPath $package, "$package.sha256" -Destination $out -Force
    if ($sign) {
        $feed.Save((Join-Path $out $feedName))
        Write-Output "Signed $baseName and prepared $feedName in $out. Nothing published."
    } else {
        Write-Output "Validated $baseName$suffix in $out. Unsigned packages are for testing only."
    }
} finally {
    Remove-Item -LiteralPath $work -Force -Recurse
}
