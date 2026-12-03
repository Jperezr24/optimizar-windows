# ============================================================
#  PROGRAMAS (winget)
# ============================================================
# La lista ($Apps) viene de config/apps.json

$WingetTpl = @'
& winget install --id '{0}' -e --source winget --silent --accept-package-agreements --accept-source-agreements --disable-interactivity | Out-Null
switch ($LASTEXITCODE) {{
    0           {{ Write-Log '   [OK] {1} instalado' }}
    -1978335189 {{ Write-Log '   [--] {1} ya estaba instalado y al dia' }}
    default     {{ Write-Log "   [!!] {1}: winget devolvio $LASTEXITCODE" }}
}}
'@
# Codigo de instalacion de un programa. El Id va dentro de comillas simples en el codigo,
# asi que solo se aceptan Ids con el formato de winget (letras, numeros, . - _ +).
function Get-WingetCode {
    param([string]$Id, [string]$Name)
    if ($Id -notmatch '^[A-Za-z0-9][A-Za-z0-9.\-_+]*$') { throw "Id de winget no valido: $Id" }
    return ($WingetTpl -f $Id, $Name.Replace("'", "''"))
}

# Lee que programas estan instalados y cuales tienen actualizacion (lo ejecuta el hilo de trabajo)
$AppScanCode = @'
$tmpf = Join-Path $env:TEMP 'pktools-winget.json'
if (Test-Path $tmpf) { Remove-Item $tmpf -Force -ErrorAction SilentlyContinue }
& winget export -o $tmpf --source winget --accept-source-agreements --disable-interactivity 2>$null | Out-Null
$ids = @()
try { $ids = @((Get-Content $tmpf -Raw | ConvertFrom-Json).Sources | ForEach-Object { $_.Packages } | ForEach-Object PackageIdentifier) } catch {}
$up = (& winget upgrade --source winget --accept-source-agreements --disable-interactivity 2>$null | Out-String -Width 500)
$keys = @('HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*',
          'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
          'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*')
$names = @(foreach ($k in $keys) { Get-ItemProperty $k -ErrorAction SilentlyContinue | ForEach-Object DisplayName })
$names += @(Get-AppxPackage -ErrorAction SilentlyContinue | ForEach-Object Name)
$sync.WgIds = $ids; $sync.WgUpgrade = $up; $sync.InstNames = @($names | Where-Object { $_ })
Write-Log "   [OK] Programas revisados"
'@
