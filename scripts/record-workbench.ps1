[CmdletBinding()]
param(
    [switch]$Terminal,
    [string]$RunDir,
    [string]$Distro,
    [int]$Ram = 6
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$wslArgs = @()
if ($Distro) { $wslArgs = @('-d', $Distro) }

if ($Terminal) {
    $Host.UI.RawUI.WindowTitle = Split-Path -Leaf $RunDir
    [Console]::Clear()
    $Host.UI.RawUI.BackgroundColor = 'Black'
    $Host.UI.RawUI.ForegroundColor = 'Gray'
    & mode.com con: cols=112 lines=38 | Out-Null
    [Console]::Clear()
    Write-Host '  TINY SERIAL LINUX' -ForegroundColor Cyan
    Write-Host '  Live QEMU 486 / Ash / Snake / DHCP / HTTP / XMODEM ELF'
    New-Item -ItemType File -Path (Join-Path $RunDir 'ready') | Out-Null
    $rc = 1
    try {
        for ($i = 0; $i -lt 150 -and !(Test-Path (Join-Path $RunDir 'go')); $i++) {
            Start-Sleep -Milliseconds 100
        }
        if (!(Test-Path (Join-Path $RunDir 'go'))) { throw 'Screen capture did not start' }
        Push-Location $root
        try {
            & wsl.exe @wslArgs -- python3 scripts/smoke.py experiments/kernel-elf/elf-486-netdemo --cpu 486 --ram $Ram --full-demo --try-internet --live
            $rc = $LASTEXITCODE
            if ($rc -eq 0) {
                & wsl.exe @wslArgs -- python3 scripts/xmodem-smoke.py experiments/kernel-elf/elf-486-netdemo experiments/kernel-elf/elf-486-netdemo/upload-probe.elf --cpu 486 --ram $Ram --live
                $rc = $LASTEXITCODE
            }
        } finally { Pop-Location }
    } finally {
        Set-Content -LiteralPath (Join-Path $RunDir 'done') -Value $rc
        Start-Sleep -Seconds 4
    }
    exit $rc
}

$ffmpeg = (Get-Command ffmpeg.exe).Source
$outputDir = Join-Path $root 'dist/demo-video'
New-Item -ItemType Directory -Force -Path $outputDir | Out-Null
$output = Join-Path $outputDir 'tiny-linux-workbench.mp4'
$title = 'Tiny Linux QEMU ' + [Guid]::NewGuid().ToString('N').Substring(0, 8)
$RunDir = Join-Path ([IO.Path]::GetTempPath()) $title
New-Item -ItemType Directory -Path $RunDir | Out-Null

$childArgs = @(
    'powershell.exe', '-NoProfile', '-ExecutionPolicy', 'Bypass',
    '-File', ('"' + $PSCommandPath + '"'), '-Terminal',
    '-RunDir', ('"' + $RunDir + '"'), '-Ram', $Ram
)
if ($Distro) { $childArgs += @('-Distro', ('"' + $Distro + '"')) }
$child = Start-Process conhost.exe -ArgumentList $childArgs -PassThru

$recorder = $null
try {
    for ($i = 0; $i -lt 100 -and !(Test-Path (Join-Path $RunDir 'ready')); $i++) {
        if ($child.HasExited) { throw 'The demo terminal closed before capture' }
        Start-Sleep -Milliseconds 100
    }
    if (!(Test-Path (Join-Path $RunDir 'ready'))) { throw 'The demo terminal did not open' }
    $info = New-Object Diagnostics.ProcessStartInfo
    $info.FileName = $ffmpeg
    $info.Arguments = '-y -hide_banner -loglevel error -f gdigrab -framerate 30 -draw_mouse 0 -i "title=' + $title + '" -vf "scale=trunc(iw/2)*2:trunc(ih/2)*2" -an -c:v libx264 -preset veryfast -crf 18 -pix_fmt yuv420p -movflags +faststart "' + $output + '"'
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardInput = $true
    $recorder = [Diagnostics.Process]::Start($info)
    Start-Sleep -Seconds 1
    if ($recorder.HasExited) { throw "FFmpeg could not capture the demo window (exit $($recorder.ExitCode))" }
    New-Item -ItemType File -Path (Join-Path $RunDir 'go') | Out-Null
    for ($i = 0; $i -lt 180 -and !(Test-Path (Join-Path $RunDir 'done')); $i++) {
        if ($child.HasExited -or $recorder.HasExited) { throw 'The demo or capture ended early' }
        Start-Sleep -Milliseconds 500
    }
    if (!(Test-Path (Join-Path $RunDir 'done'))) { throw 'The guest demo did not finish' }
    Start-Sleep -Seconds 1
    $recorder.StandardInput.WriteLine('q')
    $recorder.StandardInput.Flush()
    if (!$recorder.WaitForExit(10000) -or $recorder.ExitCode -ne 0) { throw 'FFmpeg did not finish the video' }
    if ((Get-Content -LiteralPath (Join-Path $RunDir 'done') -Raw).Trim() -ne '0') {
        throw 'The guest demo reported a failure'
    }
    Write-Output "Recorded the live QEMU console to $output"
} finally {
    if ($null -ne $recorder -and !$recorder.HasExited) {
        $recorder.StandardInput.WriteLine('q')
        $recorder.StandardInput.Flush()
        if (!$recorder.WaitForExit(5000)) { $recorder.Kill() }
    }
    if (Test-Path -LiteralPath $RunDir) {
        Get-ChildItem -LiteralPath $RunDir -File | Remove-Item
        Remove-Item -LiteralPath $RunDir
    }
}
