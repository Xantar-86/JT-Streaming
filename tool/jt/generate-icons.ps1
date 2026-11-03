<#
.SYNOPSIS
  Genereert alle iconen en de aanmeldachtergrond van NibeO Streaming reproduceerbaar uit de bronbeelden.

.DESCRIPTION
  Bron: assets/jt/source/ (kopieën van de NibeO-beelden, SHA-256 gecontroleerd).
  Uitvoer:
    - assets/jt/icon.png                       (512x512, in-app icoon)
    - web/icons/Icon-*.png                     (icons_launcher, daarna overschreven met New-FullLogo)
    - web/favicon.png                          (32x32)
    - web/favicon.ico, windows/runner/resources/app_icon.ico (lagen 16/32/48/64/256)
    - assets/jt/login_background.jpg           (1600 px breed, achtergrond aanmeldpagina)
    - android/app/src/production/res/          (launcher-icoon, adaptive + monochroom icoon,
                                                TV-banner uit het brede logo, achtergrondkleur)
  Het icoon is het afgeronde vierkant uit NibeO_Streaming_icoon.png; de zwarte hoeken erbuiten
  worden doorzichtig ($iconFrame). Het brede logo (TV-banner) is het blok "NibeO / STREAMING"
  uit NibeO_Streaming_achtergrond.png ($wideLogo). Alle formaten in één stap verkleind
  (HighQualityBicubic), zonder eigen ontwerp.
  Idempotent: bestanden worden alleen herschreven als de inhoud verandert.

.PARAMETER SourceDir
  Optioneel: map met nieuwe NibeO_Streaming_icoon.png/NibeO_Streaming_achtergrond.png. Ze worden naar
  assets/jt/source/ gekopieerd. Pas daarna de verwachte hashes (en zo nodig $iconFrame/$wideLogo) hieronder aan.
#>
[CmdletBinding()]
param(
  [string]$SourceDir
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$flutterRoot = if ($env:JT_FLUTTER_ROOT) { $env:JT_FLUTTER_ROOT } else { 'C:\paperclip\tools\flutter-3.35.7\flutter' }
$dart = Join-Path $flutterRoot 'bin\dart.bat'
if (-not (Test-Path $dart)) { throw "Dart niet gevonden: $dart (zet `$env:JT_FLUTTER_ROOT)" }

# Verwachte SHA-256 van de bronbeelden (NibeO, aangeleverd door de board op 3/11/2026).
$iconSource = 'NibeO_Streaming_icoon.png'
$backgroundSource = 'NibeO_Streaming_achtergrond.png'
Add-Type -AssemblyName System.Drawing
$expected = [ordered]@{
  $iconSource      = '983B7B7E3E2B36B9E8518E407AE878953DEAE8A5D24CC55DEDD0D98455FAA97F'
  $backgroundSource = '950EF7A38F85AAFBD5060993B3592A925F20362B647E30246BC93A12BA3DC8B0'
}

# Afgerond vierkant in het icoon (1254x1254), gemeten op de rand: x 25-1220, y 36-1231, hoekradius
# ~278 px. Hier 2 px naar binnen, zodat er geen donkere rand van de zwarte hoeken meekomt.
$iconFrame = @{ X = 27; Y = 38; Size = 1192; Radius = 276 }
# Blok "NibeO / STREAMING" in de achtergrond (1672x941), 16:9 voor de TV-banner.
$wideLogo = @{ X = 160; Y = 62; Width = 1351; Height = 760 }
# Achtergrondkleur NibeO (#03060E): adaptive icon, maskable web-iconen, TV-banner.
$brandBackground = [System.Drawing.Color]::FromArgb(255, 0x03, 0x06, 0x0E)

$srcDir = Join-Path $repo 'assets\jt\source'
if ($SourceDir) {
  foreach ($name in $expected.Keys) {
    Copy-Item -LiteralPath (Join-Path $SourceDir $name) -Destination (Join-Path $srcDir $name) -Force
  }
}
foreach ($name in $expected.Keys) {
  $file = Join-Path $srcDir $name
  if (-not (Test-Path $file)) { throw "Bronbeeld ontbreekt: $file" }
  $hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $file).Hash
  if ($hash -ne $expected[$name]) { throw "SHA-256 van $name klopt niet: $hash (verwacht $($expected[$name]))" }
}
Write-Host "Bronbeelden OK (SHA-256)."

function Write-IfChanged([string]$tmp, [string]$target) {
  if ((Test-Path $target) -and ((Get-FileHash $tmp).Hash -eq (Get-FileHash $target).Hash)) {
    Remove-Item $tmp
    return $false
  }
  Move-Item -Force $tmp $target
  return $true
}

function Set-Quality([System.Drawing.Graphics]$g) {
  $g.CompositingQuality = [System.Drawing.Drawing2D.CompositingQuality]::HighQuality
  $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
  $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
  $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
}

# 1. Het icoon zonder zwarte hoeken: het afgeronde vierkant met een anti-aliased rand op een
#    doorzichtig canvas ($iconFrame.Size px). Alle iconen hieronder komen hieruit.
function New-IconMaster {
  $f = $iconFrame
  $src = [System.Drawing.Image]::FromFile((Join-Path $srcDir $iconSource))
  $bmp = [System.Drawing.Bitmap]::new($f.Size, $f.Size, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $brush = [System.Drawing.TextureBrush]::new($src)
  $path = [System.Drawing.Drawing2D.GraphicsPath]::new()
  try {
    Set-Quality $g
    $g.Clear([System.Drawing.Color]::Transparent)
    $brush.TranslateTransform(-$f.X, -$f.Y)
    $d = 2 * $f.Radius
    $e = $f.Size - $d
    $path.AddArc(0, 0, $d, $d, 180, 90)
    $path.AddArc($e, 0, $d, $d, 270, 90)
    $path.AddArc($e, $e, $d, $d, 0, 90)
    $path.AddArc(0, $e, $d, $d, 90, 90)
    $path.CloseFigure()
    $g.FillPath($brush, $path)
  } finally { $path.Dispose(); $brush.Dispose(); $g.Dispose(); $src.Dispose() }
  return $bmp
}
$iconMaster = New-IconMaster

# Volledig icoon in elk formaat; -Background/-Scale: op een vlak in de NibeO-achtergrondkleur,
# icoon op $Scale van de breedte (maskable web-iconen).
function New-FullLogo([int]$size, [double]$Scale = 1.0, [switch]$Background) {
  $bmp = [System.Drawing.Bitmap]::new($size, $size, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  try {
    Set-Quality $g
    $g.Clear($(if ($Background) { $brandBackground } else { [System.Drawing.Color]::Transparent }))
    $logo = [int][Math]::Round($size * $Scale)
    $offset = [int](($size - $logo) / 2)
    $g.DrawImage($iconMaster, $offset, $offset, $logo, $logo)
  } finally { $g.Dispose() }
  return $bmp
}

function Get-PngBytes([System.Drawing.Bitmap]$bmp) {
  $ms = [IO.MemoryStream]::new()
  try { $bmp.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png); return , $ms.ToArray() } finally { $ms.Dispose(); $bmp.Dispose() }
}

function Save-Png([System.Drawing.Bitmap]$bmp, [string]$target) {
  [IO.File]::WriteAllBytes("$target.tmp", (Get-PngBytes $bmp))
  return Write-IfChanged "$target.tmp" $target
}

# ICO met PNG-lagen (Windows Vista+ en alle browsers). $layers: @(@{ Size = 16; Png = [byte[]] }, ...).
function Write-Ico([object[]]$layers, [string]$target) {
  $ms = [IO.MemoryStream]::new()
  $w = [IO.BinaryWriter]::new($ms)
  $w.Write([uint16]0); $w.Write([uint16]1); $w.Write([uint16]$layers.Count)
  $offset = 6 + 16 * $layers.Count
  foreach ($l in $layers) {
    $dim = if ($l.Size -ge 256) { 0 } else { $l.Size }
    $w.Write([byte]$dim); $w.Write([byte]$dim); $w.Write([byte]0); $w.Write([byte]0)
    $w.Write([uint16]1); $w.Write([uint16]32)
    $w.Write([uint32]$l.Png.Length); $w.Write([uint32]$offset)
    $offset += $l.Png.Length
  }
  foreach ($l in $layers) { $w.Write($l.Png) }
  $w.Flush()
  [IO.File]::WriteAllBytes("$target.tmp", $ms.ToArray())
  $w.Dispose()
  return Write-IfChanged "$target.tmp" $target
}

# 2. In-app icoon (512x512).
if (Save-Png (New-FullLogo 512) (Join-Path $repo 'assets\jt\icon.png')) { Write-Host 'assets/jt/icon.png bijgewerkt.' } else { Write-Host 'assets/jt/icon.png ongewijzigd.' }

# 3. Web- en Windows-iconen met icons_launcher (zelfde tool als upstream), daarna overschreven.
Push-Location $repo
try {
  & $dart run icons_launcher:create --path tool/jt/icons_launcher-jt.yaml
  if ($LASTEXITCODE -ne 0) { throw "icons_launcher faalde (exit $LASTEXITCODE)" }
} finally { Pop-Location }

# web/favicon.png (32 px) vervangt de versie van icons_launcher.
if (Save-Png (New-FullLogo 32) (Join-Path $repo 'web\favicon.png')) { Write-Host 'web/favicon.png bijgewerkt.' }

# Web-app-iconen: overschrijf de uitvoer van icons_launcher, zodat alle formaten uit één resampler komen.
# Maskable = icoon op 80 % op de NibeO-achtergrond (veilige zone van de W3C-spec: cirkel van 80 %).
foreach ($icon in @(
    @{ Size = 192; File = 'Icon-192.png' }, @{ Size = 512; File = 'Icon-512.png' },
    @{ Size = 192; File = 'Icon-maskable-192.png'; Maskable = $true }, @{ Size = 512; File = 'Icon-maskable-512.png'; Maskable = $true })) {
  $bmp = if ($icon.ContainsKey('Maskable')) { New-FullLogo $icon.Size -Scale 0.8 -Background } else { New-FullLogo $icon.Size }
  if (Save-Png $bmp (Join-Path $repo "web\icons\$($icon.File)")) { Write-Host "web/icons/$($icon.File) bijgewerkt." }
}

# Eén .ico voor web en de Windows-runner, alle lagen uit het volledige icoon (doorzichtige hoeken).
$icoLayers = foreach ($size in 16, 32, 48, 64, 256) { @{ Size = $size; Png = (Get-PngBytes (New-FullLogo $size)) } }
foreach ($ico in 'web\favicon.ico', 'windows\runner\resources\app_icon.ico') {
  if (Write-Ico $icoLayers (Join-Path $repo $ico)) { Write-Host "$($ico -replace '\\', '/') bijgewerkt." }
}

# 4. Achtergrond van de aanmeldpagina (JtTheme.loginBackgroundAsset): 1600 px breed, JPEG.
#    System.Drawing kan geen WebP schrijven, en een PNG van dit beeld blijft ruim boven 1 MB.
$bgTarget = Join-Path $repo 'assets\jt\login_background.jpg'
$bgWidth = 1600
$bgQuality = 80
$src = [System.Drawing.Image]::FromFile((Join-Path $srcDir $backgroundSource))
try {
  $bgHeight = [int][Math]::Round($src.Height * $bgWidth / $src.Width)
  $bmp = [System.Drawing.Bitmap]::new($bgWidth, $bgHeight, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  try {
    Set-Quality $g
    $g.DrawImage($src, 0, 0, $bgWidth, $bgHeight)
  } finally { $g.Dispose() }
  $jpeg = [System.Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object MimeType -eq 'image/jpeg'
  $params = [System.Drawing.Imaging.EncoderParameters]::new(1)
  $params.Param[0] = [System.Drawing.Imaging.EncoderParameter]::new([System.Drawing.Imaging.Encoder]::Quality, [long]$bgQuality)
  try { $bmp.Save("$bgTarget.tmp", $jpeg, $params) } finally { $bmp.Dispose() }
} finally { $src.Dispose() }
if (Write-IfChanged "$bgTarget.tmp" $bgTarget) { Write-Host 'assets/jt/login_background.jpg bijgewerkt.' }
Write-Host "assets/jt/login_background.jpg: $((Get-Item $bgTarget).Length) bytes"

# 5. Android (production-flavor): launcher-icoon, adaptive icon, monochroom icoon en TV-banner.
#    Alleen android/app/src/production/res/; main/ en development/ blijven upstream.
$androidRes = Join-Path $repo 'android\app\src\production\res'

# Icoon op een canvas van $canvas px, $logo px groot en gecentreerd. -Mono: wit silhouet,
# dekking = helderheid van het icoon (de lichtgevende lijnen en letters), voor het monochrome (themed) icoon.
function New-AndroidIcon([int]$canvas, [int]$logo, [switch]$Mono) {
  $bmp = New-FullLogo $canvas -Scale ($logo / $canvas)
  if ($Mono) {
    $rect = [System.Drawing.Rectangle]::new(0, 0, $canvas, $canvas)
    $data = $bmp.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadWrite, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    try {
      $px = [byte[]]::new($data.Stride * $canvas)
      [Runtime.InteropServices.Marshal]::Copy($data.Scan0, $px, 0, $px.Length)
      for ($i = 0; $i -lt $px.Length; $i += 4) {
        # BGRA; luminantie 0,35-0,75 -> dekking 0-1
        $lum = (0.0722 * $px[$i] + 0.7152 * $px[$i + 1] + 0.2126 * $px[$i + 2]) / 255
        $cov = [Math]::Min(1, [Math]::Max(0, ($lum - 0.35) / 0.4))
        $px[$i + 3] = [byte][Math]::Round($px[$i + 3] * $cov)
        $px[$i] = 255; $px[$i + 1] = 255; $px[$i + 2] = 255
      }
      [Runtime.InteropServices.Marshal]::Copy($px, 0, $data.Scan0, $px.Length)
    } finally { $bmp.UnlockBits($data) }
  }
  return $bmp
}

# Breed logo (TV-banner, 16:9): het blok $wideLogo uit de achtergrond, paginavullend.
function New-AndroidBanner([int]$width, [int]$height) {
  $bmp = [System.Drawing.Bitmap]::new($width, $height, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $src = [System.Drawing.Image]::FromFile((Join-Path $srcDir $backgroundSource))
  try {
    Set-Quality $g
    $g.Clear($brandBackground)
    $from = [System.Drawing.Rectangle]::new($wideLogo.X, $wideLogo.Y, $wideLogo.Width, $wideLogo.Height)
    $to = [System.Drawing.Rectangle]::new(0, 0, $width, $height)
    $g.DrawImage($src, $to, $from, [System.Drawing.GraphicsUnit]::Pixel)
  } finally { $g.Dispose(); $src.Dispose() }
  return $bmp
}

$androidChanged = 0
# mdpi = 1x. Legacy-icoon 48 dp (volledig icoon); adaptive 108 dp met het icoon op 72 dp
# (het zichtbare deel na het masker), zodat "NibeO" en "STREAMING" ook in een rond masker heel blijven.
foreach ($d in @(@('mdpi', 1.0), @('hdpi', 1.5), @('xhdpi', 2.0), @('xxhdpi', 3.0), @('xxxhdpi', 4.0))) {
  $dir = Join-Path $androidRes "mipmap-$($d[0])"
  $legacy = [int](48 * $d[1]); $canvas = [int](108 * $d[1]); $logo = [int](72 * $d[1])
  if (Save-Png (New-AndroidIcon $legacy $legacy) (Join-Path $dir 'ic_launcher.png')) { $androidChanged++ }
  if (Save-Png (New-AndroidIcon $canvas $logo) (Join-Path $dir 'ic_launcher_foreground.png')) { $androidChanged++ }
  if (Save-Png (New-AndroidIcon $canvas $logo -Mono) (Join-Path $dir 'ic_launcher_monochrome.png')) { $androidChanged++ }
}
# TV-banner: 320x180 = xhdpi (160x90 dp), plus hogere dichtheden. drawable-nodpi overschrijft de
# upstream-banner van main/ voor deze flavor, zodat die nooit gekozen kan worden.
foreach ($b in @(@('drawable-nodpi', 320, 180), @('drawable-xhdpi', 320, 180), @('drawable-xxhdpi', 480, 270), @('drawable-xxxhdpi', 640, 360))) {
  $dir = Join-Path $androidRes $b[0]
  New-Item -ItemType Directory -Force $dir | Out-Null
  if (Save-Png (New-AndroidBanner $b[1] $b[2]) (Join-Path $dir 'app_banner.png')) { $androidChanged++ }
}
# Achtergrondkleur van het adaptive icon.
$hex = '#FF{0:X2}{1:X2}{2:X2}' -f $brandBackground.R, $brandBackground.G, $brandBackground.B
$colors = Join-Path $androidRes 'values\colors.xml'
$colorsXml = "<?xml version=`"1.0`" encoding=`"utf-8`"?>`n<resources>`n  <!-- NibeO Streaming: gegenereerd door tool/jt/generate-icons.ps1 -->`n  <color name=`"ic_launcher_background`">$hex</color>`n</resources>`n"
[IO.File]::WriteAllText("$colors.tmp", $colorsXml, [Text.UTF8Encoding]::new($false))
if (Write-IfChanged "$colors.tmp" $colors) { $androidChanged++ }
Write-Host "Android (production): $androidChanged bestand(en) bijgewerkt."

$iconMaster.Dispose()
Write-Host 'Iconen gegenereerd.'
