<#
.SYNOPSIS
    Verifies the repository's license setup. Exits 1 on any problem.

.DESCRIPTION
    Checks that
      * LICENSE exists in the repository root, is the MIT License and names the
        copyright holder used in the source headers;
      * every tracked .pas file carries the "Licensed under the MIT License" header.
    Only git-tracked files are scanned, so build output and __history are ignored.

.EXAMPLE
    .\scripts\Check-License.ps1
#>

[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$RepoRoot = Split-Path $PSScriptRoot -Parent
$Holder   = 'Steffen Nyeland/FixedByCode'
$Problems = New-Object System.Collections.Generic.List[string]

$LicensePath = Join-Path $RepoRoot 'LICENSE'
if (-not (Test-Path $LicensePath)) {
    $Problems.Add('LICENSE is missing from the repository root')
} else {
    $Text = Get-Content $LicensePath -Raw
    if ($Text -notmatch '^\s*MIT License')             { $Problems.Add('LICENSE is not the MIT License') }
    if ($Text -notmatch [regex]::Escape($Holder))      { $Problems.Add("LICENSE does not name '$Holder'") }
    if ($Text -notmatch 'Copyright \(c\) \d{4}')       { $Problems.Add('LICENSE has no "Copyright (c) <year>" line') }
}

Push-Location $RepoRoot
try {
    $Files = git ls-files '*.pas'
    foreach ($File in $Files) {
        # The header sits in the first lines of the file; no need to read the rest.
        $Head = (Get-Content -LiteralPath $File -TotalCount 15) -join "`n"
        if ($Head -notmatch 'Licensed under the MIT License') {
            $Problems.Add("Missing license header: $File")
        }
    }
} finally {
    Pop-Location
}

if ($Problems.Count -gt 0) {
    $Problems | ForEach-Object { Write-Host "  FAIL  $_" -ForegroundColor Red }
    Write-Host "License check failed: $($Problems.Count) problem(s)." -ForegroundColor Red
    exit 1
}

Write-Host "License check passed: LICENSE ok, $(@($Files).Count) .pas files have the header." -ForegroundColor Green
