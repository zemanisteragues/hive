#Requires -Version 5.1
# Run a trusted local executable in a fresh WebView2 profile on an interactive desktop.
[CmdletBinding()]
param(
    [Parameter(Mandatory, ParameterSetName='Live')][string]$Executable,
    [Parameter(Mandatory, ParameterSetName='Review')][string]$Evaluate,
    [Parameter(ParameterSetName='Live')][string]$OutputPath = "hive-performance-$(Get-Date -Format yyyyMMdd-HHmmss).json",
    [Parameter(ParameterSetName='Live')][ValidateSet('Physical','Virtual','Unknown')][string]$EnvironmentType = 'Unknown',
    [Parameter(ParameterSetName='Live')][ValidateRange(10,3600)][int]$Seconds = 60,
    [Parameter(ParameterSetName='Live')][ValidateRange(50,500)][int]$Layers = 240,
    [Parameter(ParameterSetName='Live')][string]$PresentMonCsv,
    [ValidateRange(1,120000)][double]$MaxStartupMs = 2000,
    [ValidateRange(0,100)][double]$MaxIdleCpuPercent = 1,
    [ValidateRange(0,60)][double]$MinStandardHz = 54,
    [ValidateRange(0,60)][double]$MinHeavyHz = 30,
    [ValidateRange(1,999)][double]$MaxHeavyP95Ms = 67,
    [ValidateRange(0,65536)][double]$MaxHeavyGrowthMiB = 128,
    [switch]$RecordOnly
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3

function Measure-StudioPreview {
    if ($env:OS -ne 'Windows_NT') { throw 'A live run needs Windows and an interactive desktop.' }
    $exe = (Resolve-Path -LiteralPath $Executable).ProviderPath
    if ([IO.Path]::GetExtension($exe) -ine '.exe') { throw 'Choose the extracted HiveStudio.exe.' }
    $digest = (Get-FileHash -Algorithm SHA256 -LiteralPath $exe).Hash
    $folder = Join-Path ([IO.Path]::GetTempPath()) ('HivePerf-' + [Guid]::NewGuid().ToString('N'))
    $stdout = Join-Path $folder 'measurements.json'
    $stderr = Join-Path $folder 'stderr.txt'
    $previousLayers = $env:HIVE_BENCH_LAYERS
    $previousSeconds = $env:HIVE_BENCH_SECONDS
    New-Item -ItemType Directory -Path $folder | Out-Null
    try {
        $env:HIVE_BENCH_LAYERS = [string]$Layers
        $env:HIVE_BENCH_SECONDS = [string]$Seconds
        $app = Start-Process -FilePath $exe -ArgumentList '--check-performance' -WorkingDirectory $folder -PassThru -RedirectStandardOutput $stdout -RedirectStandardError $stderr
        if (!$app.WaitForExit(1000 * ($Seconds + 210))) {
            $app.Kill()
            throw 'The benchmark timed out. Keep the window visible during the run.'
        }
        $app.WaitForExit()
        if ($app.ExitCode -ne 0) {
            throw "Hive Studio exited with $($app.ExitCode). $(Get-Content -Raw -LiteralPath $stderr)"
        }
        $data = Get-Content -Raw -LiteralPath $stdout | ConvertFrom-Json
        if ($data.heavy.frames.layers -ne $Layers -or $data.heavy.frames.elapsedMs -lt (990 * $Seconds)) {
            throw 'Incomplete heavy scene capture or wrong layer count.'
        }
    }
    finally {
        $env:HIVE_BENCH_LAYERS = $previousLayers
        $env:HIVE_BENCH_SECONDS = $previousSeconds
        Remove-Item -LiteralPath $folder -Force -Recurse
    }

    # Keep system inventory outside the timed interval. Deliberately exclude
    # usernames, path names, machine IDs and hardware serial numbers.
    $os = Get-CimInstance Win32_OperatingSystem
    $device = Get-CimInstance Win32_ComputerSystem
    $screens = Get-CimInstance Win32_VideoController | Select-Object Name,DriverVersion,CurrentRefreshRate,CurrentHorizontalResolution,CurrentVerticalResolution
    $capture = $null
    if ($PresentMonCsv) {
        $capture = @{ sha256 = (Get-FileHash -LiteralPath $PresentMonCsv -Algorithm SHA256).Hash; verified = $false }
    }
    return [ordered]@{
        schema = 1
        executableSha256 = $digest
        environmentTypeReportedByTester = $EnvironmentType
        hardware = [ordered]@{
            os = $os.Caption; osVersion = $os.Version; build = $os.BuildNumber; architecture = $os.OSArchitecture
            manufacturer = $device.Manufacturer; model = $device.Model
            ramGiB = [Math]::Round($device.TotalPhysicalMemory / 1GB, 2)
            cpu = @(Get-CimInstance Win32_Processor | Select-Object -ExpandProperty Name)
            videoControllers = @($screens)
        }
        measurements = $data
        externalPresentMon = $capture
    }
}

if ($PSCmdlet.ParameterSetName -eq 'Review') {
    $report = Get-Content -LiteralPath $Evaluate -Raw | ConvertFrom-Json
} else {
    if (Test-Path -LiteralPath $OutputPath) { throw 'Select a new report path.' }
    $report = Measure-StudioPreview
}
$run = $report.measurements
if ($report.schema -ne 1 -or $run.schema -ne 1 -or $run.displayVerified -ne $false -or !$run.freshProfile) {
    throw 'Unsupported or incomplete Hive performance report.'
}
$limits = [ordered]@{
    maxStartupMs = $MaxStartupMs; maxIdleCpuPercent = $MaxIdleCpuPercent
    minStandardSvgHz = $MinStandardHz; minHeavySvgHz = $MinHeavyHz
    maxHeavyP95Ms = $MaxHeavyP95Ms; maxHeavyGrowthMiB = $MaxHeavyGrowthMiB
}
$failed = @(
    if ($run.processStartToReadyMs -le 0 -or $run.processStartToReadyMs -gt $MaxStartupMs) { 'startup' }
    if ($run.idle.cpuPercentOfMachine -gt $MaxIdleCpuPercent) { 'idle CPU' }
    if (!$run.idle.stableProcessSet -or !$run.standard.processes.stableProcessSet -or !$run.heavy.processes.stableProcessSet) { 'process set changed' }
    if ($run.standard.frames.svg.hz -lt $MinStandardHz) { 'standard SVG update rate' }
    if ($run.heavy.frames.svg.hz -lt $MinHeavyHz) { 'heavy SVG update rate' }
    if ($run.heavy.frames.svg.p95Ms -gt $MaxHeavyP95Ms) { 'heavy SVG interval' }
    if ($run.heavy.processes.growthMiB -gt $MaxHeavyGrowthMiB) { 'heavy private memory growth' }
    if ($run.standard.frames.svg.count -lt 2 -or $run.heavy.frames.svg.count -lt 2) { 'insufficient SVG samples' }
)
if ($PSCmdlet.ParameterSetName -eq 'Live') {
    $report.limits = $limits
    $report.failedChecks = $failed
    $fullPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputPath)
    $content = [Text.Encoding]::UTF8.GetBytes(($report | ConvertTo-Json -Depth 12))
    $output = [IO.File]::Open($fullPath, 'CreateNew', 'Write', 'None')
    try { $output.Write($content, 0, $content.Length) } finally { $output.Dispose() }
    Write-Output "Wrote $fullPath"
}
Write-Output ("Ready {0:N0} ms. Idle CPU {1:N2}% of machine. Standard SVG {2:N1} Hz. Heavy SVG {3:N1} Hz, p95 {4:N1} ms. Heavy private memory change {5:N1} MiB." -f $run.processStartToReadyMs, $run.idle.cpuPercentOfMachine, $run.standard.frames.svg.hz, $run.heavy.frames.svg.hz, $run.heavy.frames.svg.p95Ms, $run.heavy.processes.growthMiB)
Write-Output 'Displayed frame rate is unverified. The SVG rate counts observed transform changes.'
if ($failed.Count) {
    $message = 'Outside proposed limits: ' + ($failed -join ', ')
    if (!$RecordOnly) { throw $message }
    Write-Warning $message
} else {
    Write-Output 'All configured measurement limits passed.'
}
