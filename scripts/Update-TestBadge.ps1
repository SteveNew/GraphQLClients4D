<#
.SYNOPSIS
    Rebuilds docs/badges/tests-passed.svg from the current test run output.

.DESCRIPTION
    Builds both test projects with MSBuild, runs each DUnitX console executable,
    parses the "Tests Passed / Tests Failed" lines, then writes an SVG badge into
    docs/badges/tests-passed.svg.  No external services are contacted.

.EXAMPLE
    .\scripts\Update-TestBadge.ps1
#>

[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# ---------------------------------------------------------------------------
# Paths
# ---------------------------------------------------------------------------
$RepoRoot   = Split-Path $PSScriptRoot -Parent
$RsVars     = 'C:\Program Files (x86)\Embarcadero\Studio\37.0\bin\rsvars.bat'
$CoreDproj  = Join-Path $RepoRoot 'Core\Tests\GraphQL.Core.Tests.dproj'
$MondayDproj= Join-Path $RepoRoot 'Monday\Tests\GraphQL.Monday.Tests.dproj'
$BadgePath  = Join-Path $RepoRoot 'docs\badges\tests-passed.svg'

# Test executables land next to the .dproj (not Win32\Debug) in this repo layout
$CoreExe    = Join-Path $RepoRoot 'Core\Tests\GraphQL.Core.Tests.exe'
$MondayExe  = Join-Path $RepoRoot 'Monday\Tests\GraphQL.Monday.Tests.exe'

# ---------------------------------------------------------------------------
# Build
# ---------------------------------------------------------------------------
Write-Host 'Building Core tests...'
$build = cmd /c "`"$RsVars`" && msbuild `"$CoreDproj`" /t:Build /p:Config=Debug`;Platform=Win32 /v:quiet 2>&1"
if ($LASTEXITCODE -ne 0) { Write-Error "Core build failed:`n$build" }

Write-Host 'Building Monday tests...'
$build = cmd /c "`"$RsVars`" && msbuild `"$MondayDproj`" /t:Build /p:Config=Debug`;Platform=Win32 /v:quiet 2>&1"
if ($LASTEXITCODE -ne 0) { Write-Error "Monday build failed:`n$build" }

# ---------------------------------------------------------------------------
# Run tests and parse results
# ---------------------------------------------------------------------------
function Get-TestResults([string]$Exe) {
    $output = cmd /c "`"$Exe`" --no-gui 2>&1"
    $passed = 0; $failed = 0
    foreach ($line in $output) {
        if ($line -match 'Tests Passed\s*:\s*(\d+)')  { $passed = [int]$Matches[1] }
        if ($line -match 'Tests Failed\s*:\s*(\d+)')  { $failed += [int]$Matches[1] }
        if ($line -match 'Tests Errored\s*:\s*(\d+)') { $failed += [int]$Matches[1] }
    }
    [PSCustomObject]@{ Passed = $passed; Failed = $failed }
}

Write-Host 'Running Core tests...'
$core   = Get-TestResults $CoreExe
Write-Host "  Passed=$($core.Passed)  Failed=$($core.Failed)"

Write-Host 'Running Monday tests...'
$monday = Get-TestResults $MondayExe
Write-Host "  Passed=$($monday.Passed)  Failed=$($monday.Failed)"

$totalPassed = $core.Passed + $monday.Passed
$totalFailed = $core.Failed + $monday.Failed

if ($totalFailed -gt 0) {
    $label = "$totalFailed failed"
    $color = '#e05d44'   # red
} else {
    $label = "$totalPassed passed"
    $color = '#4c1'      # green
}

Write-Host "Badge: tests | $label"

# ---------------------------------------------------------------------------
# Generate SVG  (shields.io "flat" style, self-contained)
#
# Layout (px):  [  44  |        78        ]  = 122 total
#               "tests"    "$label"
# Text coords are in the 0.1-scaled space (multiply display px by 10).
# ---------------------------------------------------------------------------
$leftW  = 44    # label section width
$rightW = 78    # value section width
$totalW = $leftW + $rightW   # 122

$leftCx  = [int]($leftW  / 2 * 10)   # 220
$rightCx = [int](($leftW + $rightW / 2) * 10)  # 830

$svg = @"
<svg xmlns="http://www.w3.org/2000/svg" width="$totalW" height="20" role="img" aria-label="tests: $label">
  <title>tests: $label</title>
  <linearGradient id="s" x2="0" y2="100%">
    <stop offset="0" stop-color="#bbb" stop-opacity=".1"/>
    <stop offset="1" stop-opacity=".1"/>
  </linearGradient>
  <clipPath id="r">
    <rect width="$totalW" height="20" rx="3" fill="#fff"/>
  </clipPath>
  <g clip-path="url(#r)">
    <rect width="$leftW" height="20" fill="#555"/>
    <rect x="$leftW" width="$rightW" height="20" fill="$color"/>
    <rect width="$totalW" height="20" fill="url(#s)"/>
  </g>
  <g fill="#fff" text-anchor="middle" font-family="DejaVu Sans,Verdana,Geneva,sans-serif" font-size="110">
    <text aria-hidden="true" x="$leftCx" y="150" fill="#010101" fill-opacity=".3" transform="scale(.1)" textLength="290" lengthAdjust="spacing">tests</text>
    <text x="$leftCx" y="140" transform="scale(.1)" textLength="290" lengthAdjust="spacing">tests</text>
    <text aria-hidden="true" x="$rightCx" y="150" fill="#010101" fill-opacity=".3" transform="scale(.1)" textLength="640" lengthAdjust="spacing">$label</text>
    <text x="$rightCx" y="140" transform="scale(.1)" textLength="640" lengthAdjust="spacing">$label</text>
  </g>
</svg>
"@

# Write with UTF-8, no BOM (GitHub renders BOM-prefixed SVGs as raw text)
[System.IO.File]::WriteAllText($BadgePath, $svg.TrimStart(), [System.Text.UTF8Encoding]::new($false))

Write-Host "Badge written to $BadgePath"
if ($totalFailed -gt 0) {
    Write-Warning "$totalFailed test(s) failed — badge shows failure state."
    exit 1
}
