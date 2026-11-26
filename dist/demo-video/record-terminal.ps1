$ErrorActionPreference = 'Stop'
$scriptPath = (Resolve-Path (Join-Path $PSScriptRoot '..\..\scripts\record-workbench.ps1')).Path
& $scriptPath @args
exit $LASTEXITCODE
