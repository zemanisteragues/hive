# Run from a trusted source checkout on an x64 Windows machine.
param([string]$Archive = "$PSScriptRoot\..\dist\Hive-Windows-x64-preview.zip")

$ErrorActionPreference = 'Stop'
$zip = (Resolve-Path -LiteralPath $Archive).Path
$hash = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash
$expected = (Get-Content -LiteralPath "$zip.sha256" -Raw).Trim()
if ($expected -ne "$hash  $([IO.Path]::GetFileName($zip))") {
    throw 'Archive checksum or filename mismatch'
}

$folder = Join-Path ([IO.Path]::GetTempPath()) ('Hive test ' + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $folder | Out-Null
try {
    Expand-Archive -LiteralPath $zip -DestinationPath $folder
    $exe = Join-Path $folder 'Hive Studio\HiveStudio.exe'
    $output = Join-Path $folder 'output.log'
    $errors = Join-Path $folder 'errors.log'
    $process = Start-Process -FilePath $exe -WorkingDirectory $folder -PassThru -ArgumentList '--check-installation' `
        -RedirectStandardOutput $output -RedirectStandardError $errors
    if (-not $process.WaitForExit(90000)) {
        $process.Kill()
        throw 'Hive Studio did not exit the installation check within 90 seconds'
    }
    $process.WaitForExit()
    if ($process.ExitCode -ne 0) {
        $reason = Get-Content -LiteralPath $errors -Raw
        throw "Hive Studio exited with code $($process.ExitCode). $reason"
    }
    Write-Output "PASS $zip loaded its example in WebView2, played, edited and saved in an isolated profile."
}
finally {
    Remove-Item -LiteralPath $folder -Force -Recurse
}
