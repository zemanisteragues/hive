#Requires -Version 7.0
# Portable ZIP rehearsal. No registry, installed package or user profile changes.
[CmdletBinding()]
param([string]$Archive = (Join-Path $PSScriptRoot '../../web/downloads/Hive-Windows-x64-preview.zip'))
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3
$baseline = 'studio-v0.8.0-preview'
$digest = 'f348ce1517746db4b640eb769bab9e117bca8d115f91003c3be425b4df874f32'
$root = (Resolve-Path (Join-Path $PSScriptRoot '../..')).ProviderPath
$folder = Join-Path ([IO.Path]::GetTempPath()) ('Hive rollback ' + [guid]::NewGuid().ToString('N'))
$check = Join-Path $root 'Windows/check-installation.ps1'
$name = 'Hive-Windows-x64-preview.zip'
New-Item -Path $folder -ItemType Directory | Out-Null
try {
    $bundle = Join-Path $folder 'baseline.zip'
    git -C $root archive --format=zip "--output=$bundle" "${baseline}:web/downloads" -- $name "$name.sha256"
    if ($LASTEXITCODE -ne 0) { throw "Fetch the trusted $baseline tag before running this rehearsal." }
    $before = Join-Path $folder 'previous'
    Expand-Archive $bundle -DestinationPath $before
    $old = Join-Path $before $name
    if ((Get-FileHash $old -Algorithm SHA256).Hash -ne $digest) { throw 'Unexpected rollback package' }
    if ((Get-FileHash $Archive -Algorithm SHA256).Hash -eq $digest) { throw 'Choose a different candidate build' }
    # Run the same isolated profile test for each step. This verifies that the
    # fallback archive itself still opens, plays, writes and reopens a project.
    foreach ($path in $old, $Archive, $old) {
        & $check -Archive $path
    }
    Write-Output 'PASS verified portable 0.8.0 to candidate to 0.8.0 with disposable profiles.'
} finally {
    Remove-Item -LiteralPath $folder -Recurse -Force
}
