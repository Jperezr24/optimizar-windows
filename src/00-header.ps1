# ============================================================
#  PKTools - limpieza y optimizacion segura de Windows 11
#
#  Uso desde internet (PowerShell):
#      irm https://raw.githubusercontent.com/Jperezr24/optimizar-windows/main/Optimizar-Windows.ps1 | iex
#  Uso local:
#      powershell -ExecutionPolicy Bypass -File .\Optimizar-Windows.ps1
#
#  - Pide administrador solo
#  - Crea punto de restauracion antes de tocar nada
#  - No desinstala Edge ni toca Windows Update ni el antivirus
#
#  Modo automatico (sin ventana):
#      .\Optimizar-Windows.ps1 -Perfil Gaming
#      .\Optimizar-Windows.ps1 -Config .\mi-pc.pktools.json -Reiniciar
#      & ([scriptblock]::Create((irm <URL>))) -Perfil Completo
#  Perfiles: Gaming, Privacidad, Limpieza, Completo
#
#  ESTE ARCHIVO SE GENERA CON build.ps1: no lo edites a mano.
#  El codigo esta en /src y los datos en /config.
# ============================================================
# Sin [ValidateSet]: con "irm | iex" el parametro se crea vacio y ValidateSet lo rechazaria.
# El perfil se comprueba a mano justo debajo.
param(
    [string]$Perfil,
    [string]$Config,
    [switch]$Reiniciar
)

& {

$AppName    = 'PKTools'
$AppVersion = '2.6'
$PerfilesValidos = 'Gaming', 'Privacidad', 'Limpieza', 'Completo'
if ($Perfil -and ($PerfilesValidos -notcontains $Perfil)) {
    Write-Host "Perfil no valido: '$Perfil'. Usa uno de estos: $($PerfilesValidos -join ', ')" -ForegroundColor Red
    return
}
$ScriptUrl  = 'https://raw.githubusercontent.com/Jperezr24/optimizar-windows/main/Optimizar-Windows.ps1'
$RepoUrl    = 'https://github.com/Jperezr24/optimizar-windows'
$LocalScript = $PSCommandPath
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
if ($Config) { $Config = [IO.Path]::GetFullPath($Config) }

# ---------- Administrador + Windows PowerShell 5.1 ----------
# Argumentos para volver a abrir PKTools como administrador.
#  - Con -File, PowerShell no quita las comillas simples: la ruta va entre comillas dobles.
#  - Con -Command (irm), la ruta va entre comillas simples, con las ' duplicadas.
#  - Sin archivo local se descarga la MISMA version (etiqueta vX.Y de $AppVersion);
#    solo si esa etiqueta no existe se usa la de main.
function Get-PKRelaunchArgs {
    param([string]$ScriptPath, [string]$Perfil, [string]$Config, [bool]$Reiniciar, [string]$TagUrl, [string]$MainUrl)
    $keep = if ($Perfil -or $Config) { '-NoExit ' } else { '' }
    if ($ScriptPath) {
        $a = "$keep-NoProfile -ExecutionPolicy Bypass -File `"$ScriptPath`""
        if ($Perfil)    { $a += " -Perfil $Perfil" }
        if ($Config)    { $a += " -Config `"$Config`"" }
        if ($Reiniciar) { $a += ' -Reiniciar' }
        return $a
    }
    $cli = ''
    if ($Perfil)    { $cli += " -Perfil $Perfil" }
    if ($Config)    { $cli += " -Config '" + $Config.Replace("'", "''") + "'" }
    if ($Reiniciar) { $cli += ' -Reiniciar' }
    $get = "`$pk = try { irm '$TagUrl' -ErrorAction Stop } catch { irm '$MainUrl' }"
    return "$keep-NoProfile -ExecutionPolicy Bypass -Command `"$get; & ([scriptblock]::Create(`$pk))$cli`""
}

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin -or $PSVersionTable.PSEdition -eq 'Core') {
    $tagUrl = $ScriptUrl -replace '/main/', "/v$AppVersion/"
    $relaunch = Get-PKRelaunchArgs -ScriptPath $PSCommandPath -Perfil $Perfil -Config $Config -Reiniciar ([bool]$Reiniciar) -TagUrl $tagUrl -MainUrl $ScriptUrl
    Write-Host "Abriendo $AppName como administrador..." -ForegroundColor Magenta
    try { Start-Process powershell.exe -Verb RunAs -ArgumentList $relaunch -ErrorAction Stop }
    catch { Write-Host "Se necesitan permisos de administrador para continuar." -ForegroundColor Red }
    return
}

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

$sync = [hashtable]::Synchronized(@{ RestoreOk = $true; Search = New-Object System.Collections.ArrayList; Applied = @{} })
$sync.Queue = New-Object 'System.Collections.Concurrent.ConcurrentQueue[string]'
$RegBackupFile = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'PKTools\copia-ajustes.json'
$logFile = Join-Path ([Environment]::GetFolderPath('MyDocuments')) ("PKTools-log-{0}.txt" -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
$BC = New-Object System.Windows.Media.BrushConverter
function Get-Brush($hex) { $BC.ConvertFromString($hex) }

# Colores
$Pal = @{ Ok = '#34D399'; Warn = '#F59E0B'; Info = '#A78BFA' }
