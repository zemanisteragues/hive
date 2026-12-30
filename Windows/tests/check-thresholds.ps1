# Synthetic gate tests only. Never distribute these fixtures as measurements.
$ErrorActionPreference = 'Stop'
$gate = Join-Path $PSScriptRoot '../check-performance.ps1'
$path = Join-Path ([IO.Path]::GetTempPath()) ('HiveGate-' + [Guid]::NewGuid().ToString('N') + '.json')
$measurements = @{
    schema = 1; displayVerified = $false; freshProfile = $true; processStartToReadyMs = 1900
    idle = @{ stableProcessSet = $true; cpuPercentOfMachine = 0.8 }
    standard = @{ processes = @{stableProcessSet = $true}; frames = @{svg = @{count = 550; hz = 55}} }
    heavy = @{ processes = @{stableProcessSet = $true; growthMiB = 120}; frames = @{svg = @{count = 300; hz = 30; p95Ms = 55}} }
}
function Save-Fixture {
    @{schema = 1; measurements = $measurements} | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $path
}
function Assert-Rejection($options, $reason) {
    try { & $gate -Evaluate $path @options | Out-Null }
    catch {
        if ($_.Exception.Message -notlike "*$reason*") { throw }
        return
    }
    throw "Missing rejection for $reason"
}
try {
    Save-Fixture
    & $gate -Evaluate $path | Out-Null
    Assert-Rejection @{MaxStartupMs=1800} 'startup'
    Assert-Rejection @{MaxIdleCpuPercent=0.7} 'idle CPU'
    Assert-Rejection @{MinStandardHz=56} 'standard SVG'
    Assert-Rejection @{MinHeavyHz=31} 'heavy SVG update'
    Assert-Rejection @{MaxHeavyP95Ms=54} 'heavy SVG interval'
    Assert-Rejection @{MaxHeavyGrowthMiB=119} 'memory growth'
    $measurements.idle.stableProcessSet = $false
    Save-Fixture
    Assert-Rejection @{} 'process set changed'
    & $gate -Evaluate $path -RecordOnly -WarningAction SilentlyContinue | Out-Null
    $measurements.displayVerified = $true
    Save-Fixture
    Assert-Rejection @{} 'Unsupported'
    Write-Output 'PASS threshold checks and unverified display guard'
}
finally { Remove-Item -LiteralPath $path -ErrorAction SilentlyContinue }
