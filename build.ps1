<#
.SYNOPSIS
    Compila PKTools: une /src/*.ps1 (en orden) e incrusta /config/*.json en un solo
    archivo, Optimizar-Windows.ps1, que es el que se publica y se usa con irm | iex.

.EXAMPLE
    .\build.ps1          # genera Optimizar-Windows.ps1
    .\build.ps1 -Check   # solo comprueba que Optimizar-Windows.ps1 esta al dia (para GitHub Actions)
#>
param([switch]$Check)

$ErrorActionPreference = 'Stop'
$root   = $PSScriptRoot
$output = Join-Path $root 'Optimizar-Windows.ps1'

# 1) Unir el codigo en orden (00-header, 10-utils, ...)
$parts = @(Get-ChildItem (Join-Path $root 'src') -Filter '*.ps1' | Sort-Object Name)
if (-not $parts) { throw 'No hay archivos en /src' }
$code = ($parts | ForEach-Object { (Get-Content $_.FullName -Raw).TrimEnd() }) -join "`n`n"

# 2) Incrustar los JSON de /config en lugar del bloque #region PKDATA
$embed = New-Object System.Text.StringBuilder
[void]$embed.AppendLine('#region PKDATA (generado por build.ps1 a partir de /config: no editar aqui)')
[void]$embed.AppendLine('$PKData = @{}')
foreach ($j in (Get-ChildItem (Join-Path $root 'config') -Filter '*.json' | Sort-Object Name)) {
    $txt = (Get-Content $j.FullName -Raw).Trim() -replace "`r`n", "`n"
    try { $null = $txt | ConvertFrom-Json } catch { throw "config/$($j.Name) no es un JSON valido: $($_.Exception.Message)" }
    if ($txt -match "(?m)^'@") { throw "config/$($j.Name) tiene una linea que empieza por '@ (romperia el archivo)" }
    [void]$embed.AppendLine("`$PKData['$($j.BaseName)'] = @'")
    [void]$embed.AppendLine($txt)
    [void]$embed.AppendLine("'@ | ConvertFrom-Json")
}
[void]$embed.Append('#endregion PKDATA')
$rx = [regex]'(?s)#region PKDATA.*?#endregion PKDATA'
if (-not $rx.IsMatch($code)) { throw 'No se encontro el bloque #region PKDATA en /src' }
$code = $rx.Replace($code, { param($m) $embed.ToString() }, 1)
$code = ($code -replace "`r`n", "`n").TrimEnd() + "`n"

# 3) Comprobaciones
$bad = [regex]::Matches($code, '[^\x00-\x7F]')
if ($bad.Count) { throw "Hay $($bad.Count) caracteres no ASCII. Usa entidades (&#243;) o [char] para los acentos." }
$errs = $null
[void][System.Management.Automation.Language.Parser]::ParseInput($code, [ref]$null, [ref]$errs)
if ($errs.Count) { throw ("Errores de sintaxis en el archivo compilado:`n" + (($errs | ForEach-Object { "  linea $($_.Extent.StartLineNumber): $($_.Message)" }) -join "`n")) }
$version = [regex]::Match($code, "\`$AppVersion = '([^']+)'").Groups[1].Value

# 4) Escribir o comparar
if ($Check) {
    $current = if (Test-Path $output) { (Get-Content $output -Raw) -replace "`r`n", "`n" } else { '' }
    if ($current.TrimEnd() -ne $code.TrimEnd()) {
        Write-Host "Optimizar-Windows.ps1 NO esta al dia: ejecuta .\build.ps1 y sube el resultado." -ForegroundColor Red
        exit 1
    }
    Write-Host "Optimizar-Windows.ps1 esta al dia (v$version)." -ForegroundColor Green
} else {
    [IO.File]::WriteAllText($output, $code, (New-Object System.Text.UTF8Encoding $false))
    Write-Host ("Compilado PKTools v{0}: {1} archivos de codigo + {2} de datos -> {3} lineas" -f $version, $parts.Count,
        @(Get-ChildItem (Join-Path $root 'config') -Filter '*.json').Count, ($code -split "`n").Count) -ForegroundColor Green
}
