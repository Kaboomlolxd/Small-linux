[CmdletBinding()]
param(
    [switch]$Terminal,
    [switch]$TerminalOnly,
    [switch]$ShowVga,
    [string]$RunDir,
    [string]$Distro,
    [int]$Ram = 6
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$wslArgs = @()
if ($Distro) { $wslArgs = @('-d', $Distro) }
$output = Join-Path $root $(if ($TerminalOnly) { 'dist/demo-video/tiny-linux-terminal-full.mp4' } else { 'dist/demo-video/tiny-linux-showcase.mp4' })

if ($Terminal) {
    $title = Split-Path -Leaf $RunDir
    $Host.UI.RawUI.WindowTitle = $title
    $Host.UI.RawUI.BackgroundColor = 'Black'
    $Host.UI.RawUI.ForegroundColor = 'Gray'
    & mode.com con: cols=112 lines=38 | Out-Null
    [Console]::Clear()
    Write-Host '  TINY SERIAL LINUX  /  LIVE QEMU 486' -ForegroundColor Cyan
    Write-Host '  BusyBox shell + HTTP downloads + XMODEM upload'
    Write-Host '  Terminal games run as separate i386 programs from RAM'
    Write-Host '  Preparing clean QEMU boot; the guest starts as soon as capture is ready'
    New-Item -ItemType File -Path (Join-Path $RunDir 'ready') | Out-Null
    $rc = 1
    try {
        for ($i = 0; $i -lt 180 -and !(Test-Path (Join-Path $RunDir 'go')); $i++) {
            Start-Sleep -Milliseconds 100
        }
        if (!(Test-Path (Join-Path $RunDir 'go'))) { throw 'Screen capture did not start' }
        Push-Location $root
        try {
            $profile = if ($TerminalOnly) { 'experiments/kernel-elf/elf-486-full-nosnake-showcase' } else { 'experiments/kernel-elf/elf-486-full-vga' }
            $log = 'dist/demo-video/' + [IO.Path]::GetFileNameWithoutExtension($output) + '-serial.txt'
            $smokeArgs = @('scripts/smoke.py', $profile, '--cpu', '486', '--ram', "$Ram", '--full-demo', '--showcase-dir', 'dist/games', '--log', $log, '--live')
            if ($ShowVga) { $smokeArgs += '--show-vga' }
            & wsl.exe @wslArgs -- python3 @smokeArgs
            $rc = $LASTEXITCODE
        } finally { Pop-Location }
    } finally {
        Set-Content -LiteralPath (Join-Path $RunDir 'done') -Value $rc
        Start-Sleep -Seconds 4
    }
    exit $rc
}

$ffmpeg = (Get-Command ffmpeg.exe).Source
$outputDir = Split-Path -Parent $output
New-Item -ItemType Directory -Force -Path $outputDir | Out-Null
$title = 'Tiny Linux Showcase ' + [Guid]::NewGuid().ToString('N').Substring(0, 8)
$RunDir = Join-Path ([IO.Path]::GetTempPath()) $title
New-Item -ItemType Directory -Path $RunDir | Out-Null
$displayHelp = (& wsl.exe @wslArgs -- qemu-system-i386 -display help 2>&1 | Out-String)
$showVga = !$TerminalOnly -and ($displayHelp -match '(?m)^\s*(gtk|sdl|cocoa)\s*$')
$captureInput = if ($showVga) { 'desktop' } else { 'title=' + $title }

$childArgs = @(
    'powershell.exe', '-NoProfile', '-ExecutionPolicy', 'Bypass',
    '-File', ('"' + $PSCommandPath + '"'), '-Terminal',
    '-RunDir', ('"' + $RunDir + '"'), '-Ram', $Ram
)
if ($Distro) { $childArgs += @('-Distro', ('"' + $Distro + '"')) }
if ($showVga) { $childArgs += '-ShowVga' }
if ($TerminalOnly) { $childArgs += '-TerminalOnly' }
$child = Start-Process conhost.exe -ArgumentList $childArgs -PassThru

$recorder = $null
try {
    for ($i = 0; $i -lt 150 -and !(Test-Path (Join-Path $RunDir 'ready')); $i++) {
        if ($child.HasExited) { throw 'The demo terminal closed before capture' }
        Start-Sleep -Milliseconds 100
    }
    if (!(Test-Path (Join-Path $RunDir 'ready'))) { throw 'The demo terminal did not open' }
    $info = New-Object Diagnostics.ProcessStartInfo
    $info.FileName = $ffmpeg
    $info.Arguments = '-y -hide_banner -loglevel error -f gdigrab -framerate 30 -draw_mouse 0 -i "' + $captureInput + '" -vf "scale=trunc(iw/2)*2:trunc(ih/2)*2" -an -c:v libx264 -preset veryfast -crf 18 -pix_fmt yuv420p -movflags +faststart "' + $output + '"'
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardInput = $true
    $recorder = [Diagnostics.Process]::Start($info)
    Start-Sleep -Seconds 1
    if ($recorder.HasExited) { throw "FFmpeg could not capture the demo window (exit $($recorder.ExitCode))" }
    New-Item -ItemType File -Path (Join-Path $RunDir 'go') | Out-Null
    for ($i = 0; $i -lt 720 -and !(Test-Path (Join-Path $RunDir 'done')); $i++) {
        if ($child.HasExited -or $recorder.HasExited) { throw 'The demo or capture ended early' }
        Start-Sleep -Milliseconds 500
    }
    if (!(Test-Path (Join-Path $RunDir 'done'))) { throw 'The guest demo did not finish within six minutes' }
    Start-Sleep -Seconds 1
    $recorder.StandardInput.WriteLine('q')
    $recorder.StandardInput.Flush()
    if (!$recorder.WaitForExit(10000) -or $recorder.ExitCode -ne 0) { throw 'FFmpeg did not finish the video' }
    if ((Get-Content -LiteralPath (Join-Path $RunDir 'done') -Raw).Trim() -ne '0') {
        throw 'The guest demo reported a failure'
    }
    if (!(Test-Path -LiteralPath $output) -or (Get-Item -LiteralPath $output).Length -lt 100000) {
        throw 'The captured video is missing or unexpectedly small'
    }
    Write-Output "Recorded the live QEMU showcase to $output"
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
