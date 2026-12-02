<#
.SYNOPSIS
    Descarga el icono oficial de cada programa de config/apps.json y lo guarda en /icons
    como PNG de 64x64. Por defecto solo los que falten.

.DESCRIPTION
    Orden de busqueda: IconUrl del JSON (si lo tiene) -> iconos declarados en la web oficial
    (apple-touch-icon, el mas grande) -> /apple-touch-icon.png -> /favicon.ico.

.EXAMPLE
    .\tools\Update-Icons.ps1                 # solo los que faltan
    .\tools\Update-Icons.ps1 -Todos          # volver a descargarlos todos
    .\tools\Update-Icons.ps1 -Solo Git.Git   # uno concreto
#>
param([switch]$Todos, [string[]]$Solo)

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$dir  = Join-Path $root 'icons'
New-Item -ItemType Directory -Force $dir | Out-Null
Add-Type -AssemblyName System.Drawing
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
$ua = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0 Safari/537.36'

function Get-IconName([string]$id) { ($id -replace '[^A-Za-z0-9.\-]', '_') + '.png' }

function Get-Bytes([string]$url) {
    $wc = New-Object System.Net.WebClient
    $wc.Headers['User-Agent'] = $ua
    try { return , $wc.DownloadData($url) } finally { $wc.Dispose() }
}

function Get-PageIcons([string]$pageUrl) {
    $wc = New-Object System.Net.WebClient
    $wc.Headers['User-Agent'] = $ua
    $wc.Encoding = [Text.Encoding]::UTF8
    $html = ''
    try { $html = $wc.DownloadString($pageUrl) } catch {} finally { $wc.Dispose() }
    $base = [uri]$pageUrl
    $found = foreach ($m in [regex]::Matches($html, '<link\b[^>]*>', 'IgnoreCase')) {
        $tag = $m.Value
        $rel = [regex]::Match($tag, 'rel\s*=\s*["'']([^"'']+)', 'IgnoreCase').Groups[1].Value
        if ($rel -notmatch 'icon') { continue }
        $href = [regex]::Match($tag, 'href\s*=\s*["'']([^"'']+)', 'IgnoreCase').Groups[1].Value
        if (-not $href -or $href -match '\.svg(\?|$)' -or $href -match '^data:') { continue }
        $size = 0
        $s = [regex]::Match($tag, 'sizes\s*=\s*["''](\d+)x', 'IgnoreCase')
        if ($s.Success) { $size = [int]$s.Groups[1].Value } elseif ($rel -match 'apple') { $size = 180 } else { $size = 32 }
        if ($rel -match 'mask') { continue }
        [pscustomobject]@{ Url = [uri]::new($base, [System.Net.WebUtility]::HtmlDecode($href)).AbsoluteUri; Size = $size }
    }
    $list = @($found | Sort-Object Size -Descending | ForEach-Object Url)
    $list += "$($base.Scheme)://$($base.Host)/apple-touch-icon.png"
    $list += "$($base.Scheme)://$($base.Host)/favicon.ico"
    # Ultimo recurso: el servicio de iconos de Google (para webs que bloquean descargas automaticas)
    $list += "https://www.google.com/s2/favicons?sz=128&domain=$($base.Host -replace '^(www|store)\.', '')"
    return $list | Select-Object -Unique
}

# Convierte PNG/ICO/JPG en un PNG cuadrado de 64x64 con fondo transparente
function Save-Icon([byte[]]$bytes, [string]$path, [int]$min = 32, [string]$background) {
    $img = $null
    try {
        if ($bytes.Length -gt 6 -and $bytes[0] -eq 0 -and $bytes[1] -eq 0 -and $bytes[2] -eq 1 -and $bytes[3] -eq 0) {
            # .ico: se elige la imagen mas grande que contiene. Puede ser PNG (iconos modernos) o BMP.
            $count = [BitConverter]::ToUInt16($bytes, 4); $best = $null
            for ($e = 0; $e -lt $count; $e++) {
                $o = 6 + 16 * $e
                $w = if ($bytes[$o] -eq 0) { 256 } else { $bytes[$o] }
                $len = [BitConverter]::ToInt32($bytes, $o + 8); $off = [BitConverter]::ToInt32($bytes, $o + 12)
                if (-not $best -or $w -gt $best.W) { $best = @{ W = $w; Len = $len; Off = $off; Entry = $o } }
            }
            $data = New-Object byte[] $best.Len
            [Array]::Copy($bytes, $best.Off, $data, 0, $best.Len)
            if ($data[0] -eq 0x89 -and $data[1] -eq 0x50) { $img = [System.Drawing.Image]::FromStream((New-Object System.IO.MemoryStream (, $data))) }
            else {
                # icono BMP: se monta un .ico de una sola imagen para que Windows lo lea
                $one = New-Object byte[] (22 + $best.Len)
                [Array]::Copy($bytes, 0, $one, 0, 4); $one[4] = 1; $one[5] = 0
                [Array]::Copy($bytes, $best.Entry, $one, 6, 12)
                [Array]::Copy([BitConverter]::GetBytes([int]22), 0, $one, 18, 4)
                [Array]::Copy($data, 0, $one, 22, $best.Len)
                $img = (New-Object System.Drawing.Icon ((New-Object System.IO.MemoryStream (, $one)))).ToBitmap()
            }
        } else { $img = [System.Drawing.Image]::FromStream((New-Object System.IO.MemoryStream (, $bytes))) }
    } catch { return 0 }
    $src = [Math]::Min($img.Width, $img.Height)
    if ($src -lt $min) { $img.Dispose(); return $src }   # demasiado pequeno: se ve borroso
    $bmp = New-Object System.Drawing.Bitmap 64, 64
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.InterpolationMode = 'HighQualityBicubic'; $g.SmoothingMode = 'HighQuality'; $g.PixelOffsetMode = 'HighQuality'
    $g.Clear([System.Drawing.Color]::Transparent)
    $box = 64
    if ($background) {
        # Logos oscuros: se dibujan sobre un cuadrado redondeado de color para que se vean en el tema oscuro
        $gp = New-Object System.Drawing.Drawing2D.GraphicsPath
        $r = 14
        $gp.AddArc(0, 0, $r, $r, 180, 90); $gp.AddArc(63 - $r, 0, $r, $r, 270, 90)
        $gp.AddArc(63 - $r, 63 - $r, $r, $r, 0, 90); $gp.AddArc(0, 63 - $r, $r, $r, 90, 90); $gp.CloseFigure()
        $g.FillPath((New-Object System.Drawing.SolidBrush ([System.Drawing.ColorTranslator]::FromHtml($background))), $gp)
        $box = 46
    }
    $scale = $box / [Math]::Max($img.Width, $img.Height)
    $w = [int]($img.Width * $scale); $h = [int]($img.Height * $scale)
    $g.DrawImage($img, [int]((64 - $w) / 2), [int]((64 - $h) / 2), $w, $h)
    $g.Dispose(); $img.Dispose()
    $bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
    return $src
}

$apps = @((Get-Content (Join-Path $root 'config\apps.json') -Raw | ConvertFrom-Json) | ForEach-Object { $_ })
if ($Solo) { $apps = @($apps | Where-Object { $Solo -contains $_.Id }) }
$ok = 0; $fail = @()
foreach ($a in $apps) {
    $out = Join-Path $dir (Get-IconName $a.Id)
    # NoIcon: no hay un logo decente; se usa el icono de su categoria
    if ($a.NoIcon) { if (Test-Path $out) { Remove-Item $out -Force }; continue }
    if ((Test-Path $out) -and -not $Todos -and -not $Solo) { continue }
    $candidates = @()
    if ($a.IconUrl) { $candidates += $a.IconUrl }
    if ($a.Url) { $candidates += @(Get-PageIcons $a.Url) }
    $done = $false
    foreach ($c in $candidates) {
        try { $bytes = Get-Bytes $c } catch { continue }
        # Un IconUrl puesto a mano se acepta aunque sea pequeno; lo encontrado solo, desde 32px
        $min = if ($c -eq $a.IconUrl) { 16 } else { 32 }
        $size = Save-Icon $bytes $out $min $a.IconBackground
        if ($size -ge $min) { Write-Host ("  [OK] {0,-28} {1}px  {2}" -f $a.Name, $size, $c); $ok++; $done = $true; break }
    }
    if (-not $done) { $fail += $a.Name; Write-Host "  [--] $($a.Name): sin icono de calidad (se vera el de su categoria)" -ForegroundColor Yellow }
}
Write-Host "`nIconos nuevos: $ok" -ForegroundColor Green
if ($fail) { Write-Host "Sin icono: $($fail -join ', ')" -ForegroundColor Yellow }
