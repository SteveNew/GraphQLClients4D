<#
.SYNOPSIS
    Regenerates the palette icons for TMondayConnection, TMondayDataSet, TGraphQLQuery and TGraphQLConnection.

.DESCRIPTION
    Draws both icons with System.Drawing and writes, per component, into resources\:
      <name>16.bmp, <name>.bmp (24x24), <name>32.bmp   32-bit bitmaps with alpha
      <name>128.png                                    128x128 PNG with alpha
    They are packed into GraphQLClients4D_Icons.res (TName, TName16, TName32 as BITMAP,
    TName128_PNG as RCDATA - the same naming FireDAC's own glyph resource uses).

    Geometry is defined once on a 32-unit grid and scaled to each size, so the sizes stay
    consistent. Colours: FireDAC blue for the "dataset/connection" part, monday.com brand
    colours for the mark.

.EXAMPLE
    .\scripts\New-ComponentIcons.ps1
#>

[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

$OutDir = Join-Path (Split-Path $PSScriptRoot -Parent) 'resources'

$Blue      = [System.Drawing.Color]::FromArgb(255, 0x3F, 0x7B, 0xB6)
$BlueDark  = [System.Drawing.Color]::FromArgb(255, 0x2A, 0x5C, 0x8F)
$White     = [System.Drawing.Color]::FromArgb(255, 0xFF, 0xFF, 0xFF)
$MonRed    = [System.Drawing.Color]::FromArgb(255, 0xFF, 0x3D, 0x57)
$MonYellow = [System.Drawing.Color]::FromArgb(255, 0xFF, 0xCB, 0x00)
$MonGreen  = [System.Drawing.Color]::FromArgb(255, 0x00, 0xCA, 0x72)
$GqlPink   = [System.Drawing.Color]::FromArgb(255, 0xE1, 0x00, 0x98)   # GraphQL brand magenta

function New-Canvas([int]$Size) {
    $bmp = New-Object System.Drawing.Bitmap $Size, $Size, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode     = 'AntiAlias'
    $g.PixelOffsetMode   = 'HighQuality'
    $g.Clear([System.Drawing.Color]::Transparent)
    $g.ScaleTransform($Size / 32.0, $Size / 32.0)   # draw on a 32-unit grid
    [pscustomobject]@{ Bitmap = $bmp; G = $g }
}

function Fill-RoundRect($g, $color, [single]$x, [single]$y, [single]$w, [single]$h, [single]$r) {
    $path = New-Object System.Drawing.Drawing2D.GraphicsPath
    $d = $r * 2
    $path.AddArc($x, $y, $d, $d, 180, 90)
    $path.AddArc($x + $w - $d, $y, $d, $d, 270, 90)
    $path.AddArc($x + $w - $d, $y + $h - $d, $d, $d, 0, 90)
    $path.AddArc($x, $y + $h - $d, $d, $d, 90, 90)
    $path.CloseFigure()
    $brush = New-Object System.Drawing.SolidBrush $color
    $g.FillPath($brush, $path)
    $brush.Dispose(); $path.Dispose()
}

function Draw-Pill($g, $color, [single]$x1, [single]$y1, [single]$x2, [single]$y2, [single]$width) {
    $pen = New-Object System.Drawing.Pen $color, $width
    $pen.StartCap = 'Round'; $pen.EndCap = 'Round'
    $g.DrawLine($pen, $x1, $y1, $x2, $y2)
    $pen.Dispose()
}

function Fill-Dot($g, $color, [single]$cx, [single]$cy, [single]$r) {
    $brush = New-Object System.Drawing.SolidBrush $color
    $g.FillEllipse($brush, $cx - $r, $cy - $r, 2 * $r, 2 * $r)
    $brush.Dispose()
}

# The monday.com mark: two slanted bars and a dot. $s scales it, ($ox,$oy) places its origin.
function Draw-Mark($g, [single]$ox, [single]$oy, [single]$s) {
    Draw-Pill $g $MonRed    ($ox + 3.0 * $s) ($oy + 15.0 * $s) ($ox + 7.5 * $s)  ($oy + 5.0 * $s) (5.0 * $s)
    Draw-Pill $g $MonYellow ($ox + 12.0 * $s) ($oy + 15.0 * $s) ($ox + 16.5 * $s) ($oy + 5.0 * $s) (5.0 * $s)
    Fill-Dot  $g $MonGreen  ($ox + 22.0 * $s) ($oy + 14.0 * $s) (3.1 * $s)
}

# TMondayConnection: the monday mark with a blue plug (the connection) above it.
function Draw-Connection($g) {
    # plug: body, two prongs, cable down to the mark
    Fill-RoundRect $g $Blue 16 8 13 10 2
    Fill-RoundRect $g $Blue 18.5 3 2.4 6 1
    Fill-RoundRect $g $Blue 24.1 3 2.4 6 1
    Fill-RoundRect $g $Blue 21 17 3 4 1
    Draw-Mark $g 0 15 1.0
}

# TMondayDataSet: a blue table window with the monday mark as a badge at the bottom left.
function Draw-DataSet($g) {
    Fill-RoundRect $g $Blue 10 3 20 17 2
    Fill-RoundRect $g $BlueDark 10 3 20 5 2
    $white = New-Object System.Drawing.SolidBrush $White
    foreach ($row in 0, 1) {
        foreach ($col in 0, 1) {
            $g.FillRectangle($white, (12.5 + $col * 8), (11 + $row * 4.5), 6, 2.5)
        }
    }
    $white.Dispose()
    Draw-Mark $g 0 16 0.8
}

# TGraphQLQuery: a blue tile with curly braces (text you write, not a monday board) and the
# GraphQL-magenta dot that TGraphQLConnection also carries.
function Draw-Query($g) {
    $g.TranslateTransform(-2, -1.5)   # tile and braces sit up-left to leave room for the dot
    Fill-RoundRect $g $Blue 3 4 26 24 4
    $pen = New-Object System.Drawing.Pen $White, 2.4
    $pen.StartCap = 'Round'; $pen.EndCap = 'Round'; $pen.LineJoin = 'Round'
    $left  = [System.Drawing.PointF[]]@(
        (New-Object System.Drawing.PointF 14.5, 9), (New-Object System.Drawing.PointF 12.5, 10.5),
        (New-Object System.Drawing.PointF 12.5, 14), (New-Object System.Drawing.PointF 10, 16),
        (New-Object System.Drawing.PointF 12.5, 18), (New-Object System.Drawing.PointF 12.5, 21.5),
        (New-Object System.Drawing.PointF 14.5, 23))
    $right = [System.Drawing.PointF[]]@($left | ForEach-Object { New-Object System.Drawing.PointF (32 - $_.X), $_.Y })
    $g.DrawLines($pen, $left)
    $g.DrawLines($pen, $right)
    $pen.Dispose()
    $g.TranslateTransform(2, 1.5)
    Fill-Dot $g $GqlPink 25 25 5
}

# TGraphQLConnection: the same blue plug as TMondayConnection, centred and larger, with a
# GraphQL-magenta dot instead of the monday mark - a connection to any GraphQL API.
function Draw-GraphQLConnection($g) {
    Fill-RoundRect $g $Blue 11 2 2.8 7 1
    Fill-RoundRect $g $Blue 18.2 2 2.8 7 1
    Fill-RoundRect $g $Blue 7 8 18 13 2.5
    Fill-RoundRect $g $Blue 14.3 20 3.4 8 1
    Fill-Dot $g $GqlPink 25 25 5
}

function Save-Icon($Draw, [int]$Size, [string]$Path, [string]$Format) {
    $c = New-Canvas $Size
    try {
        & $Draw $c.G
        if ($Format -eq 'png') { $c.Bitmap.Save($Path, [System.Drawing.Imaging.ImageFormat]::Png) }
        else                   { $c.Bitmap.Save($Path, [System.Drawing.Imaging.ImageFormat]::Bmp) }
    } finally {
        $c.G.Dispose(); $c.Bitmap.Dispose()
    }
}

$Components = @(
    @{ Name = 'tmondayconnection'; Draw = ${function:Draw-Connection} },
    @{ Name = 'tmondaydataset';    Draw = ${function:Draw-DataSet} },
    @{ Name = 'tgraphqlquery';     Draw = ${function:Draw-Query} },
    @{ Name = 'tgraphqlconnection'; Draw = ${function:Draw-GraphQLConnection} }
)

foreach ($comp in $Components) {
    $base = Join-Path $OutDir $comp.Name
    Save-Icon $comp.Draw 16  "${base}16.bmp"  'bmp'
    Save-Icon $comp.Draw 24  "${base}.bmp"    'bmp'
    Save-Icon $comp.Draw 32  "${base}32.bmp"  'bmp'
    Save-Icon $comp.Draw 128 "${base}128.png" 'png'
    Write-Host "Wrote $($comp.Name) icons (16/24/32 bmp, 128 png)"
}

# ---------------------------------------------------------------------------
# Resource file
# The Delphi resource compiler (cgrc) rejects 32-bit bitmaps, which the palette needs for
# alpha. So the .res is written directly: BITMAP (type 2) entries hold the DIB data of the
# .bmp files, RCDATA (type 10) entries hold the PNG bytes - the layout of FireDAC's glyph .dcr.
# ---------------------------------------------------------------------------
function New-ResEntry([uint16]$Type, [string]$Name, [byte[]]$Data) {
    $ms = New-Object System.IO.MemoryStream
    $bw = New-Object System.IO.BinaryWriter $ms
    $nameBytes = [System.Text.Encoding]::Unicode.GetBytes($Name.ToUpperInvariant() + [char]0)
    $headerSize = 8 + 4 + $nameBytes.Length + 16        # sizes + type(0xFFFF,id) + name + fixed tail
    $pad = (4 - ($headerSize % 4)) % 4
    $headerSize += $pad
    $bw.Write([uint32]$Data.Length)
    $bw.Write([uint32]$headerSize)
    $bw.Write([uint16]0xFFFF); $bw.Write($Type)
    $bw.Write($nameBytes)
    if ($pad) { $bw.Write((New-Object byte[] $pad)) }
    $bw.Write([uint32]0)           # data version
    $bw.Write([uint16]0x0030)      # memory flags: MOVEABLE | PURE
    $bw.Write([uint16]0)           # language
    $bw.Write([uint32]0)           # version
    $bw.Write([uint32]0)           # characteristics
    $bw.Write($Data)
    $dataPad = (4 - ($Data.Length % 4)) % 4
    if ($dataPad) { $bw.Write((New-Object byte[] $dataPad)) }
    $bw.Flush()
    , $ms.ToArray()
}

$res = New-Object System.IO.MemoryStream
# Empty leading entry required by the .res format
$res.Write([byte[]](0,0,0,0, 0x20,0,0,0, 0xFF,0xFF,0,0, 0xFF,0xFF,0,0, 0,0,0,0, 0,0,0,0, 0,0,0,0, 0,0,0,0), 0, 32)

foreach ($comp in $Components) {
    $base = Join-Path $OutDir $comp.Name
    $resName = switch ($comp.Name) {
        'tmondayconnection' { 'TMondayConnection' }
        'tmondaydataset'    { 'TMondayDataSet' }
        'tgraphqlquery'     { 'TGraphQLQuery' }
        'tgraphqlconnection' { 'TGraphQLConnection' }
    }
    foreach ($pair in @(@('', "$base.bmp"), @('16', "${base}16.bmp"), @('32', "${base}32.bmp"))) {
        $bmp = [System.IO.File]::ReadAllBytes($pair[1])
        $dib = New-Object byte[] ($bmp.Length - 14)
        [Array]::Copy($bmp, 14, $dib, 0, $dib.Length)       # drop the 14-byte BITMAPFILEHEADER
        $e = New-ResEntry 2 ($resName + $pair[0]) $dib
        $res.Write($e, 0, $e.Length)
    }
    $e = New-ResEntry 10 ($resName + '128_PNG') ([System.IO.File]::ReadAllBytes("${base}128.png"))
    $res.Write($e, 0, $e.Length)
}
$resPath = Join-Path $OutDir 'GraphQLClients4D_Icons.res'
[System.IO.File]::WriteAllBytes($resPath, $res.ToArray())
Write-Host "Wrote $resPath"
