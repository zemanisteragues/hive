#Requires -Version 7.0
# .NET 10 SDK. Optional -TestDirectory is an existing disposable test parent.
# This tests two processes on one machine, even when the path is a share.
[CmdletBinding()]
param(
    [string]$TestDirectory,
    [ValidateRange(1,50)][int]$Rounds = 4
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3
if ($PSBoundParameters.ContainsKey('TestDirectory')) {
    if (!$TestDirectory -or !(Test-Path -LiteralPath $TestDirectory -PathType Container)) {
        throw 'Choose an existing test folder.'
    }
    $base = (Resolve-Path -LiteralPath $TestDirectory).ProviderPath
} else {
    $base = [IO.Path]::GetTempPath()
}

# Build locally. Only synthetic documents go into the opt-in test location.
# The .csx suffix keeps the harness out of the desktop project's C# glob.
$build = Join-Path ([IO.Path]::GetTempPath()) ('HiveStorageBuild-' + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $build | Out-Null
try {
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot '../ProjectFile.cs') -Destination $build
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'ProjectStorage.csx') -Destination (Join-Path $build 'Program.cs')
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'ProjectStorageCases.csx') -Destination (Join-Path $build 'ProjectStorageCases.cs')
    $project = Join-Path $build 'Storage.csproj'
    @'
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <OutputType>Exe</OutputType>
    <TargetFramework>net10.0</TargetFramework>
    <ImplicitUsings>enable</ImplicitUsings>
    <TreatWarningsAsErrors>true</TreatWarningsAsErrors>
  </PropertyGroup>
</Project>
'@ | Set-Content -LiteralPath $project -Encoding utf8
    dotnet run --project $project --configuration Release -- $base $Rounds
    if ($LASTEXITCODE -ne 0) { throw "Cross-process storage test exited with $LASTEXITCODE" }
}
finally {
    Remove-Item -LiteralPath $build -Force -Recurse
}
