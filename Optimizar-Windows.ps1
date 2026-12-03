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

# ============================================================
#  Utilidades
# ============================================================
function Update-UI {
    $sync.Window.Dispatcher.Invoke([Action]{}, [System.Windows.Threading.DispatcherPriority]::Background)
}
# Write-Log solo encola: un temporizador de la ventana lo muestra. Asi funciona igual
# desde la ventana que desde el hilo de trabajo en segundo plano.
function Write-Log {
    param([string]$msg)
    if ($sync.Headless) { Write-Host $msg } else { $sync.Queue.Enqueue($msg) }
    try { Add-Content -Path $logFile -Value $msg -ErrorAction Stop } catch {}
}
function Set-Reg {
    param($path, $name, $value, $type = 'DWord')
    try {
        if (-not (Test-Path $path)) { New-Item -Path $path -Force -ErrorAction Stop | Out-Null }
        Set-ItemProperty -Path $path -Name $name -Value $value -Type $type -ErrorAction Stop
    } catch {
        Write-Log "   [!!] No se pudo cambiar $name : $($_.Exception.Message)"
    }
}
function Remove-Reg {
    param($path, $name)
    Remove-ItemProperty -Path $path -Name $name -ErrorAction SilentlyContinue
}
function Get-Reg {
    param($path, $name)
    try { (Get-ItemProperty -Path $path -Name $name -ErrorAction Stop).$name } catch { $null }
}
# ---------- Copia de los valores reales antes de cambiarlos ----------
# Al aplicar un ajuste se guarda como estaba cada valor del registro (o que no existia).
# Al deshacerlo se vuelve exactamente a eso. Solo se guarda la primera vez: si se aplica
# dos veces, la copia sigue siendo la de antes de PKTools. Al deshacer se borra.
function Read-RegBackup {
    if (-not (Test-Path $RegBackupFile)) { return @{} }
    try {
        $o = Get-Content $RegBackupFile -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        $h = @{}; foreach ($p in $o.PSObject.Properties) { $h[$p.Name] = $p.Value }; return $h
    } catch { return @{} }
}
function Write-RegBackup($h) {
    try {
        New-Item -ItemType Directory -Force (Split-Path $RegBackupFile -Parent) | Out-Null
        [IO.File]::WriteAllText($RegBackupFile, ($h | ConvertTo-Json -Depth 6), (New-Object Text.UTF8Encoding $false))
    } catch { Write-Log "   [!!] No se pudo guardar la copia: $($_.Exception.Message)" }
}
function Save-RegBackup {
    param([string]$Id, [object[]]$Values)
    $all = Read-RegBackup
    if ($all.ContainsKey($Id)) { return }
    $snap = @(foreach ($v in $Values) {
        $e = [ordered]@{ Path = $v.P; Name = $v.N; Exists = $false; Kind = $null; Value = $null }
        try {
            $k = Get-Item -LiteralPath $v.P -ErrorAction Stop
            if ($k.GetValueNames() -contains $v.N) {
                $e.Exists = $true
                $e.Kind = "$($k.GetValueKind($v.N))"
                $e.Value = $k.GetValue($v.N, $null, 'DoNotExpandEnvironmentNames')
            }
        } catch {}
        [pscustomobject]$e
    })
    $all[$Id] = $snap
    Write-RegBackup $all
}
# Devuelve $true si habia copia y se ha restaurado
function Restore-RegBackup {
    param([string]$Id)
    $all = Read-RegBackup
    if (-not $all.ContainsKey($Id)) { return $false }
    foreach ($e in @($all[$Id])) {
        if ($e.Exists) {
            $val = $e.Value
            if ($e.Kind -eq 'Binary') { $val = [byte[]]@($val) }
            elseif ($e.Kind -eq 'MultiString') { $val = [string[]]@($val) }
            Set-Reg $e.Path $e.Name $val $e.Kind
        } else { Remove-Reg $e.Path $e.Name }
    }
    $all.Remove($Id)
    Write-RegBackup $all
    Write-Log '   [OK] Vuelto a como estaba antes de PKTools'
    return $true
}
function Test-Laptop {
    [bool](Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue)
}
function New-RestorePoint {
    try {
        Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction Stop
        $k = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'
        Set-Reg $k 'SystemRestorePointCreationFrequency' 0
        Checkpoint-Computer -Description 'Antes de PKTools' -RestorePointType MODIFY_SETTINGS -ErrorAction Stop
        Remove-Reg $k 'SystemRestorePointCreationFrequency'
        Write-Log "   [OK] Punto 'Antes de PKTools' creado"
    } catch {
        Write-Log "   [!!] No se pudo crear: $($_.Exception.Message)"
        if ($sync.Headless) { $sync.RestoreOk = $false; return }
        $r = [System.Windows.MessageBox]::Show('No se pudo crear el punto de restauracion. Continuar igualmente?', $AppName, 'YesNo', 'Warning')
        if ("$r" -ne 'Yes') { $sync.RestoreOk = $false }
    }
}
function Remove-Apps {
    param([string[]]$names)
    foreach ($n in $names) {
        Get-AppxPackage -AllUsers -Name $n -ErrorAction SilentlyContinue | ForEach-Object {
            $p = $_
            try { $p | Remove-AppxPackage -AllUsers -ErrorAction Stop; Write-Log "   [OK] Quitada: $($p.Name)" }
            catch {
                try { $p | Remove-AppxPackage -ErrorAction Stop; Write-Log "   [OK] Quitada: $($p.Name)" }
                catch { Write-Log "   [!!] No se pudo quitar $($p.Name)" }
            }
        }
        Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue | Where-Object DisplayName -like $n | ForEach-Object {
            try { Remove-AppxProvisionedPackage -Online -PackageName $_.PackageName -ErrorAction Stop | Out-Null } catch {}
        }
    }
}

$CDM = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'
$ADV = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'
$AdsKeys = 'SubscribedContent-338388Enabled','SubscribedContent-338389Enabled','SubscribedContent-338393Enabled',
           'SubscribedContent-353694Enabled','SubscribedContent-353696Enabled','SubscribedContent-310093Enabled',
           'SubscribedContent-338387Enabled','SystemPaneSuggestionsEnabled','SoftLandingEnabled',
           'SilentInstalledAppsEnabled','PreInstalledAppsEnabled','OemPreInstalledAppsEnabled','RotatingLockScreenOverlayEnabled'

# Iconos (Segoe Fluent Icons / Segoe MDL2 Assets)
$I = @{ Home='E80F'; Tune='E9E9'; Toggle='E713'; Apps='E896'; Pc='E770'; Log='E81C'
        Restore='E777'; Trash='E74D'; Lock='E72E'; Bolt='E945'; Game='E7FC'; Power='E7E8'
        Globe='E774'; Eye='E890'; Color='E790'; Mouse='E962'; Keyboard='E765'; Clock='E823'
        Search='E721'; Disk='EDA2'; Warn='E7BA'; Window='E737'; Star='E734'; Cpu='E950'; Ram='EEA1'; Monitor='E7F4'
        Rocket='E768'; Repair='E90F'; Photo='EB9F'; Save='E74E'; Undo='E7A7'; Shield='EA18'; Refresh='E72C'
        Code='E943'; Chat='E8BD'; Video='E714'; Doc='E8A5' }

# Icono de cada categoria de programas (se ve si el logo no se puede cargar)
$CatIcon = @{ Navegadores = $I.Globe; Juegos = $I.Game; Comunicacion = $I.Chat; Multimedia = $I.Video
              Utilidades = $I.Repair; Hardware = $I.Cpu; Programacion = $I.Code; Productividad = $I.Doc }

# Logos de los programas: carpeta icons/ junto al script, o la del repositorio en GitHub
$IconBase = 'https://raw.githubusercontent.com/Jperezr24/optimizar-windows/main/icons/'
function Get-IconName([string]$id) { ($id -replace '[^A-Za-z0-9.\-]', '_') + '.png' }

# ============================================================
#  DATOS: ajustes, preferencias, programas, perfiles...
#  Se escriben en /config/*.json. build.ps1 los incrusta aqui
#  para que el programa siga siendo un solo archivo.
# ============================================================
#region PKDATA (generado por build.ps1 a partir de /config: no editar aqui)
$PKData = @{}
$PKData['apps'] = @'
[
  {"Category": "Navegadores", "Name": "Brave", "Id": "Brave.Brave", "Match": "^Brave", "Url": "https://brave.com/"},
  {"Category": "Navegadores", "Name": "Firefox", "Id": "Mozilla.Firefox", "Match": "Mozilla Firefox", "Url": "https://www.mozilla.org/firefox/"},
  {"Category": "Navegadores", "Name": "Google Chrome", "Id": "Google.Chrome", "Match": "Google Chrome", "Url": "https://www.google.com/chrome/"},
  {"Category": "Navegadores", "Name": "Helium", "Id": "ImputNet.Helium", "Match": "^Helium", "Url": "https://helium.computer/"},
  {"Category": "Navegadores", "Name": "Opera GX", "Id": "Opera.OperaGX", "Match": "Opera GX", "Url": "https://www.opera.com/gx"},
  {"Category": "Navegadores", "Name": "Vivaldi", "Id": "Vivaldi.Vivaldi", "Match": "^Vivaldi", "Url": "https://vivaldi.com/"},
  {"Category": "Juegos", "Name": "Battle.net", "Id": "Blizzard.BattleNet", "Match": "^Battle\\.net", "Url": "https://www.blizzard.com/apps/battle.net/desktop"},
  {"Category": "Juegos", "Name": "EA app", "Id": "ElectronicArts.EADesktop", "Match": "^EA app", "Url": "https://www.ea.com/ea-app", "IconUrl": "https://www.google.com/s2/favicons?sz=128\u0026domain=help.ea.com"},
  {"Category": "Juegos", "Name": "Epic Games", "Id": "EpicGames.EpicGamesLauncher", "Match": "Epic Games Launcher", "Url": "https://store.epicgames.com/", "IconUrl": "https://www.google.com/s2/favicons?sz=128\u0026domain=www.epicgames.com"},
  {"Category": "Juegos", "Name": "GOG Galaxy", "Id": "GOG.Galaxy", "Match": "GOG GALAXY", "Url": "https://www.gog.com/galaxy"},
  {"Category": "Juegos", "Name": "Heroic", "Id": "HeroicGamesLauncher.HeroicGamesLauncher", "Match": "^Heroic", "Url": "https://heroicgameslauncher.com/", "IconUrl": "https://raw.githubusercontent.com/Heroic-Games-Launcher/HeroicGamesLauncher/main/public/icons/256x256.png"},
  {"Category": "Juegos", "Name": "Parsec", "Id": "Parsec.Parsec", "Match": "^Parsec", "Url": "https://parsec.app/"},
  {"Category": "Juegos", "Name": "Playnite", "Id": "Playnite.Playnite", "Match": "^Playnite", "Url": "https://playnite.link/"},
  {"Category": "Juegos", "Name": "Prism Launcher", "Id": "PrismLauncher.PrismLauncher", "Match": "^Prism Launcher", "Url": "https://prismlauncher.org/", "IconUrl": "https://raw.githubusercontent.com/PrismLauncher/PrismLauncher/develop/program_info/org.prismlauncher.PrismLauncher_256.png"},
  {"Category": "Juegos", "Name": "Steam", "Id": "Valve.Steam", "Match": "^Steam$", "Url": "https://store.steampowered.com/"},
  {"Category": "Juegos", "Name": "Ubisoft Connect", "Id": "Ubisoft.Connect", "Match": "Ubisoft Connect", "Url": "https://www.ubisoft.com/", "IconUrl": "https://www.google.com/s2/favicons?sz=128\u0026domain=store.ubisoft.com", "IconBackground": "#FFFFFF"},
  {"Category": "Comunicacion", "Name": "Discord", "Id": "Discord.Discord", "Match": "^Discord$", "Url": "https://discord.com/"},
  {"Category": "Comunicacion", "Name": "Thunderbird", "Id": "Mozilla.Thunderbird", "Match": "Thunderbird", "Url": "https://www.thunderbird.net/"},
  {"Category": "Comunicacion", "Name": "Zoom", "Id": "Zoom.Zoom", "Match": "^Zoom", "Url": "https://zoom.us/"},
  {"Category": "Multimedia", "Name": "Audacity", "Id": "Audacity.Audacity", "Match": "^Audacity", "Url": "https://www.audacityteam.org/"},
  {"Category": "Multimedia", "Name": "Blender", "Id": "BlenderFoundation.Blender", "Match": "^Blender", "Url": "https://www.blender.org/"},
  {"Category": "Multimedia", "Name": "GIMP", "Id": "GIMP.GIMP.3", "Match": "^GIMP", "Url": "https://www.gimp.org/"},
  {"Category": "Multimedia", "Name": "HandBrake", "Id": "HandBrake.HandBrake", "Match": "^HandBrake", "Url": "https://handbrake.fr/"},
  {"Category": "Multimedia", "Name": "ImageGlass", "Id": "DuongDieuPhap.ImageGlass", "Match": "^ImageGlass", "Url": "https://imageglass.org/"},
  {"Category": "Multimedia", "Name": "Kdenlive", "Id": "KDE.Kdenlive", "Match": "^Kdenlive", "Url": "https://kdenlive.org/"},
  {"Category": "Multimedia", "Name": "Krita", "Id": "KDE.Krita", "Match": "^Krita", "Url": "https://krita.org/"},
  {"Category": "Multimedia", "Name": "MPC-HC", "Id": "clsid2.mpc-hc", "Match": "^MPC-HC", "Url": "https://github.com/clsid2/mpc-hc", "IconUrl": "https://raw.githubusercontent.com/clsid2/mpc-hc/develop/src/mpc-hc/res/icon.ico"},
  {"Category": "Multimedia", "Name": "OBS Studio", "Id": "OBSProject.OBSStudio", "Match": "OBS Studio", "Url": "https://obsproject.com/"},
  {"Category": "Multimedia", "Name": "Paint.NET", "Id": "dotPDN.PaintDotNet", "Match": "^paint\\.net", "Url": "https://www.getpaint.net/"},
  {"Category": "Multimedia", "Name": "VLC", "Id": "VideoLAN.VLC", "Match": "VLC media player", "Url": "https://www.videolan.org/vlc/"},
  {"Category": "Utilidades", "Name": "7-Zip", "Id": "7zip.7zip", "Match": "^7-Zip", "Url": "https://www.7-zip.org/", "IconUrl": "https://raw.githubusercontent.com/ip7z/7zip/main/CPP/7zip/UI/FileManager/FM.ico"},
  {"Category": "Utilidades", "Name": "Bitwarden", "Id": "Bitwarden.Bitwarden", "Match": "^Bitwarden", "Url": "https://bitwarden.com/"},
  {"Category": "Utilidades", "Name": "Ditto", "Id": "Ditto.Ditto", "Match": "^Ditto", "Url": "https://ditto-cp.sourceforge.io/", "IconUrl": "https://raw.githubusercontent.com/sabrogden/Ditto/master/res/Ditto2.ico"},
  {"Category": "Utilidades", "Name": "Everything", "Id": "voidtools.Everything", "Match": "^Everything", "Url": "https://www.voidtools.com/"},
  {"Category": "Utilidades", "Name": "Flow Launcher", "Id": "Flow-Launcher.Flow-Launcher", "Match": "^Flow Launcher", "Url": "https://www.flowlauncher.com/", "IconUrl": "https://raw.githubusercontent.com/Flow-Launcher/Flow.Launcher/dev/Artworks/Logo/logo256.png"},
  {"Category": "Utilidades", "Name": "Greenshot", "Id": "Greenshot.Greenshot", "Match": "^Greenshot", "Url": "https://getgreenshot.org/"},
  {"Category": "Utilidades", "Name": "KeePassXC", "Id": "KeePassXCTeam.KeePassXC", "Match": "^KeePassXC", "Url": "https://keepassxc.org/"},
  {"Category": "Utilidades", "Name": "LocalSend", "Id": "LocalSend.LocalSend", "Match": "^LocalSend", "Url": "https://localsend.org/"},
  {"Category": "Utilidades", "Name": "Malwarebytes", "Id": "Malwarebytes.Malwarebytes", "Match": "^Malwarebytes", "Url": "https://www.malwarebytes.com/"},
  {"Category": "Utilidades", "Name": "NanaZip", "Id": "M2Team.NanaZip", "Match": "NanaZip", "Url": "https://github.com/M2Team/NanaZip", "IconUrl": "https://raw.githubusercontent.com/M2Team/NanaZip/main/Assets/PackageAssets/Square44x44Logo.targetsize-256.png"},
  {"Category": "Utilidades", "Name": "PowerToys", "Id": "Microsoft.PowerToys", "Match": "PowerToys", "Url": "https://github.com/microsoft/PowerToys", "IconUrl": "https://raw.githubusercontent.com/microsoft/PowerToys/main/installer/PowerToysSetupVNext/Images/logo.png"},
  {"Category": "Utilidades", "Name": "qBittorrent", "Id": "qBittorrent.qBittorrent", "Match": "^qBittorrent", "Url": "https://www.qbittorrent.org/", "IconUrl": "https://raw.githubusercontent.com/qbittorrent/qBittorrent/master/dist/unix/menuicons/192x192/apps/qbittorrent.png"},
  {"Category": "Utilidades", "Name": "Revo Uninstaller", "Id": "RevoUninstaller.RevoUninstaller", "Match": "Revo Uninstaller", "Url": "https://www.revouninstaller.com/", "IconUrl": "https://www.google.com/s2/favicons?sz=128\u0026domain=www.revouninstaller.com"},
  {"Category": "Utilidades", "Name": "ShareX", "Id": "ShareX.ShareX", "Match": "^ShareX", "Url": "https://getsharex.com/"},
  {"Category": "Utilidades", "Name": "TreeSize Free", "Id": "JAMSoftware.TreeSize.Free", "Match": "TreeSize", "Url": "https://www.jam-software.com/treesize_free"},
  {"Category": "Utilidades", "Name": "WinDirStat", "Id": "WinDirStat.WinDirStat", "Match": "WinDirStat", "Url": "https://windirstat.net/"},
  {"Category": "Utilidades", "Name": "WizTree", "Id": "AntibodySoftware.WizTree", "Match": "^WizTree", "Url": "https://diskanalyzer.com/"},
  {"Category": "Hardware", "Name": "CPU-Z", "Id": "CPUID.CPU-Z", "Match": "CPU-Z", "Url": "https://www.cpuid.com/softwares/cpu-z.html"},
  {"Category": "Hardware", "Name": "CrystalDiskInfo", "Id": "CrystalDewWorld.CrystalDiskInfo", "Match": "CrystalDiskInfo", "Url": "https://crystalmark.info/en/software/crystaldiskinfo/"},
  {"Category": "Hardware", "Name": "CrystalDiskMark", "Id": "CrystalDewWorld.CrystalDiskMark", "Match": "CrystalDiskMark", "Url": "https://crystalmark.info/en/software/crystaldiskmark/"},
  {"Category": "Hardware", "Name": "DDU", "Id": "Wagnardsoft.DisplayDriverUninstaller", "Match": "Display Driver Uninstaller", "Url": "https://www.wagnardsoft.com/", "NoIcon":true},
  {"Category": "Hardware", "Name": "FanControl", "Id": "Rem0o.FanControl", "Match": "^FanControl", "Url": "https://getfancontrol.com/"},
  {"Category": "Hardware", "Name": "GPU-Z", "Id": "TechPowerUp.GPU-Z", "Match": "GPU-Z", "Url": "https://www.techpowerup.com/gpuz/"},
  {"Category": "Hardware", "Name": "HWiNFO", "Id": "REALiX.HWiNFO", "Match": "HWiNFO", "Url": "https://www.hwinfo.com/"},
  {"Category": "Hardware", "Name": "MSI Afterburner", "Id": "Guru3D.Afterburner", "Match": "MSI Afterburner", "Url": "https://www.msi.com/Landing/afterburner/graphics-cards"},
  {"Category": "Hardware", "Name": "OCCT", "Id": "OCBase.OCCT.Personal", "Match": "^OCCT", "Url": "https://www.ocbase.com/"},
  {"Category": "Programacion", "Name": "Bruno", "Id": "Bruno.Bruno", "Match": "^Bruno", "Url": "https://www.usebruno.com/"},
  {"Category": "Programacion", "Name": "DBeaver", "Id": "DBeaver.DBeaver.Community", "Match": "^DBeaver", "Url": "https://dbeaver.io/"},
  {"Category": "Programacion", "Name": "Docker Desktop", "Id": "Docker.DockerDesktop", "Match": "^Docker Desktop", "Url": "https://www.docker.com/", "IconUrl": "https://www.docker.com/app/uploads/2024/02/cropped-docker-logo-favicon-192x192.png"},
  {"Category": "Programacion", "Name": "Git", "Id": "Git.Git", "Match": "^Git( version|$)", "Url": "https://git-scm.com/"},
  {"Category": "Programacion", "Name": "GitHub Desktop", "Id": "GitHub.GitHubDesktop", "Match": "^GitHub Desktop", "Url": "https://desktop.github.com/", "IconUrl": "https://raw.githubusercontent.com/desktop/desktop/development/app/static/logos/prod/icon-logo.ico"},
  {"Category": "Programacion", "Name": "IntelliJ IDEA Community", "Id": "JetBrains.IntelliJIDEA.Community", "Match": "IntelliJ IDEA Community", "Url": "https://www.jetbrains.com/idea/", "IconUrl": "https://resources.jetbrains.com/storage/products/intellij-idea/img/meta/intellij-idea_logo_300x300.png"},
  {"Category": "Programacion", "Name": "JetBrains Toolbox", "Id": "JetBrains.Toolbox", "Match": "JetBrains Toolbox", "Url": "https://www.jetbrains.com/toolbox-app/", "IconUrl": "https://resources.jetbrains.com/storage/products/toolbox/img/meta/toolbox_logo_300x300.png"},
  {"Category": "Programacion", "Name": "Node.js LTS", "Id": "OpenJS.NodeJS.LTS", "Match": "^Node\\.js", "Url": "https://nodejs.org/"},
  {"Category": "Programacion", "Name": "Notepad++", "Id": "Notepad++.Notepad++", "Match": "^Notepad\\+\\+", "Url": "https://notepad-plus-plus.org/"},
  {"Category": "Programacion", "Name": "Oh My Posh", "Id": "JanDeDobbeleer.OhMyPosh", "Match": "Oh My Posh", "Url": "https://ohmyposh.dev/", "IconUrl": "https://www.google.com/s2/favicons?sz=128\u0026domain=ohmyposh.dev"},
  {"Category": "Programacion", "Name": "Postman", "Id": "Postman.Postman", "Match": "^Postman", "Url": "https://www.postman.com/"},
  {"Category": "Programacion", "Name": "PyCharm Community", "Id": "JetBrains.PyCharm.Community", "Match": "PyCharm Community", "Url": "https://www.jetbrains.com/pycharm/", "IconUrl": "https://resources.jetbrains.com/storage/products/pycharm/img/meta/pycharm_logo_300x300.png"},
  {"Category": "Programacion", "Name": "Python 3.13", "Id": "Python.Python.3.13", "Match": "^Python 3\\.13", "Url": "https://www.python.org/"},
  {"Category": "Programacion", "Name": "Visual Studio Community", "Id": "Microsoft.VisualStudio.Community", "Match": "Visual Studio Community", "Url": "https://visualstudio.microsoft.com/"},
  {"Category": "Programacion", "Name": "VS Code", "Id": "Microsoft.VisualStudioCode", "Match": "Visual Studio Code", "Url": "https://code.visualstudio.com/"},
  {"Category": "Programacion", "Name": "Windows Terminal", "Id": "Microsoft.WindowsTerminal", "Match": "^Microsoft\\.WindowsTerminal$", "Url": "https://github.com/microsoft/terminal", "IconUrl": "https://raw.githubusercontent.com/microsoft/terminal/main/res/terminal.ico"},
  {"Category": "Productividad", "Name": "Notion", "Id": "Notion.Notion", "Match": "^Notion", "Url": "https://www.notion.com/"},
  {"Category": "Productividad", "Name": "Obsidian", "Id": "Obsidian.Obsidian", "Match": "^Obsidian", "Url": "https://obsidian.md/"}
]
'@ | ConvertFrom-Json
$PKData['features'] = @'
[
  { "Id": "WSL", "Icon": "Pc", "Names": [ "Microsoft-Windows-Subsystem-Linux", "VirtualMachinePlatform" ],
    "Title": "WSL (Linux dentro de Windows)",
    "Description": "Para programar con herramientas de Linux. Tras reiniciar, abre PowerShell y escribe: wsl --install -d Ubuntu" },
  { "Id": "Sandbox", "Icon": "Shield", "Names": [ "Containers-DisposableClientVM" ],
    "Title": "Windows Sandbox",
    "Description": "Un Windows desechable para probar programas (o PKTools) sin riesgo. Solo en Windows Pro." },
  { "Id": "HyperV", "Icon": "Window", "Names": [ "Microsoft-Hyper-V-All" ],
    "Title": "Hyper-V",
    "Description": "M&#225;quinas virtuales de Microsoft. Algunos emuladores y antitrampas antiguos no se llevan bien con &#233;l." },
  { "Id": "NetFx3", "Icon": "Apps", "Names": [ "NetFx3" ],
    "Title": ".NET Framework 3.5",
    "Description": "Lo piden algunos juegos y programas antiguos. Se descarga de Windows Update." }
]
'@ | ConvertFrom-Json
$PKData['prefs'] = @'
[
  {
    "Id": "DarkTheme", "Icon": "Color", "Explorer": false, "DefaultOn": false,
    "Title": "Tema oscuro", "Description": "Windows y las apps en modo oscuro.",
    "Registry": [
      { "Path": "HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize", "Name": "AppsUseLightTheme", "On": 0, "Off": 1 },
      { "Path": "HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize", "Name": "SystemUsesLightTheme", "On": 0, "Off": 1 }
    ]
  },
  {
    "Id": "Transparency", "Icon": "Color", "Explorer": false, "DefaultOn": true,
    "Title": "Transparencias", "Description": "Inicio y barra de tareas transl&#250;cidos. Apagado gasta algo menos.",
    "Registry": [
      { "Path": "HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize", "Name": "EnableTransparency", "On": 1, "Off": 0 }
    ]
  },
  {
    "Id": "FileExt", "Icon": "Eye", "Explorer": true, "DefaultOn": false,
    "Title": "Ver extensiones de archivo", "Description": "Muestra .exe, .pdf, .jpg... As&#237; ves si un archivo es un programa.",
    "Registry": [
      { "Path": "HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\Advanced", "Name": "HideFileExt", "On": 0, "Off": 1 }
    ]
  },
  {
    "Id": "Hidden", "Icon": "Eye", "Explorer": true, "DefaultOn": false,
    "Title": "Ver archivos ocultos", "Description": "Muestra archivos y carpetas ocultos en el Explorador.",
    "Registry": [
      { "Path": "HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\Advanced", "Name": "Hidden", "On": 1, "Off": 2 }
    ]
  },
  {
    "Id": "GameMode", "Icon": "Game", "Explorer": false, "DefaultOn": true,
    "Title": "Modo de juego", "Description": "Windows da prioridad al juego mientras juegas.",
    "Registry": [
      { "Path": "HKCU:\\Software\\Microsoft\\GameBar", "Name": "AutoGameModeEnabled", "On": 1, "Off": 0 }
    ]
  },
  {
    "Id": "Bing", "Icon": "Search", "Explorer": true, "DefaultOn": true,
    "Title": "Bing en el buscador", "Description": "Apagado: Inicio solo busca en tu PC y no manda lo que escribes a internet.",
    "Registry": [
      { "Path": "HKLM:\\SOFTWARE\\Policies\\Microsoft\\Windows\\Explorer", "Name": "DisableSearchBoxSuggestions", "On": null, "Off": 1 },
      { "Path": "HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\Search", "Name": "BingSearchEnabled", "On": 1, "Off": 0 }
    ]
  },
  {
    "Id": "StartRec", "Icon": "Star", "Explorer": true, "DefaultOn": true,
    "Title": "Recomendaciones en Inicio", "Description": "Apps y sugerencias recomendadas en el men&#250; Inicio.",
    "Registry": [
      { "Path": "HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\Advanced", "Name": "Start_IrisRecommendations", "On": 1, "Off": 0 }
    ]
  },
  {
    "Id": "TaskbarCenter", "Icon": "Window", "Explorer": true, "DefaultOn": true,
    "Title": "Barra de tareas centrada", "Description": "Apagado: iconos a la izquierda, como en Windows 10.",
    "Registry": [
      { "Path": "HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\Advanced", "Name": "TaskbarAl", "On": 1, "Off": 0 }
    ]
  },
  {
    "Id": "EndTask", "Icon": "Window", "Explorer": true, "DefaultOn": false,
    "Title": "Finalizar tarea en la barra", "Description": "Cierra programas colgados con clic derecho en la barra de tareas.",
    "Registry": [
      { "Path": "HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\Advanced\\TaskbarDeveloperSettings", "Name": "TaskbarEndTask", "On": 1, "Off": 0 }
    ]
  },
  {
    "Id": "Seconds", "Icon": "Clock", "Explorer": true, "DefaultOn": false,
    "Title": "Segundos en el reloj", "Description": "Muestra los segundos en el reloj de la barra de tareas.",
    "Registry": [
      { "Path": "HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\Advanced", "Name": "ShowSecondsInSystemClock", "On": 1, "Off": 0 }
    ]
  },
  {
    "Id": "MouseAccel", "Icon": "Mouse", "Explorer": false, "DefaultOn": true,
    "Title": "Aceleraci&#243;n del rat&#243;n", "Description": "Para jugar se suele apagar. Se aplica al cerrar sesi&#243;n.",
    "Registry": [
      { "Path": "HKCU:\\Control Panel\\Mouse", "Name": "MouseSpeed", "On": "1", "Off": "0", "Type": "String" },
      { "Path": "HKCU:\\Control Panel\\Mouse", "Name": "MouseThreshold1", "On": "6", "Off": "0", "Type": "String" },
      { "Path": "HKCU:\\Control Panel\\Mouse", "Name": "MouseThreshold2", "On": "10", "Off": "0", "Type": "String" }
    ]
  },
  {
    "Id": "NumLock", "Icon": "Keyboard", "Explorer": false, "DefaultOn": false,
    "Title": "Bloq Num al encender", "Description": "El teclado num&#233;rico empieza activado.",
    "Registry": [
      { "Path": "Registry::HKEY_USERS\\.DEFAULT\\Control Panel\\Keyboard", "Name": "InitialKeyboardIndicators", "On": "2", "Off": "0", "Type": "String" }
    ],
    "Get": "$v = Get-Reg 'Registry::HKEY_USERS\\.DEFAULT\\Control Panel\\Keyboard' 'InitialKeyboardIndicators'; try { ([int64]$v -band 2) -ne 0 } catch { $false }"
  },
  {
    "Id": "StickyKeys", "Icon": "Keyboard", "Explorer": false, "DefaultOn": true,
    "Title": "Aviso de 5x May&#250;s", "Description": "El aviso de Teclas especiales que salta en mitad de los juegos.",
    "Registry": [
      { "Path": "HKCU:\\Control Panel\\Accessibility\\StickyKeys", "Name": "Flags", "On": "510", "Off": "506", "Type": "String" }
    ],
    "Get": "$v = Get-Reg 'HKCU:\\Control Panel\\Accessibility\\StickyKeys' 'Flags'; try { ([int]$v -band 4) -ne 0 } catch { $true }"
  },
  {
    "Id": "SpotlightIcon", "Icon": "Photo", "Explorer": true, "DefaultOn": true,
    "Title": "Icono de Spotlight en el escritorio", "Description": "El icono &quot;M&#225;s informaci&#243;n sobre esta imagen&quot; que pone Windows Spotlight.",
    "Registry": [
      { "Path": "HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\HideDesktopIcons\\NewStartPanel", "Name": "{2cc5ca98-6485-489b-8e9f-d9b0e8cbbfb6}", "On": 0, "Off": 1 }
    ]
  },
  {
    "Id": "HAGS", "Icon": "Bolt", "Explorer": false, "DefaultOn": false,
    "Title": "Programaci&#243;n de GPU acelerada", "Description": "La gr&#225;fica organiza su propio trabajo (HAGS). Puede bajar algo la latencia. Requiere reiniciar.",
    "Registry": [
      { "Path": "HKLM:\\SYSTEM\\CurrentControlSet\\Control\\GraphicsDrivers", "Name": "HwSchMode", "On": 2, "Off": 1 }
    ],
    "Note": "(reinicia el PC para que se aplique)"
  },
  {
    "Id": "LongPaths", "Section": "Programacion", "Icon": "Code", "Explorer": false, "DefaultOn": false,
    "Title": "Rutas largas", "Description": "Permite rutas de m&#225;s de 260 caracteres. Evita errores con node_modules, Git y Python.",
    "Registry": [
      { "Path": "HKLM:\\SYSTEM\\CurrentControlSet\\Control\\FileSystem", "Name": "LongPathsEnabled", "On": 1, "Off": 0 }
    ],
    "Note": "(en Git activa tambien: git config --global core.longpaths true)"
  },
  {
    "Id": "DevMode", "Section": "Programacion", "Icon": "Code", "Explorer": false, "DefaultOn": false,
    "Title": "Modo de desarrollador", "Description": "Crear enlaces simb&#243;licos sin ser administrador e instalar apps sin firmar de la Store.",
    "Registry": [
      { "Path": "HKLM:\\SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\AppModelUnlock", "Name": "AllowDevelopmentWithoutDevLicense", "On": 1, "Off": 0 }
    ]
  },
  {
    "Id": "FullPath", "Section": "Programacion", "Icon": "Code", "Explorer": true, "DefaultOn": false,
    "Title": "Ruta completa en el Explorador", "Description": "Muestra la ruta entera de la carpeta en la barra de t&#237;tulo del Explorador.",
    "Registry": [
      { "Path": "HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\CabinetState", "Name": "FullPath", "On": 1, "Off": 0 }
    ]
  }
]
'@ | ConvertFrom-Json
$PKData['profiles'] = @'
[
  { "Id": "Gaming",  "Icon": "Game",  "Title": "Gaming",     "Description": "M&#225;s FPS y menos cosas por detr&#225;s mientras juegas.",
    "Tweaks": [ "RestorePoint", "Ads", "GameDVR", "Power", "Hibernation", "Edge", "Temp" ] },
  { "Id": "Privacy", "Icon": "Lock",  "Title": "Privacidad", "Description": "Menos datos a Microsoft y cero publicidad.",
    "Tweaks": [ "RestorePoint", "Ads", "Telemetry", "Widgets", "DeliveryOpt", "Edge" ] },
  { "Id": "Clean",   "Icon": "Trash", "Title": "Limpieza",   "Description": "Fuera apps de relleno, anuncios y basura.",
    "Tweaks": [ "RestorePoint", "Bloat", "Ads", "Widgets", "Temp" ] },
  { "Id": "Full",    "Icon": "Star",  "Title": "Completo",   "Description": "Todo lo recomendado, sin los ajustes avanzados.",
    "Tweaks": "Recommended" }
]
'@ | ConvertFrom-Json
$PKData['startup-hints'] = @'
[
  { "Match": "SecurityHealth",            "Hint": "Icono del antivirus de Windows. Mejor dejarlo activado." },
  { "Match": "Vanguard",                  "Hint": "Antitrampas de Riot. Necesario para Valorant y LoL." },
  { "Match": "RiotClient",                "Hint": "Cliente de Riot. Se puede abrir a mano al jugar." },
  { "Match": "OneDrive",                  "Hint": "Sincroniza con la nube de Microsoft. Si no la usas, desact&#237;valo." },
  { "Match": "Steam",                     "Hint": "Puedes abrir Steam a mano cuando vayas a jugar." },
  { "Match": "Discord",                   "Hint": "Puedes abrir Discord a mano cuando lo necesites." },
  { "Match": "EdgeAutoLaunch",            "Hint": "Edge abri&#233;ndose solo por detr&#225;s. Desact&#237;valo." },
  { "Match": "GoogleUpdater",             "Hint": "Actualiza Chrome. Es peque&#241;o: mejor dejarlo." },
  { "Match": "GoogleDrive",               "Hint": "Sincroniza Google Drive. Si no lo usas a diario, desact&#237;valo." },
  { "Match": "LGHUB|Razer|iCUE|Corsair",  "Hint": "Software de perif&#233;ricos. Si guardas los perfiles en el rat&#243;n, no hace falta." },
  { "Match": "Gemini|Copilot",            "Hint": "Asistente de IA. Se puede abrir a mano." },
  { "Match": "Spotify",                   "Hint": "Puedes abrir Spotify a mano." },
  { "Match": "EADM|EADesktop",            "Hint": "EA app. Puedes abrirla a mano cuando vayas a jugar." },
  { "Match": "EpicGamesLauncher",         "Hint": "Epic Games. Puedes abrirlo a mano cuando vayas a jugar." },
  { "Match": "Driver ?Booster|IObit",     "Hint": "Actualizador de drivers: mejor desactivarlo (y desinstalarlo). Los drivers, de la web del fabricante." },
  { "Match": "WindowsTerminal",           "Hint": "Abre Terminal al iniciar sesi&#243;n. Normalmente no hace falta." },
  { "Match": "OneDrive Startup Task",     "Hint": "Arranca OneDrive. Si no lo usas, desact&#237;valo." }
]
'@ | ConvertFrom-Json
$PKData['tweaks'] = @'
[
  {
    "Id": "RestorePoint", "Section": "Esenciales", "Icon": "Restore", "Recommended": true,
    "Name": "Punto de restauracion",
    "Title": "Crear punto de restauraci&#243;n",
    "Description": "Copia de seguridad de la configuraci&#243;n de Windows para poder deshacerlo todo. Se hace siempre lo primero.",
    "Script": "New-RestorePoint",
    "UndoScript": "Write-Log '   [--] Un punto de restauracion no se deshace'"
  },
  {
    "Id": "Bloat", "Section": "Esenciales", "Icon": "Trash", "Recommended": true,
    "Name": "Apps de relleno",
    "Title": "Quitar apps de relleno",
    "Description": "Noticias, Tiempo, Solitario, Clipchamp, Teams, nuevo Outlook, To Do, Candy Crush, TikTok... Se reinstalan desde la Store.",
    "Script": "Remove-Apps @('Microsoft.BingNews','Microsoft.BingWeather','Microsoft.BingSearch','Microsoft.MicrosoftSolitaireCollection','Clipchamp.Clipchamp','Microsoft.PowerAutomateDesktop','MSTeams','MicrosoftTeams','Microsoft.OutlookForWindows','Microsoft.Todos','Microsoft.Windows.DevHome','Microsoft.WindowsFeedbackHub','Microsoft.Getstarted','Microsoft.MicrosoftOfficeHub','Microsoft.People','Microsoft.ZuneVideo','Microsoft.MixedReality.Portal','Microsoft.SkypeApp','Microsoft.549981C3F5F10','Microsoft.WindowsMaps','*CandyCrush*','*king.com*','*TikTok*','*Instagram*','*Facebook*','*Disney*','*LinkedIn*','*AmazonPrimeVideo*','*BytedancePte*')",
    "UndoScript": "Write-Log '   [--] Las apps quitadas se reinstalan desde Microsoft Store'",
    "Test": "-not ($sync.AppxNames | Where-Object { @('Microsoft.BingNews','Microsoft.BingWeather','Microsoft.MicrosoftSolitaireCollection','Clipchamp.Clipchamp','MSTeams','Microsoft.Todos','Microsoft.OutlookForWindows','Microsoft.WindowsFeedbackHub','Microsoft.PowerAutomateDesktop') -contains $_ })"
  },
  {
    "Id": "Ads", "Section": "Esenciales", "Icon": "Star", "Recommended": true, "Reboot": true,
    "Name": "Publicidad",
    "Title": "Quitar publicidad y sugerencias",
    "Description": "Apps recomendadas en Inicio, consejos, notificaciones de Microsoft, apps patrocinadas y anuncios en el Explorador.",
    "Registry": [
      { "Path": "HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\ContentDeliveryManager", "Name": "SubscribedContent-338388Enabled", "Value": 0, "Original": 1 },
      { "Path": "HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\ContentDeliveryManager", "Name": "SubscribedContent-338389Enabled", "Value": 0, "Original": 1 },
      { "Path": "HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\ContentDeliveryManager", "Name": "SubscribedContent-338393Enabled", "Value": 0, "Original": 1 },
      { "Path": "HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\ContentDeliveryManager", "Name": "SubscribedContent-353694Enabled", "Value": 0, "Original": 1 },
      { "Path": "HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\ContentDeliveryManager", "Name": "SubscribedContent-353696Enabled", "Value": 0, "Original": 1 },
      { "Path": "HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\ContentDeliveryManager", "Name": "SubscribedContent-310093Enabled", "Value": 0, "Original": 1 },
      { "Path": "HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\ContentDeliveryManager", "Name": "SubscribedContent-338387Enabled", "Value": 0, "Original": 1 },
      { "Path": "HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\ContentDeliveryManager", "Name": "SystemPaneSuggestionsEnabled", "Value": 0, "Original": 1 },
      { "Path": "HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\ContentDeliveryManager", "Name": "SoftLandingEnabled", "Value": 0, "Original": 1 },
      { "Path": "HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\ContentDeliveryManager", "Name": "SilentInstalledAppsEnabled", "Value": 0, "Original": 1 },
      { "Path": "HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\ContentDeliveryManager", "Name": "PreInstalledAppsEnabled", "Value": 0, "Original": 1 },
      { "Path": "HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\ContentDeliveryManager", "Name": "OemPreInstalledAppsEnabled", "Value": 0, "Original": 1 },
      { "Path": "HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\ContentDeliveryManager", "Name": "RotatingLockScreenOverlayEnabled", "Value": 0, "Original": 1 },
      { "Path": "HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\Advanced", "Name": "ShowSyncProviderNotifications", "Value": 0, "Original": 1 },
      { "Path": "HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\Advanced", "Name": "Start_AccountNotifications", "Value": 0, "Original": null },
      { "Path": "HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\UserProfileEngagement", "Name": "ScoobeSystemSettingEnabled", "Value": 0, "Original": null },
      { "Path": "HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\AdvertisingInfo", "Name": "Enabled", "Value": 0, "Original": 1 },
      { "Path": "HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\Notifications\\Settings\\Windows.SystemToast.Suggested", "Name": "Enabled", "Value": 0, "Original": null },
      { "Path": "HKLM:\\SOFTWARE\\Policies\\Microsoft\\Windows\\CloudContent", "Name": "DisableWindowsConsumerFeatures", "Value": 1, "Original": null }
    ],
    "Test": "((Get-Reg 'HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\ContentDeliveryManager' 'SubscribedContent-338388Enabled') -eq 0) -and ((Get-Reg 'HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\ContentDeliveryManager' 'SilentInstalledAppsEnabled') -eq 0) -and ((Get-Reg 'HKLM:\\SOFTWARE\\Policies\\Microsoft\\Windows\\CloudContent' 'DisableWindowsConsumerFeatures') -eq 1)"
  },
  {
    "Id": "Telemetry", "Section": "Esenciales", "Icon": "Lock", "Recommended": true, "Reboot": true,
    "Name": "Telemetria",
    "Title": "Reducir telemetr&#237;a",
    "Description": "Windows env&#237;a a Microsoft solo los datos m&#237;nimos obligatorios y deja de guardar tu historial de actividad.",
    "Registry": [
      { "Path": "HKLM:\\SOFTWARE\\Policies\\Microsoft\\Windows\\DataCollection", "Name": "AllowTelemetry", "Value": 1, "Original": null },
      { "Path": "HKLM:\\SOFTWARE\\Policies\\Microsoft\\Windows\\System", "Name": "EnableActivityFeed", "Value": 0, "Original": null },
      { "Path": "HKLM:\\SOFTWARE\\Policies\\Microsoft\\Windows\\System", "Name": "PublishUserActivities", "Value": 0, "Original": null },
      { "Path": "HKLM:\\SOFTWARE\\Policies\\Microsoft\\Windows\\System", "Name": "UploadUserActivities", "Value": 0, "Original": null },
      { "Path": "HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\Privacy", "Name": "TailoredExperiencesWithDiagnosticDataEnabled", "Value": 0, "Original": null }
    ],
    "Test": "$v = Get-Reg 'HKLM:\\SOFTWARE\\Policies\\Microsoft\\Windows\\DataCollection' 'AllowTelemetry'; ($null -ne $v) -and ($v -le 1) -and ((Get-Reg 'HKLM:\\SOFTWARE\\Policies\\Microsoft\\Windows\\System' 'EnableActivityFeed') -eq 0)"
  },
  {
    "Id": "Widgets", "Section": "Esenciales", "Icon": "Window", "Recommended": true, "Reboot": true,
    "Name": "Widgets",
    "Title": "Desactivar Widgets",
    "Description": "Quita el panel de noticias, bolsa y deportes, y el tiempo de la barra de tareas. Se nota tras reiniciar.",
    "Registry": [
      { "Path": "HKLM:\\SOFTWARE\\Policies\\Microsoft\\Dsh", "Name": "AllowNewsAndInterests", "Value": 0, "Original": null }
    ]
  },
  {
    "Id": "Edge", "Section": "Esenciales", "Icon": "Globe", "Recommended": true,
    "Name": "Edge dormido",
    "Title": "Edge dormido",
    "Description": "Edge no arranca con Windows ni se queda abierto por detr&#225;s. No se desinstala: se puede seguir usando.",
    "Registry": [
      { "Path": "HKLM:\\SOFTWARE\\Policies\\Microsoft\\Edge", "Name": "StartupBoostEnabled", "Value": 0, "Original": null },
      { "Path": "HKLM:\\SOFTWARE\\Policies\\Microsoft\\Edge", "Name": "BackgroundModeEnabled", "Value": 0, "Original": null }
    ],
    "Script": "$sa = 'HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\StartupApproved\\Run'\n$props = (Get-ItemProperty 'HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\Run' -ErrorAction SilentlyContinue).PSObject.Properties | Where-Object Name -like 'MicrosoftEdgeAutoLaunch*'\nforeach ($p in $props) { Set-Reg $sa $p.Name ([byte[]](3,0,0,0,0,0,0,0,0,0,0,0)) 'Binary' }\nWrite-Log '   [OK] Edge ya no arranca solo'"
  },
  {
    "Id": "DeliveryOpt", "Section": "Esenciales", "Icon": "Globe", "Recommended": true,
    "Name": "Optimizacion de distribucion",
    "Title": "Sin compartir actualizaciones",
    "Description": "Windows deja de usar tu conexi&#243;n para enviar actualizaciones a otros PCs. Las tuyas siguen llegando igual.",
    "Registry": [
      { "Path": "HKLM:\\SOFTWARE\\Policies\\Microsoft\\Windows\\DeliveryOptimization", "Name": "DODownloadMode", "Value": 0, "Original": null }
    ]
  },
  {
    "Id": "GameDVR", "Section": "Esenciales", "Icon": "Game", "Recommended": true,
    "Name": "Game DVR",
    "Title": "Quitar grabaci&#243;n de fondo",
    "Description": "Windows deja de grabar tus partidas en segundo plano (Game DVR). Da algo de FPS.",
    "Registry": [
      { "Path": "HKCU:\\System\\GameConfigStore", "Name": "GameDVR_Enabled", "Value": 0, "Original": 1 },
      { "Path": "HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\GameDVR", "Name": "AppCaptureEnabled", "Value": 0, "Original": null },
      { "Path": "HKLM:\\SOFTWARE\\Policies\\Microsoft\\Windows\\GameDVR", "Name": "AllowGameDVR", "Value": 0, "Original": null }
    ],
    "Test": "(Get-Reg 'HKCU:\\System\\GameConfigStore' 'GameDVR_Enabled') -eq 0"
  },
  {
    "Id": "Power", "Section": "Esenciales", "Icon": "Bolt", "Recommended": true, "DesktopOnly": true,
    "Name": "Alto rendimiento",
    "Title": "Plan Alto rendimiento",
    "Description": "El procesador no baja de velocidad para ahorrar luz. Solo en sobremesa: en port&#225;tiles se salta solo.",
    "Script": "powercfg /setactive SCHEME_MIN | Out-Null\nWrite-Log '   [OK] Plan Alto rendimiento activado'",
    "UndoScript": "powercfg /setactive SCHEME_BALANCED | Out-Null\nWrite-Log '   [OK] Plan Equilibrado activado'",
    "Test": "(powercfg /getactivescheme) -match '8c5e7fda|e9a42b02'"
  },
  {
    "Id": "Hibernation", "Section": "Esenciales", "Icon": "Power", "Recommended": true, "DesktopOnly": true, "Reboot": true,
    "Name": "Hibernacion",
    "Title": "Desactivar hibernaci&#243;n",
    "Description": "Libera varios GB de disco. En un sobremesa no se usa. En port&#225;tiles se salta solo.",
    "Script": "powercfg /hibernate off | Out-Null\nWrite-Log '   [OK] Hibernacion desactivada'",
    "UndoScript": "powercfg /hibernate on | Out-Null\nWrite-Log '   [OK] Hibernacion activada'",
    "Test": "(Get-Reg 'HKLM:\\SYSTEM\\CurrentControlSet\\Control\\Power' 'HibernateEnabled') -eq 0"
  },
  {
    "Id": "Temp", "Section": "Esenciales", "Icon": "Trash", "Recommended": true,
    "Name": "Archivos temporales",
    "Title": "Borrar archivos temporales",
    "Description": "Vac&#237;a las carpetas TEMP del usuario y de Windows. Lo que est&#233; en uso se queda.",
    "Script": "$antes = 0; $despues = 0\nforeach ($d in @($env:TEMP, \"$env:SystemRoot\\Temp\")) {\n    if (Test-Path $d) {\n        $antes += (Get-ChildItem $d -Recurse -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum\n        Get-ChildItem $d -Force -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue\n        $despues += (Get-ChildItem $d -Recurse -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum\n    }\n}\nWrite-Log ('   [OK] Liberados {0:N0} MB' -f (($antes - $despues) / 1MB))",
    "UndoScript": "Write-Log '   [--] Los temporales borrados no se recuperan (no hacen falta)'"
  },
  {
    "Id": "Copilot", "Section": "Avanzados", "Icon": "Warn", "Recommended": false, "Reboot": true,
    "Name": "Copilot",
    "Title": "Quitar Copilot",
    "Description": "Desinstala la app de Copilot (IA de Windows) y lo desactiva por directiva.",
    "Registry": [
      { "Path": "HKLM:\\SOFTWARE\\Policies\\Microsoft\\Windows\\WindowsCopilot", "Name": "TurnOffWindowsCopilot", "Value": 1, "Original": null },
      { "Path": "HKCU:\\SOFTWARE\\Policies\\Microsoft\\Windows\\WindowsCopilot", "Name": "TurnOffWindowsCopilot", "Value": 1, "Original": null }
    ],
    "Script": "Remove-Apps @('*Copilot*')",
    "UndoScript": "Write-Log '   [OK] Copilot permitido (la app se reinstala desde Microsoft Store)'",
    "Test": "((Get-Reg 'HKLM:\\SOFTWARE\\Policies\\Microsoft\\Windows\\WindowsCopilot' 'TurnOffWindowsCopilot') -eq 1) -and -not ($sync.AppxNames | Where-Object { $_ -like '*Copilot*' })"
  },
  {
    "Id": "BgApps", "Section": "Avanzados", "Icon": "Warn", "Recommended": false,
    "Name": "Apps en segundo plano",
    "Title": "Sin apps de la Store en segundo plano",
    "Description": "Ahorra recursos, pero algunas apps (correo, Tel&#233;fono, alarmas) pueden dejar de avisar.",
    "Registry": [
      { "Path": "HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\BackgroundAccessApplications", "Name": "GlobalUserDisabled", "Value": 1, "Original": 0 }
    ]
  },
  {
    "Id": "Location", "Section": "Avanzados", "Icon": "Warn", "Recommended": false,
    "Name": "Ubicacion",
    "Title": "Desactivar ubicaci&#243;n",
    "Description": "Ninguna app sabr&#225; d&#243;nde est&#225;s. Mapas, el tiempo local o Buscar mi dispositivo dejar&#225;n de funcionar.",
    "Registry": [
      { "Path": "HKLM:\\SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\CapabilityAccessManager\\ConsentStore\\location", "Name": "Value", "Value": "Deny", "Original": "Allow", "Type": "String" }
    ]
  },
  {
    "Id": "ReservedStorage", "Section": "Avanzados", "Icon": "Warn", "Recommended": false, "Reboot": true,
    "Name": "Almacenamiento reservado",
    "Title": "Liberar almacenamiento reservado",
    "Description": "Recupera unos 7 GB que Windows guarda para actualizaciones. Si el disco se llena, alguna podr&#237;a fallar.",
    "Script": "& dism.exe /Online /Set-ReservedStorageState /State:Disabled /Quiet | Out-Null\nWrite-Log \"   [OK] Almacenamiento reservado desactivado (exit $LASTEXITCODE)\"",
    "UndoScript": "& dism.exe /Online /Set-ReservedStorageState /State:Enabled /Quiet | Out-Null\nWrite-Log \"   [OK] Almacenamiento reservado activado (exit $LASTEXITCODE)\""
  }
]
'@ | ConvertFrom-Json
#endregion PKDATA

# Convierte un valor del JSON en codigo PowerShell ('texto', 123, $null)
function ConvertTo-PSLiteral {
    param($v)
    if ($null -eq $v) { return '$null' }
    if ($v -is [string]) { return "'" + $v.Replace("'", "''") + "'" }
    if ($v -is [bool]) { if ($v) { return '$true' } else { return '$false' } }
    return "$v"
}
function Get-RegWriteCode {
    param($r, $value)
    $type = if ($r.Type) { $r.Type } else { 'DWord' }
    if ($null -eq $value) { return "Remove-Reg $(ConvertTo-PSLiteral $r.Path) $(ConvertTo-PSLiteral $r.Name)" }
    return "Set-Reg $(ConvertTo-PSLiteral $r.Path) $(ConvertTo-PSLiteral $r.Name) $(ConvertTo-PSLiteral $value) '$type'"
}

# ---------- Ajustes ----------
# Cada ajuste puede tener:
#   Registry   -> valores a escribir (Value) y a restaurar al deshacer (Original; null = borrar)
#   Script     -> codigo extra al aplicar;  UndoScript -> codigo extra al deshacer
#   Test       -> como saber si ya esta aplicado (si no hay, se comprueban los valores de Registry)
#   DesktopOnly-> se salta en portatiles;   Reboot -> necesita reiniciar
$Tweaks = @(foreach ($d in $PKData['tweaks']) {
    $regs = @($d.Registry | Where-Object { $_ })
    $run  = @($regs | ForEach-Object { Get-RegWriteCode $_ $_.Value })
    $undo = @($regs | ForEach-Object { Get-RegWriteCode $_ $_.Original })
    if ($regs) {
        # Antes de cambiar nada se guarda como estaba; al deshacer se usa esa copia si existe
        # y, si no (ajuste aplicado con una version anterior), los valores de fabrica (Original)
        $snap = ($regs | ForEach-Object { "@{ P = $(ConvertTo-PSLiteral $_.Path); N = $(ConvertTo-PSLiteral $_.Name) }" }) -join ', '
        $run  = @("Save-RegBackup $(ConvertTo-PSLiteral $d.Id) @($snap)") + $run
        $undo = @("if (-not (Restore-RegBackup $(ConvertTo-PSLiteral $d.Id))) {") + $undo + @('}')
    }
    if ($d.Script) { $run += $d.Script } elseif ($regs) { $run += "Write-Log '   [OK] $($d.Name)'" }
    if ($d.UndoScript) { $undo += $d.UndoScript } elseif ($regs) { $undo += "Write-Log '   [OK] $($d.Name) restaurado'" }
    $runCode = $run -join "`n"
    if ($d.DesktopOnly) { $runCode = "if (Test-Laptop) { Write-Log '   [--] Es un portatil: se omite' } else {`n$runCode`n}" }
    $test = $null
    if ($d.Test) { $test = $d.Test }
    elseif ($regs) { $test = ($regs | ForEach-Object { "((Get-Reg $(ConvertTo-PSLiteral $_.Path) $(ConvertTo-PSLiteral $_.Name)) -eq $(ConvertTo-PSLiteral $_.Value))" }) -join ' -and ' }
    if ($test -and $d.DesktopOnly) { $test = "`$sync.IsLaptop -or ($test)" }
    [pscustomobject]@{
        Id = $d.Id; Sec = $d.Section; Icon = $I[$d.Icon]; Rec = [bool]$d.Recommended; Reboot = [bool]$d.Reboot
        Name = $d.Name; Title = $d.Title; Desc = $d.Description
        Run  = [scriptblock]::Create($runCode)
        Undo = [scriptblock]::Create(($undo -join "`n"))
        Test = $(if ($test) { [scriptblock]::Create($test) } else { $null })
    }
})
$TweakTests = @{}
foreach ($tw in $Tweaks) { if ($tw.Test) { $TweakTests[$tw.Id] = $tw.Test } }
# Ajustes que no se ven del todo hasta reiniciar
$TweakReboot = @($Tweaks | Where-Object Reboot | ForEach-Object Id)

# Devuelve Id -> $true/$false (ajuste ya aplicado). No toca la ventana.
function Get-AppliedMap {
    $sync.AppxNames = @(Get-AppxPackage -ErrorAction SilentlyContinue | ForEach-Object Name)
    $sync.IsLaptop = Test-Laptop
    $m = @{}
    foreach ($t in $Tweaks) {
        $m[$t.Id] = $false
        $test = $TweakTests[$t.Id]
        if ($test) { try { $m[$t.Id] = [bool](& $test) } catch {} }
    }
    return $m
}

# ---------- Perfiles de la pagina Inicio ----------
$Profiles = @(foreach ($d in $PKData['profiles']) {
    $ids = if ($d.Tweaks -is [string]) { @($Tweaks | Where-Object Rec | ForEach-Object Id) } else { @($d.Tweaks) }
    [pscustomobject]@{ Id = $d.Id; Icon = $I[$d.Icon]; Title = $d.Title; Desc = $d.Description; Ids = $ids }
})

# ---------- Preferencias (interruptores) ----------
# Registry: On = valor encendido, Off = apagado (null = borrar el valor)
# DefaultOn: como esta Windows si el valor no existe.  Get: prueba propia (opcional)
$Prefs = @(foreach ($d in $PKData['prefs']) {
    $regs = @($d.Registry)
    $setCode = "param(`$on)`n" + (($regs | ForEach-Object { "if (`$on) { $(Get-RegWriteCode $_ $_.On) } else { $(Get-RegWriteCode $_ $_.Off) }" }) -join "`n")
    if ($d.Note) { $setCode += "`nWrite-Log '   $($d.Note)'" }
    if ($d.Get) { $getCode = $d.Get }
    else {
        $getCode = ($regs | ForEach-Object {
            $ifNull = if (($null -eq $_.On) -or $d.DefaultOn) { '$true' } else { '$false' }
            "`$(`$v = Get-Reg $(ConvertTo-PSLiteral $_.Path) $(ConvertTo-PSLiteral $_.Name); if (`$null -eq `$v) { $ifNull } else { `$v -eq $(ConvertTo-PSLiteral $_.On) })"
        }) -join ' -and '
    }
    [pscustomobject]@{
        Id = $d.Id; Icon = $I[$d.Icon]; Explorer = [bool]$d.Explorer; Sec = "$($d.Section)"; Title = $d.Title; Desc = $d.Description
        Get = [scriptblock]::Create($getCode); Set = [scriptblock]::Create($setCode)
    }
})

# ---------- Programas (winget) ----------
# Match = expresion para reconocerlo en la lista de programas de Windows si winget no lo identifica
$Apps = @(foreach ($d in $PKData['apps']) { [pscustomobject]@{ Cat = $d.Category; Name = $d.Name; Id = $d.Id; Match = $d.Match } })

# ---------- Funciones de Windows ----------
$Features = @(foreach ($d in $PKData['features']) { [pscustomobject]@{ Id = $d.Id; Icon = $I[$d.Icon]; Names = @($d.Names); Title = $d.Title; Desc = $d.Description } })

# ---------- Consejos de la pagina Arranque ----------
$StartupHints = @(foreach ($d in $PKData['startup-hints']) { @{ Rx = $d.Match; Hint = $d.Hint } })

# ============================================================
#  ARRANQUE (programas que se abren con Windows)
# ============================================================
# Los consejos ($StartupHints) vienen de config/startup-hints.json
# Cada entrada tiene Kind:
#   Run   -> claves Run del registro y carpeta Inicio (se apaga como en el Administrador de tareas)
#   Task  -> tareas programadas que se lanzan al iniciar sesion (no las de Microsoft)
#   Store -> apps de la Microsoft Store con tarea de inicio (Spotify, Teams, Terminal...)
$StoreStartupKey = 'HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\SystemAppData'

function Get-StartupEntries {
    $list = New-Object System.Collections.ArrayList
    $sources = @(
        @{ Run='HKCU:\Software\Microsoft\Windows\CurrentVersion\Run';             Ap='HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run' }
        @{ Run='HKLM:\Software\Microsoft\Windows\CurrentVersion\Run';             Ap='HKLM:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run' }
        @{ Run='HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'; Ap='HKLM:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run32' }
    )
    foreach ($s in $sources) {
        $p = Get-ItemProperty $s.Run -ErrorAction SilentlyContinue
        if (-not $p) { continue }
        $ap = Get-ItemProperty $s.Ap -ErrorAction SilentlyContinue
        foreach ($prop in ($p.PSObject.Properties | Where-Object { $_.Name -notlike 'PS*' })) {
            $raw = if ($ap) { $ap.($prop.Name) } else { $null }
            $enabled = -not ($raw -and (($raw[0] -band 1) -eq 1))
            [void]$list.Add([pscustomobject]@{ Kind = 'Run'; Name = $prop.Name; Cmd = "$($prop.Value)"; Ap = $s.Ap; Enabled = $enabled })
        }
    }
    foreach ($f in @(@{ Dir = [Environment]::GetFolderPath('Startup');       Ap = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder' },
                     @{ Dir = [Environment]::GetFolderPath('CommonStartup'); Ap = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder' })) {
        $ap = Get-ItemProperty $f.Ap -ErrorAction SilentlyContinue
        Get-ChildItem $f.Dir -File -ErrorAction SilentlyContinue | Where-Object Name -ne 'desktop.ini' | ForEach-Object {
            $raw = if ($ap) { $ap.($_.Name) } else { $null }
            $enabled = -not ($raw -and (($raw[0] -band 1) -eq 1))
            [void]$list.Add([pscustomobject]@{ Kind = 'Run'; Name = $_.Name; Cmd = $_.FullName; Ap = $f.Ap; Enabled = $enabled })
        }
    }

    # Tareas programadas al iniciar sesion (las de \Microsoft\ son de Windows: no se tocan)
    try {
        Get-ScheduledTask -ErrorAction Stop | Where-Object {
            $_.TaskPath -notlike '\Microsoft\*' -and
            ($_.Triggers | Where-Object { $_.CimClass.CimClassName -eq 'MSFT_TaskLogonTrigger' })
        } | ForEach-Object {
            $exe = "$(@($_.Actions)[0].Execute)".Trim('"')
            $name = $_.TaskName -replace '-S-1-5-[\d-]+$', '' -replace '\{[0-9A-Fa-f-]{36}\}', '' -replace '\s+$', ''
            [void]$list.Add([pscustomobject]@{ Kind = 'Task'; Name = $name; Cmd = $exe; TaskPath = $_.TaskPath; TaskName = $_.TaskName
                                               Enabled = ("$($_.State)" -ne 'Disabled') })
        }
    } catch {}

    # Apps de la Store. State: 0 apagada, 1 apagada por el usuario, 2 encendida, 3/4 la decide una directiva
    try {
        $pkgs = @{}
        foreach ($p in @(Get-AppxPackage -ErrorAction SilentlyContinue)) { $pkgs[$p.PackageFamilyName] = $p }
        foreach ($fam in @(Get-ChildItem $StoreStartupKey -ErrorAction Stop)) {
            foreach ($t in @(Get-ChildItem $fam.PSPath -ErrorAction SilentlyContinue)) {
                if ($t.GetValueNames() -notcontains 'State') { continue }
                $state = [int]$t.GetValue('State')
                if ($state -ge 3) { continue }
                $pfn = $fam.PSChildName
                $pkg = $pkgs[$pfn]
                if (-not $pkg) { continue }
                $name = $pkg.Name
                try {
                    $dn = "$((Get-AppxPackageManifest $pkg -ErrorAction Stop).Package.Properties.DisplayName)"
                    if ($dn -and $dn -notlike 'ms-resource:*') { $name = $dn }
                } catch {}
                [void]$list.Add([pscustomobject]@{ Kind = 'Store'; Name = $name; Cmd = "$($pkg.Name) (Microsoft Store)"; Key = $t.PSPath
                                                   Enabled = ($state -eq 2) })
            }
        }
    } catch {}
    return $list
}
function Set-StartupEntry($entry, [bool]$on) {
    switch ($entry.Kind) {
        'Task' {
            try {
                if ($on) { Enable-ScheduledTask -TaskPath $entry.TaskPath -TaskName $entry.TaskName -ErrorAction Stop | Out-Null }
                else     { Disable-ScheduledTask -TaskPath $entry.TaskPath -TaskName $entry.TaskName -ErrorAction Stop | Out-Null }
            } catch { Write-Log "   [!!] No se pudo cambiar la tarea $($entry.TaskName): $($_.Exception.Message)"; return }
        }
        'Store' { Set-Reg $entry.Key 'State' $(if ($on) { 2 } else { 1 }) 'DWord' }
        default {
            $b = if ($on) { 2 } else { 3 }
            Set-Reg $entry.Ap $entry.Name ([byte[]]($b,0,0,0,0,0,0,0,0,0,0,0)) 'Binary'
        }
    }
    $entry.Enabled = $on
}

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

# ============================================================
#  HERRAMIENTAS (acciones de un clic)
# ============================================================
$DrsDir    = 'C:\ProgramData\NVIDIA Corporation\Drs'
$BackupDir = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'PKTools\NVIDIA'
$Tools = @(
    [pscustomobject]@{ Id='FixSearch'; Icon=$I.Search; Btn='Reparar'; Title='Reparar el buscador'
        Desc='Activa la indexaci&#243;n en modo Cl&#225;sica (solo tus carpetas) y reinicia el buscador. Quita el aviso &quot;Se deshabilit&#243; la indexaci&#243;n&quot;.'
        Run={
            try { Set-Service WSearch -StartupType Automatic -ErrorAction Stop; Start-Service WSearch -ErrorAction Stop; Write-Log "   [OK] Servicio Windows Search activo" } catch { Write-Log "   [!!] $($_.Exception.Message)" }
            Set-Reg 'HKLM:\SOFTWARE\Microsoft\Windows Search\Gather\Windows\SystemIndex' 'EnableFindMyFiles' 0
            Get-Process SearchHost, SearchApp -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
            Write-Log "   [OK] Indexacion en modo Clasica y buscador reiniciado"
        } }
    [pscustomobject]@{ Id='RestoreNow'; Icon=$I.Restore; Btn='Crear'; Title='Crear punto de restauraci&#243;n'
        Desc='Guarda ahora mismo una copia de la configuraci&#243;n de Windows.'
        Run={ New-RestorePoint; $sync.HwLoaded = $false } }
    [pscustomobject]@{ Id='OpenRestore'; Icon=$I.Undo; Btn='Abrir'; Title='Volver a un punto de restauraci&#243;n'
        Desc='Abre Restaurar sistema para deshacer cambios volviendo a un punto anterior.'
        Run={ Start-Process rstrui.exe; Write-Log "   [OK] Restaurar sistema abierto" } }
    [pscustomobject]@{ Id='NvBackup'; Icon=$I.Save; Btn='Guardar'; Title='Copia de ajustes de NVIDIA'
        Desc='Guarda tus ajustes 3D (baja latencia, l&#237;mite de FPS, G-SYNC...) en Documentos\PKTools\NVIDIA.'
        Run={
            if (-not (Test-Path "$DrsDir\nvdrsdb0.bin")) { Write-Log "   [--] No hay ajustes de NVIDIA en este PC"; return }
            $dst = Join-Path $BackupDir (Get-Date -Format 'yyyy-MM-dd_HH-mm')
            New-Item -ItemType Directory -Force $dst | Out-Null
            Copy-Item "$DrsDir\nvdrsdb*.bin" $dst -Force
            Write-Log "   [OK] Copia guardada en $dst"
        } }
    [pscustomobject]@{ Id='NvRestore'; Icon=$I.Undo; Btn='Restaurar'; Title='Restaurar ajustes de NVIDIA'
        Desc='Recupera la &#250;ltima copia. &#218;til si una actualizaci&#243;n del driver te los ha borrado. La pantalla puede parpadear.'
        Run={
            $last = Get-ChildItem $BackupDir -Directory -ErrorAction SilentlyContinue | Sort-Object Name | Select-Object -Last 1
            if (-not $last) { Write-Log "   [--] No hay ninguna copia. Usa antes 'Copia de ajustes de NVIDIA'."; return }
            $r = [System.Windows.MessageBox]::Show("Restaurar los ajustes de NVIDIA de $($last.Name)? La pantalla puede parpadear un momento.", $AppName, 'YesNo', 'Question')
            if ($r -ne 'Yes') { return }
            try {
                Stop-Service 'NVDisplay.ContainerLocalSystem' -Force -ErrorAction Stop
                Copy-Item "$($last.FullName)\nvdrsdb*.bin" $DrsDir -Force -ErrorAction Stop
                Write-Log "   [OK] Ajustes de NVIDIA restaurados desde $($last.Name)"
            } catch { Write-Log "   [!!] $($_.Exception.Message)" }
            finally { Start-Service 'NVDisplay.ContainerLocalSystem' -ErrorAction SilentlyContinue }
        } }
    [pscustomobject]@{ Id='Explorer'; Icon=$I.Refresh; Btn='Reiniciar'; Title='Reiniciar el Explorador'
        Desc='Aplica al momento los cambios de la barra de tareas, iconos y Explorador sin reiniciar el PC.'
        Run={
            Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue
            Start-Sleep -Milliseconds 1500
            if (-not (Get-Process explorer -ErrorAction SilentlyContinue)) { Start-Process explorer.exe }
            Write-Log "   [OK] Explorador reiniciado"
        } }
    [pscustomobject]@{ Id='RepairWin'; Icon=$I.Shield; Btn='Abrir'; Title='Reparar archivos de Windows'
        Desc='Ejecuta SFC y DISM en una ventana aparte. Tarda 10-20 minutos. &#218;til si Windows da errores raros.'
        Run={
            Start-Process powershell.exe -ArgumentList '-NoProfile -NoExit -Command "Write-Host ''PKTools - Reparando Windows (no cierres esta ventana)'' -ForegroundColor Magenta; DISM /Online /Cleanup-Image /RestoreHealth; sfc /scannow; Write-Host ''Terminado. Ya puedes cerrar esta ventana.'' -ForegroundColor Green"'
            Write-Log "   [OK] Reparacion iniciada en otra ventana"
        } }
    [pscustomobject]@{ Id='DiskClean'; Icon=$I.Trash; Btn='Abrir'; Title='Liberador de espacio'
        Desc='La herramienta de Windows para borrar restos de actualizaciones, miniaturas y la papelera.'
        Run={ Start-Process cleanmgr.exe; Write-Log "   [OK] Liberador de espacio abierto" } }
    [pscustomobject]@{ Id='DevDrive'; Icon=$I.Code; Btn='Abrir'; Title='Crear una Dev Drive'
        Desc='Una unidad para tus proyectos de c&#243;digo: git, npm y las compilaciones van m&#225;s r&#225;pido porque el antivirus la revisa en modo ligero. Se crea en Configuraci&#243;n &gt; Discos y vol&#250;menes.'
        Run={
            $b = [Environment]::OSVersion.Version.Build
            if ($b -lt 22621) { Write-Log "   [--] Dev Drive necesita Windows 11 22H2 o posterior (tienes la compilacion $b)"; return }
            Start-Process 'ms-settings:disksandvolumes'
            Write-Log "   [OK] Abierto Discos y volumenes: pulsa 'Crear Dev Drive'"
        } }
    [pscustomobject]@{ Id='ResetNet'; Icon=$I.Globe; Btn='Resetear'; Title='Resetear la red'
        Desc='Si internet va mal o no conecta: reinicia Winsock, TCP/IP y la cach&#233; DNS. Hay que reiniciar el PC despu&#233;s.'
        Run={
            netsh winsock reset | Out-Null
            netsh int ip reset | Out-Null
            ipconfig /flushdns | Out-Null
            Write-Log "   [OK] Red reseteada (Winsock, TCP/IP y cache DNS). Reinicia el PC."
        } }
    [pscustomobject]@{ Id='FixWU'; Icon=$I.Refresh; Btn='Reparar'; Title='Reparar Windows Update'
        Desc='Si las actualizaciones se atascan o dan error: para el servicio, vac&#237;a su cach&#233; y lo vuelve a arrancar.'
        Run={
            $svcs = 'wuauserv', 'bits', 'cryptsvc', 'msiserver'
            foreach ($s in $svcs) { Stop-Service $s -Force -ErrorAction SilentlyContinue }
            foreach ($d in "$env:windir\SoftwareDistribution", "$env:windir\System32\catroot2") {
                if (Test-Path "$d.old") { Remove-Item "$d.old" -Recurse -Force -ErrorAction SilentlyContinue }
                if (Test-Path $d) {
                    try { Rename-Item $d "$(Split-Path $d -Leaf).old" -ErrorAction Stop; Write-Log "   [OK] Cache vaciada: $d" }
                    catch { Write-Log "   [!!] No se pudo vaciar $d : $($_.Exception.Message)" }
                }
            }
            foreach ($s in $svcs) { Start-Service $s -ErrorAction SilentlyContinue }
            Write-Log "   [OK] Windows Update reiniciado. Vuelve a buscar actualizaciones."
        } }
    [pscustomobject]@{ Id='Export'; Icon=$I.Save; Btn='Exportar'; UI=$true; Title='Exportar mi configuraci&#243;n'
        Desc='Guarda en un archivo tus ajustes aplicados, tus preferencias y tus programas, para dejar otro PC igual que este.'
        Run={ Export-PKConfig } }
    [pscustomobject]@{ Id='Import'; Icon=$I.Undo; Btn='Importar'; UI=$true; Title='Importar configuraci&#243;n'
        Desc='Abre un archivo .pktools.json y aplica en este PC lo que falte: ajustes, preferencias y programas. Antes ver&#225;s un resumen.'
        Run={ Import-PKConfig } }
)

# ============================================================
#  EQUIPO (diagnostico, no cambia nada)
# ============================================================
# Veredicto de la RAM a partir de los modulos (Win32_PhysicalMemory). No toca el sistema:
# se puede probar con modulos inventados.
#   SMBIOSMemoryType: 24 = DDR3, 26 = DDR4, 34 = DDR5 (0 = desconocido: se deduce por la velocidad)
#   Sin XMP/EXPO la RAM va a la velocidad basica: DDR4 hasta 2666 MHz, DDR5 hasta 4800 MHz
function Get-RamVerdict {
    param([object[]]$Modules, [bool]$IsLaptop)
    $Modules = @($Modules | Where-Object { $_ })
    $gb  = [int](($Modules | Measure-Object Capacity -Sum).Sum / 1GB)
    $mhz = [int](($Modules | ForEach-Object { [int]$_.ConfiguredClockSpeed } | Measure-Object -Minimum).Minimum)
    $type = [int](($Modules | Select-Object -First 1).SMBIOSMemoryType)
    $gen = switch ($type) { 34 { 'DDR5' } 26 { 'DDR4' } 24 { 'DDR3' } default { if ($mhz -ge 4000) { 'DDR5' } elseif ($mhz -ge 2133) { 'DDR4' } else { '' } } }
    $base = switch ($gen) { 'DDR5' { 4800 } 'DDR4' { 2666 } default { 0 } }
    $val = ("$gb GB $gen a $mhz MHz" -replace '\s+', ' ')
    $notes = @(); $state = 'ok'
    if ($base -and $mhz -and $mhz -le $base) {
        if ($IsLaptop) { $notes += 'Velocidad b&#225;sica (en port&#225;tiles no se suele poder cambiar)' }
        else { $notes += 'Va a velocidad b&#225;sica: activa XMP/EXPO en la BIOS'; $state = 'warn' }
    } elseif ($base) { $notes += 'Velocidad correcta (XMP/EXPO activo)' }
    if ($Modules.Count -eq 1) {
        if ($IsLaptop) { $notes += 'un solo m&#243;dulo (canal simple)' }
        else { $notes += 'un solo m&#243;dulo: va en canal simple. Con dos iguales rinde bastante m&#225;s'; $state = 'warn' }
    } elseif ($Modules.Count -ge 2) { $notes += "$($Modules.Count) m&#243;dulos" }
    if (-not $notes) { $notes = @('Sin datos de velocidad') ; $state = 'info' }
    $hint = ($notes -join '; ')
    return @{ Val = $val; Hint = $hint.Substring(0, 1).ToUpper() + $hint.Substring(1); State = $state }
}

function Get-HwInfo {
    $h = [ordered]@{}
    try { $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
          $h.Cpu = @{ Val = ($cpu.Name.Trim() -replace '\(R\)|\(TM\)|CPU|\s+@.*$', '' -replace '\s+', ' '); Hint = "$($cpu.NumberOfCores) n&#250;cleos / $($cpu.NumberOfLogicalProcessors) hilos"; State = 'info' } } catch {}
    try {
        $ram = @(Get-CimInstance Win32_PhysicalMemory)
        $h.Ram = Get-RamVerdict -Modules $ram -IsLaptop (Test-Laptop)
    } catch {}
    try {
        $gpu = Get-CimInstance Win32_VideoController | Where-Object CurrentRefreshRate | Select-Object -First 1
        if (-not $gpu) { $gpu = Get-CimInstance Win32_VideoController | Select-Object -First 1 }
        $h.Gpu = @{ Val = $gpu.Name; Hint = "Driver $($gpu.DriverVersion)"; State = 'info' }
        if ($gpu.CurrentRefreshRate) {
            if ($gpu.MaxRefreshRate -gt ($gpu.CurrentRefreshRate + 5)) { $h.Hz = @{ Val = "$($gpu.CurrentRefreshRate) Hz"; Hint = "Admite $($gpu.MaxRefreshRate) Hz: s&#250;belo en Pantalla avanzada"; State = 'warn' } }
            else { $h.Hz = @{ Val = "$($gpu.CurrentRefreshRate) Hz"; Hint = "$($gpu.CurrentHorizontalResolution)x$($gpu.CurrentVerticalResolution), a su m&#225;ximo"; State = 'ok' } }
        }
    } catch {}
    try {
        if (Get-Command nvidia-smi -ErrorAction SilentlyContinue) {
            $txt = (nvidia-smi -q -d MEMORY) -join "`n"
            if ($txt -match 'BAR1 Memory Usage\s+Total\s+:\s+(\d+)') {
                if ([int]$Matches[1] -gt 256) { $h.Bar = @{ Val = 'Activado'; Hint = "Ventana de $($Matches[1]) MiB"; State = 'ok' } }
                else { $h.Bar = @{ Val = 'Apagado'; Hint = 'Activa Re-Size BAR y Above 4G Decoding en la BIOS'; State = 'warn' } }
            }
        } else { $h.Bar = @{ Val = 'Sin comprobar'; Hint = 'Solo se comprueba en gr&#225;ficas NVIDIA'; State = 'info' } }
    } catch {}
    try {
        $c = Get-PSDrive ($env:SystemDrive.TrimEnd(':'))
        $free = $c.Free / 1GB; $tot = ($c.Used + $c.Free) / 1GB
        $st = if ($free / $tot -lt 0.1) { 'warn' } else { 'ok' }
        $kind = try { (Get-Partition -DriveLetter $env:SystemDrive.TrimEnd(':') | Get-Disk | Get-PhysicalDisk).MediaType } catch { '' }
        $h.Disk = @{ Val = ("{0:N0} GB libres" -f $free); Hint = ("de {0:N0} GB {1}" -f $tot, $kind); State = $st }
    } catch {}
    try {
        # Discos internos sin ninguna particion: estan conectados pero Windows no los usa
        $disks = @(Get-Disk -ErrorAction Stop | Where-Object { $_.BusType -notin 'USB', 'SD', 'MMC', 'Virtual', 'File Backed Virtual' })
        $empty = @($disks | Where-Object { $_.NumberOfPartitions -eq 0 -or $_.PartitionStyle -eq 'RAW' })
        if ($empty) {
            $list = ($empty | ForEach-Object { "{0} ({1:N0} GB)" -f $_.FriendlyName.Trim(), ($_.Size / 1GB) }) -join ', '
            $h.Disks = @{ Val = "$($empty.Count) sin usar"; Hint = "$list sin formato: Administraci&#243;n de discos &gt; clic derecho en No asignado &gt; Nuevo volumen simple"; State = 'warn' }
        } else {
            $h.Disks = @{ Val = "$($disks.Count) en uso"; Hint = 'Todos los discos tienen formato'; State = 'ok' }
        }
    } catch {}
    try {
        $plan = (powercfg /getactivescheme) -replace '^.*\(', '' -replace '\)\s*$', ''
        $h.Power = @{ Val = $plan; Hint = $(if (Test-Laptop) { 'Port&#225;til' } else { 'Sobremesa' }); State = 'info' }
    } catch {}
    try {
        $n = @(Get-ComputerRestorePoint -ErrorAction SilentlyContinue).Count
        if ($n -eq 0) { $h.Restore = @{ Val = '0 puntos'; Hint = 'Crea uno en Optimizar antes de tocar nada'; State = 'warn' } }
        else { $h.Restore = @{ Val = "$n puntos"; Hint = 'Puedes volver atr&#225;s si algo falla'; State = 'ok' } }
    } catch {}
    try {
        $act = @(Get-StartupEntries | Where-Object Enabled | ForEach-Object Name)
        $st = if ($act.Count -gt 6) { 'warn' } else { 'ok' }
        $h.Startup = @{ Val = "$($act.Count) activos"; Hint = (($act | Select-Object -First 6) -join ', '); State = $st; List = $act }
    } catch {}
    try { $os = Get-CimInstance Win32_OperatingSystem
          $h.Os = @{ Val = ($os.Caption -replace 'Microsoft ', ''); Hint = "Compilaci&#243;n $($os.BuildNumber)"; State = 'info' } } catch {}
    return $h
}

# ============================================================
#  FUNCIONES DE WINDOWS (caracteristicas opcionales)
# ============================================================
# La lista ($Features) viene de config/features.json
$FeatScanCode = "`$names = @('" + ((@($Features | ForEach-Object { $_.Names }) | Select-Object -Unique) -join "','") + "')`n" + @'
$st = @{}
foreach ($n in $names) {
    try { $st[$n] = "$((Get-WindowsOptionalFeature -Online -FeatureName $n -ErrorAction Stop).State)" } catch { $st[$n] = 'NoDisponible' }
}
$sync.FeatState = $st
Write-Log "   [OK] Funciones de Windows revisadas"
'@

# ============================================================
#  CONFIGURACION EXPORTABLE (.pktools.json)
# ============================================================
# Calcula que falta en este PC para dejarlo como dice el archivo
function Get-ConfigPlan {
    param($cfg)
    $applied = Get-AppliedMap
    $ids = @($cfg.Ajustes)
    $tw = @($Tweaks | Where-Object { ($ids -contains $_.Id) -and $_.Id -ne 'RestorePoint' -and -not $applied[$_.Id] })
    $pf = [ordered]@{}
    if ($cfg.Preferencias) {
        foreach ($p in $cfg.Preferencias.PSObject.Properties) {
            $def = $Prefs | Where-Object Id -eq $p.Name
            if (-not $def) { continue }
            $cur = $false; try { $cur = [bool](& $def.Get) } catch {}
            if ($cur -ne [bool]$p.Value) { $pf[$p.Name] = [bool]$p.Value }
        }
    }
    # Solo programas de la lista de PKTools (config/apps.json). Un archivo .pktools.json puede
    # venir de otra persona: un Id desconocido se ignora, nunca se convierte en codigo.
    $ap = @($cfg.Programas | Where-Object { $_ } | ForEach-Object {
        $aid = "$_"; $a = $Apps | Where-Object Id -eq $aid
        if ($a) { $a }
        else {
            $safe = if ($aid.Length -gt 60) { $aid.Substring(0, 60) + '...' } else { $aid }
            Write-Log ("   [--] Programa desconocido ignorado: {0}" -f ($safe -replace '[^\x20-\x7E]', '?'))
        }
    })
    return @{ Tweaks = $tw; Prefs = $pf; Apps = $ap }
}

# ============================================================
#  MODO AUTOMATICO (sin ventana): -Perfil / -Config
# ============================================================
if ($Perfil -or $Config) {
    $sync.Headless = $true
    Write-Host ""
    Write-Host "  $AppName v$AppVersion - modo automatico" -ForegroundColor Magenta
    Write-Host "  Registro: $logFile" -ForegroundColor DarkGray
    Write-Host ""
    $cfg = [pscustomobject]@{ Ajustes = @(); Preferencias = $null; Programas = @() }
    if ($Config) {
        if (-not (Test-Path $Config)) { Write-Host "No existe el archivo: $Config" -ForegroundColor Red; return }
        try { $cfg = Get-Content $Config -Raw | ConvertFrom-Json -ErrorAction Stop } catch { Write-Host "El archivo no es una configuracion valida de PKTools." -ForegroundColor Red; return }
    }
    if ($Perfil) {
        $pmap = @{ Gaming = 'Gaming'; Privacidad = 'Privacy'; Limpieza = 'Clean'; Completo = 'Full' }
        $cfg.Ajustes = @(@($cfg.Ajustes) + @(($Profiles | Where-Object Id -eq $pmap[$Perfil]).Ids) | Select-Object -Unique)
    }
    $plan = Get-ConfigPlan $cfg
    Write-Host ("  Pendiente: {0} ajustes, {1} preferencias, {2} programas" -f $plan.Tweaks.Count, $plan.Prefs.Count, $plan.Apps.Count)
    Write-Host ""
    if (($plan.Tweaks.Count + $plan.Prefs.Count + $plan.Apps.Count) -eq 0) {
        Write-Host "  Este PC ya tiene todo. No se ha cambiado nada." -ForegroundColor Green
        return
    }
    if ($plan.Tweaks.Count) {
        Write-Log ">> Punto de restauracion"
        New-RestorePoint
        if (-not $sync.RestoreOk) { Write-Host "Cancelado: no se pudo crear el punto de restauracion. No se ha cambiado nada." -ForegroundColor Red; return }
        foreach ($t in $plan.Tweaks) {
            Write-Log ">> $($t.Name)"
            try { & $t.Run | Out-Null } catch { Write-Log "   [!!] Error: $($_.Exception.Message)" }
        }
    }
    foreach ($k in $plan.Prefs.Keys) {
        $def = $Prefs | Where-Object Id -eq $k
        Write-Log (">> Preferencia {0}: {1}" -f $k, $(if ($plan.Prefs[$k]) { 'activada' } else { 'desactivada' }))
        try { & $def.Set $plan.Prefs[$k] } catch { Write-Log "   [!!] Error: $($_.Exception.Message)" }
    }
    if ($plan.Apps.Count -and -not (Get-Command winget -ErrorAction SilentlyContinue)) { Write-Log "   [!!] winget no esta disponible: no se instalan programas" }
    elseif ($plan.Apps.Count) {
        foreach ($a in $plan.Apps) { Write-Log ">> $($a.Name)"; & ([scriptblock]::Create((Get-WingetCode $a.Id $a.Name))) }
    }
    Write-Host ""
    Write-Host "  Terminado." -ForegroundColor Green
    if ($Reiniciar) { Write-Host "  Reiniciando en 10 segundos..."; Start-Sleep 10; Restart-Computer -Force }
    else { Write-Host "  Reinicia el PC para que se aplique todo." }
    return
}

# ============================================================
#  XAML - generadores de tarjetas
# ============================================================
function New-Card([string]$name, [string]$icon, [string]$title, [string]$desc, [string]$ctlName, [string]$ctlStyle, [string]$badgeText = 'APLICADO', [switch]$Logo) {
    # Con -Logo el circulo lleva una imagen (el logo del programa) y el icono de categoria
    # oculto debajo, que se muestra si el logo no se puede cargar
    $bubble = if ($Logo) {
        "<Border Style=`"{StaticResource Bubble}`"><Grid><TextBlock x:Name=`"glyph_$name`" Text=`"&#x$icon;`" Style=`"{StaticResource Icon}`" Visibility=`"Collapsed`"/>" +
        "<Image x:Name=`"img_$name`" Width=`"26`" Height=`"26`" RenderOptions.BitmapScalingMode=`"HighQuality`"/></Grid></Border>"
    } else {
        "<Border Style=`"{StaticResource Bubble}`"><TextBlock Text=`"&#x$icon;`" Style=`"{StaticResource Icon}`"/></Border>"
    }
@"
<Border x:Name="card_$name" Style="{StaticResource Card}" Tag="$name">
  <Grid>
    <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
    $bubble
    <StackPanel Grid.Column="1" Margin="14,0,12,0" VerticalAlignment="Center">
      <StackPanel Orientation="Horizontal">
        <TextBlock Text="$title" Style="{StaticResource CardTitle}"/>
        <Border x:Name="badge_$name" Visibility="Collapsed" Background="#12352A" CornerRadius="5" Padding="7,1" Margin="10,0,0,0" VerticalAlignment="Center">
          <TextBlock Text="$badgeText" Foreground="#34D399" FontSize="10" FontWeight="Bold"/>
        </Border>
        <Border x:Name="badge2_$name" Visibility="Collapsed" Background="#3A2A0E" CornerRadius="5" Padding="7,1" Margin="6,0,0,0" VerticalAlignment="Center">
          <TextBlock Text="ACTUALIZAR" Foreground="#F59E0B" FontSize="10" FontWeight="Bold"/>
        </Border>
      </StackPanel>
      <TextBlock Text="$desc" Style="{StaticResource CardDesc}"/>
    </StackPanel>
    <CheckBox x:Name="$ctlName" Tag="$name" Grid.Column="2" Style="{StaticResource $ctlStyle}" VerticalAlignment="Center"/>
  </Grid>
</Border>
"@
}
$essCards  = ($Tweaks | Where-Object Sec -eq 'Esenciales' | ForEach-Object { New-Card "t_$($_.Id)" $_.Icon $_.Title $_.Desc "chk_$($_.Id)" 'Round' }) -join ''
$advCards  = ($Tweaks | Where-Object Sec -eq 'Avanzados'  | ForEach-Object { New-Card "t_$($_.Id)" $_.Icon $_.Title $_.Desc "chk_$($_.Id)" 'Round' }) -join ''
$prefCards = ($Prefs | Where-Object Sec -ne 'Programacion' | ForEach-Object { New-Card "p_$($_.Id)" $_.Icon $_.Title $_.Desc "pref_$($_.Id)" 'Switch' }) -join ''
$devCards  = ($Prefs | Where-Object Sec -eq 'Programacion' | ForEach-Object { New-Card "p_$($_.Id)" $_.Icon $_.Title $_.Desc "pref_$($_.Id)" 'Switch' }) -join ''
$appIdx = 0
$appSections = ($Apps | Group-Object Cat | ForEach-Object {
    $cards = ($_.Group | ForEach-Object {
        $_ | Add-Member -NotePropertyName Key -NotePropertyValue "a_$appIdx" -Force
        New-Card "a_$appIdx" $CatIcon[$_.Cat] $_.Name $_.Id "app_$appIdx" 'Round' 'INSTALADO' -Logo
        $appIdx++
    }) -join ''
    $cat = $_.Name -replace 'Programacion', 'Programaci&#243;n' -replace 'Comunicacion', 'Comunicaci&#243;n'
    "<TextBlock Text=`"$cat`" Style=`"{StaticResource Section}`"/><UniformGrid Columns=`"3`">$cards</UniformGrid>"
}) -join ''
$profileCards = ($Profiles | ForEach-Object {
@"
<Button x:Name="prof_$($_.Id)" Tag="$($_.Id)" Style="{StaticResource ProfileBtn}">
  <StackPanel>
    <Border Style="{StaticResource Bubble}" HorizontalAlignment="Left" Width="44" Height="44" CornerRadius="12"><TextBlock Text="&#x$($_.Icon);" Style="{StaticResource Icon}" FontSize="20"/></Border>
    <TextBlock Text="$($_.Title)" FontSize="17" FontWeight="SemiBold" Foreground="#F4F1FA" Margin="0,14,0,4"/>
    <TextBlock Text="$($_.Desc)" Style="{StaticResource CardDesc}"/>
    <TextBlock Text="$($_.Ids.Count) ajustes  &#x2192;" Foreground="#C084FC" FontSize="12" Margin="0,12,0,0"/>
  </StackPanel>
</Button>
"@ }) -join ''
$hwKeys = [ordered]@{ Cpu=@($I.Cpu,'Procesador'); Ram=@($I.Ram,'Memoria RAM'); Gpu=@($I.Monitor,'Tarjeta gr&#225;fica'); Hz=@($I.Monitor,'Monitor')
                      Bar=@($I.Bolt,'Resizable BAR'); Disk=@($I.Disk,'Disco del sistema'); Disks=@($I.Disk,'Otros discos'); Power=@($I.Power,'Plan de energ&#237;a')
                      Restore=@($I.Restore,'Restauraci&#243;n'); Startup=@($I.Apps,'Arranque'); Os=@($I.Window,'Windows') }
$hwCards = ($hwKeys.Keys | ForEach-Object {
@"
<Border Style="{StaticResource Card}">
  <Grid>
    <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
    <Border Style="{StaticResource Bubble}" VerticalAlignment="Top"><TextBlock Text="&#x$($hwKeys[$_][0]);" Style="{StaticResource Icon}"/></Border>
    <StackPanel Grid.Column="1" Margin="14,0,0,0">
      <StackPanel Orientation="Horizontal">
        <Ellipse x:Name="hwdot_$_" Width="8" Height="8" Fill="#4B4560" Margin="0,0,7,0" VerticalAlignment="Center"/>
        <TextBlock Text="$($hwKeys[$_][1])" Foreground="#9A95AD" FontSize="12"/>
      </StackPanel>
      <TextBlock x:Name="hwval_$_" Text="..." Foreground="#F4F1FA" FontSize="16" FontWeight="SemiBold" Margin="0,4,0,2" TextTrimming="CharacterEllipsis"/>
      <TextBlock x:Name="hwhint_$_" Text="" Style="{StaticResource CardDesc}"/>
    </StackPanel>
  </Grid>
</Border>
"@ }) -join ''

$toolCards = ($Tools | ForEach-Object {
@"
<Border Style="{StaticResource Card}">
  <Grid>
    <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
    <Border Style="{StaticResource Bubble}"><TextBlock Text="&#x$($_.Icon);" Style="{StaticResource Icon}"/></Border>
    <StackPanel Grid.Column="1" Margin="14,0,12,0" VerticalAlignment="Center">
      <TextBlock Text="$($_.Title)" Style="{StaticResource CardTitle}"/>
      <TextBlock Text="$($_.Desc)" Style="{StaticResource CardDesc}"/>
    </StackPanel>
    <Button x:Name="tool_$($_.Id)" Tag="$($_.Id)" Grid.Column="2" Content="$($_.Btn)" Margin="0" Padding="16,7" VerticalAlignment="Center"/>
  </Grid>
</Border>
"@ }) -join ''

$featCards = ($Features | ForEach-Object { New-Card "f_$($_.Id)" $_.Icon $_.Title $_.Desc "feat_$($_.Id)" 'Switch' 'ACTIVADO' }) -join ''

function New-Nav($name, $icon, $text) {
    "<RadioButton x:Name=`"nav_$name`" Tag=`"$name`" GroupName=`"nav`" Style=`"{StaticResource Nav}`"><StackPanel Orientation=`"Horizontal`"><TextBlock Text=`"&#x$icon;`" Style=`"{StaticResource Icon}`" Width=`"22`" FontSize=`"16`"/><TextBlock Text=`"$text`" Margin=`"12,0,0,0`" VerticalAlignment=`"Center`"/></StackPanel></RadioButton>"
}
$navItems = (New-Nav 'Home' $I.Home 'Inicio') + (New-Nav 'Tweaks' $I.Tune 'Optimizar') + (New-Nav 'Prefs' $I.Toggle 'Preferencias') +
            (New-Nav 'Startup' $I.Rocket 'Arranque') + (New-Nav 'Apps' $I.Apps 'Programas') + (New-Nav 'Features' $I.Window 'Funciones') + (New-Nav 'Tools' $I.Repair 'Herramientas') +
            (New-Nav 'Hw' $I.Pc 'Mi equipo') + (New-Nav 'Log' $I.Log 'Actividad')

[xml]$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="$AppName" Width="1240" Height="820" MinWidth="980" MinHeight="640"
        WindowStartupLocation="CenterScreen" Background="#0B0A10" Foreground="#E9E6F2"
        FontFamily="Segoe UI Variable Text, Segoe UI" FontSize="13">
  <Window.Resources>
    <Style x:Key="Icon" TargetType="TextBlock">
      <Setter Property="FontFamily" Value="Segoe Fluent Icons, Segoe MDL2 Assets"/>
      <Setter Property="FontSize" Value="17"/>
      <Setter Property="Foreground" Value="#C084FC"/>
      <Setter Property="HorizontalAlignment" Value="Center"/>
      <Setter Property="VerticalAlignment" Value="Center"/>
    </Style>
    <Style x:Key="Bubble" TargetType="Border">
      <Setter Property="Width" Value="40"/>
      <Setter Property="Height" Value="40"/>
      <Setter Property="CornerRadius" Value="10"/>
      <Setter Property="Background" Value="#22183A"/>
    </Style>
    <Style x:Key="Card" TargetType="Border">
      <Setter Property="Background" Value="#15131D"/>
      <Setter Property="BorderBrush" Value="#262236"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="CornerRadius" Value="12"/>
      <Setter Property="Padding" Value="16,14"/>
      <Setter Property="Margin" Value="0,0,12,12"/>
      <Setter Property="Cursor" Value="Hand"/>
    </Style>
    <Style x:Key="CardTitle" TargetType="TextBlock">
      <Setter Property="FontSize" Value="14"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Foreground" Value="#F4F1FA"/>
    </Style>
    <Style x:Key="CardDesc" TargetType="TextBlock">
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="Foreground" Value="#9A95AD"/>
      <Setter Property="TextWrapping" Value="Wrap"/>
      <Setter Property="Margin" Value="0,3,0,0"/>
    </Style>
    <Style x:Key="Section" TargetType="TextBlock">
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="FontWeight" Value="Bold"/>
      <Setter Property="Foreground" Value="#8B84A3"/>
      <Setter Property="Margin" Value="2,8,0,10"/>
    </Style>
    <Style x:Key="PageTitle" TargetType="TextBlock">
      <Setter Property="FontSize" Value="26"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Foreground" Value="#F4F1FA"/>
      <Setter Property="FontFamily" Value="Segoe UI Variable Display, Segoe UI"/>
    </Style>
    <Style x:Key="PageSub" TargetType="TextBlock">
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="Foreground" Value="#9A95AD"/>
      <Setter Property="Margin" Value="0,4,0,18"/>
      <Setter Property="TextWrapping" Value="Wrap"/>
    </Style>

    <Style x:Key="Nav" TargetType="RadioButton">
      <Setter Property="Foreground" Value="#B7B1C9"/>
      <Setter Property="FontSize" Value="14"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Margin" Value="10,2"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RadioButton">
            <Grid>
              <Border x:Name="bg" Background="Transparent" CornerRadius="8" Padding="12,10">
                <ContentPresenter/>
              </Border>
              <Border x:Name="bar" Width="3" Height="18" CornerRadius="2" Background="#A855F7" HorizontalAlignment="Left" Visibility="Collapsed"/>
            </Grid>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="bg" Property="Background" Value="#17141F"/></Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="bg" Property="Background" Value="#1F1830"/>
                <Setter TargetName="bar" Property="Visibility" Value="Visible"/>
                <Setter Property="Foreground" Value="#FFFFFF"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style TargetType="Button">
      <Setter Property="Foreground" Value="#E9E6F2"/>
      <Setter Property="Background" Value="#1B1826"/>
      <Setter Property="BorderBrush" Value="#2E2942"/>
      <Setter Property="Padding" Value="18,9"/>
      <Setter Property="Margin" Value="0,0,10,0"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1" CornerRadius="9" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#A855F7"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.8"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Opacity" Value="0.4"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Primary" TargetType="Button" BasedOn="{StaticResource {x:Type Button}}">
      <Setter Property="Background">
        <Setter.Value>
          <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
            <GradientStop Color="#9333EA" Offset="0"/>
            <GradientStop Color="#C026D3" Offset="1"/>
          </LinearGradientBrush>
        </Setter.Value>
      </Setter>
      <Setter Property="BorderBrush" Value="#B15CF5"/>
      <Setter Property="Foreground" Value="White"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Padding" Value="28,10"/>
    </Style>
    <Style x:Key="ProfileBtn" TargetType="Button">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Margin" Value="0,0,12,0"/>
      <Setter Property="HorizontalContentAlignment" Value="Stretch"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Background="#15131D" BorderBrush="#262236" BorderThickness="1" CornerRadius="14" Padding="18">
              <ContentPresenter/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="b" Property="BorderBrush" Value="#A855F7"/>
                <Setter TargetName="b" Property="Background" Value="#1A1526"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="Round" TargetType="CheckBox">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <Border x:Name="c" Width="24" Height="24" CornerRadius="12" BorderThickness="2" BorderBrush="#4B4560" Background="Transparent">
              <Path x:Name="m" Data="M6,12 L10,16 L17.5,8" Stroke="White" StrokeThickness="2.2" Visibility="Collapsed" Margin="-2,-2,0,0"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="c" Property="BorderBrush" Value="#C084FC"/></Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="c" Property="Background" Value="#A855F7"/>
                <Setter TargetName="c" Property="BorderBrush" Value="#A855F7"/>
                <Setter TargetName="m" Property="Visibility" Value="Visible"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Switch" TargetType="CheckBox">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <Border x:Name="t" Width="44" Height="22" CornerRadius="11" Background="#2A2638" BorderBrush="#3A3550" BorderThickness="1">
              <Ellipse x:Name="k" Width="14" Height="14" Fill="#8B84A3" HorizontalAlignment="Left" Margin="4,0,0,0"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="t" Property="Background" Value="#A855F7"/>
                <Setter TargetName="t" Property="BorderBrush" Value="#A855F7"/>
                <Setter TargetName="k" Property="HorizontalAlignment" Value="Right"/>
                <Setter TargetName="k" Property="Margin" Value="0,0,4,0"/>
                <Setter TargetName="k" Property="Fill" Value="White"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style TargetType="ScrollBar">
      <Setter Property="Width" Value="6"/>
      <Setter Property="MinWidth" Value="6"/>
      <Setter Property="Margin" Value="4,0,0,0"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ScrollBar">
            <Track x:Name="PART_Track" IsDirectionReversed="True">
              <Track.Thumb>
                <Thumb>
                  <Thumb.Template>
                    <ControlTemplate TargetType="Thumb"><Border Background="#3A3550" CornerRadius="3"/></ControlTemplate>
                  </Thumb.Template>
                </Thumb>
              </Track.Thumb>
            </Track>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>

  <Grid>
    <Grid.ColumnDefinitions>
      <ColumnDefinition Width="230"/>
      <ColumnDefinition Width="*"/>
    </Grid.ColumnDefinitions>

    <!-- ===== Menu lateral ===== -->
    <Border Grid.Column="0" Background="#0F0E15" BorderBrush="#1C1928" BorderThickness="0,0,1,0">
      <DockPanel>
        <StackPanel DockPanel.Dock="Top" Orientation="Horizontal" Margin="22,26,0,28">
          <Border Width="40" Height="40" CornerRadius="11">
            <Border.Background>
              <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
                <GradientStop Color="#7C3AED" Offset="0"/>
                <GradientStop Color="#D946EF" Offset="1"/>
              </LinearGradientBrush>
            </Border.Background>
            <TextBlock Text="PK" Foreground="White" FontWeight="Black" FontSize="16" HorizontalAlignment="Center" VerticalAlignment="Center"/>
          </Border>
          <StackPanel Margin="12,0,0,0" VerticalAlignment="Center">
            <TextBlock Text="$AppName" FontSize="18" FontWeight="Bold" Foreground="#F4F1FA" FontFamily="Segoe UI Variable Display, Segoe UI"/>
            <TextBlock Text="Windows, sin ponzo&#241;a" FontSize="11" Foreground="#8B84A3"/>
          </StackPanel>
        </StackPanel>
        <StackPanel DockPanel.Dock="Bottom" Margin="24,0,0,20">
          <TextBlock Text="v$AppVersion  &#183;  github.com/Jperezr24" FontSize="11" Foreground="#5E5874"/>
        </StackPanel>
        <StackPanel>
          $navItems
        </StackPanel>
      </DockPanel>
    </Border>

    <!-- ===== Contenido ===== -->
    <Grid Grid.Column="1">
      <Grid.RowDefinitions>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="*"/>
        <RowDefinition Height="Auto"/>
      </Grid.RowDefinitions>

      <!-- Buscador -->
      <Border Grid.Row="0" Margin="32,22,32,0" HorizontalAlignment="Right" Width="320" Background="#15131D" BorderBrush="#262236" BorderThickness="1" CornerRadius="10">
        <Grid>
          <TextBlock Text="&#x$($I.Search);" Style="{StaticResource Icon}" FontSize="13" Foreground="#6E6787" HorizontalAlignment="Left" Margin="12,0,0,0"/>
          <TextBlock x:Name="searchHint" Text="Buscar ajuste o programa..." Foreground="#6E6787" VerticalAlignment="Center" Margin="36,0,0,0" IsHitTestVisible="False"/>
          <TextBox x:Name="txtSearch" Background="Transparent" Foreground="#E9E6F2" BorderThickness="0" CaretBrush="#C084FC" VerticalContentAlignment="Center" Padding="32,8,8,8"/>
        </Grid>
      </Border>

      <!-- ===== Paginas ===== -->
      <Grid Grid.Row="1" Margin="32,0,20,0">

        <!-- INICIO -->
        <ScrollViewer x:Name="page_Home" VerticalScrollBarVisibility="Auto">
          <StackPanel Margin="0,0,12,20">
            <Border x:Name="updBanner" Visibility="Collapsed" Background="#1F1830" BorderBrush="#7E3FD0" BorderThickness="1" CornerRadius="12" Padding="16,12" Margin="0,0,12,18">
              <DockPanel>
                <Button x:Name="btnUpdate" DockPanel.Dock="Right" Content="Ver en GitHub" Margin="0" Padding="16,7"/>
                <StackPanel VerticalAlignment="Center">
                  <TextBlock x:Name="updTitle" Text="" Foreground="#F4F1FA" FontWeight="SemiBold" FontSize="14"/>
                  <TextBlock Text="Con el comando irm siempre se usa la &#250;ltima versi&#243;n. Si usas el archivo descargado, b&#225;jalo de nuevo." Style="{StaticResource CardDesc}"/>
                </StackPanel>
              </DockPanel>
            </Border>
            <TextBlock Text="Hola &#x1F44B;" Style="{StaticResource PageTitle}"/>
            <TextBlock Text="Elige un perfil para empezar. Marca los ajustes adecuados y podr&#225;s revisarlos antes de aplicar." Style="{StaticResource PageSub}"/>
            <UniformGrid Columns="4" Margin="0,0,0,26">
              $profileCards
            </UniformGrid>
            <TextBlock Text="ESTADO DE TU PC" Style="{StaticResource Section}"/>
            <UniformGrid Columns="4">
              <Border Style="{StaticResource Card}"><StackPanel><StackPanel Orientation="Horizontal"><Ellipse x:Name="sdot_Ram" Width="8" Height="8" Fill="#4B4560" Margin="0,0,7,0"/><TextBlock Text="Memoria RAM" Foreground="#9A95AD" FontSize="12"/></StackPanel><TextBlock x:Name="sval_Ram" Text="..." FontSize="18" FontWeight="SemiBold" Margin="0,6,0,0" Foreground="#F4F1FA"/></StackPanel></Border>
              <Border Style="{StaticResource Card}"><StackPanel><StackPanel Orientation="Horizontal"><Ellipse x:Name="sdot_Hz" Width="8" Height="8" Fill="#4B4560" Margin="0,0,7,0"/><TextBlock Text="Monitor" Foreground="#9A95AD" FontSize="12"/></StackPanel><TextBlock x:Name="sval_Hz" Text="..." FontSize="18" FontWeight="SemiBold" Margin="0,6,0,0" Foreground="#F4F1FA"/></StackPanel></Border>
              <Border Style="{StaticResource Card}"><StackPanel><StackPanel Orientation="Horizontal"><Ellipse x:Name="sdot_Restore" Width="8" Height="8" Fill="#4B4560" Margin="0,0,7,0"/><TextBlock Text="Restauraci&#243;n" Foreground="#9A95AD" FontSize="12"/></StackPanel><TextBlock x:Name="sval_Restore" Text="..." FontSize="18" FontWeight="SemiBold" Margin="0,6,0,0" Foreground="#F4F1FA"/></StackPanel></Border>
              <Border Style="{StaticResource Card}"><StackPanel><StackPanel Orientation="Horizontal"><Ellipse x:Name="sdot_Startup" Width="8" Height="8" Fill="#4B4560" Margin="0,0,7,0"/><TextBlock Text="Arranque" Foreground="#9A95AD" FontSize="12"/></StackPanel><TextBlock x:Name="sval_Startup" Text="..." FontSize="18" FontWeight="SemiBold" Margin="0,6,0,0" Foreground="#F4F1FA"/></StackPanel></Border>
            </UniformGrid>
            <TextBlock x:Name="homeHint" Text="" Style="{StaticResource CardDesc}" Margin="2,4,0,0"/>
          </StackPanel>
        </ScrollViewer>

        <!-- OPTIMIZAR -->
        <Grid x:Name="page_Tweaks" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <StackPanel>
            <TextBlock Text="Optimizar" Style="{StaticResource PageTitle}"/>
            <TextBlock Text="Marca lo que quieras y pulsa Aplicar. Antes de cambiar nada ver&#225;s un resumen. Los que ya tienes salen como APLICADO." Style="{StaticResource PageSub}" Margin="0,4,0,6"/>
            <TextBlock x:Name="appliedSummary" Text="" Foreground="#34D399" FontSize="12" Margin="0,0,0,14"/>
          </StackPanel>
          <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto">
            <StackPanel Margin="0,0,0,10">
              <TextBlock Text="ESENCIALES" Style="{StaticResource Section}"/>
              <UniformGrid Columns="2">$essCards</UniformGrid>
              <TextBlock Text="AVANZADOS  &#183;  CON CUIDADO" Style="{StaticResource Section}" Foreground="#F59E0B" Margin="2,14,0,10"/>
              <UniformGrid Columns="2">$advCards</UniformGrid>
            </StackPanel>
          </ScrollViewer>
        </Grid>

        <!-- PREFERENCIAS -->
        <Grid x:Name="page_Prefs" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <StackPanel>
            <TextBlock Text="Preferencias" Style="{StaticResource PageTitle}"/>
            <TextBlock Text="Muestran c&#243;mo est&#225; tu Windows ahora mismo y se aplican al instante al pulsarlas." Style="{StaticResource PageSub}"/>
          </StackPanel>
          <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto">
            <StackPanel>
              <UniformGrid Columns="2" VerticalAlignment="Top" Margin="0,0,0,10">$prefCards</UniformGrid>
              <TextBlock Text="PARA PROGRAMAR" Style="{StaticResource Section}" Margin="2,14,0,10"/>
              <UniformGrid Columns="2" VerticalAlignment="Top" Margin="0,0,0,10">$devCards</UniformGrid>
            </StackPanel>
          </ScrollViewer>
        </Grid>

        <!-- ARRANQUE -->
        <Grid x:Name="page_Startup" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <StackPanel>
            <TextBlock Text="Arranque" Style="{StaticResource PageTitle}"/>
            <TextBlock Text="Programas que se abren solos al encender el PC. Apagarlos no los desinstala: solo dejan de arrancar solos. Se aplica al momento." Style="{StaticResource PageSub}"/>
          </StackPanel>
          <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto">
            <UniformGrid x:Name="startupGrid" Columns="2" VerticalAlignment="Top" Margin="0,0,0,10"/>
          </ScrollViewer>
        </Grid>

        <!-- FUNCIONES DE WINDOWS -->
        <Grid x:Name="page_Features" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <StackPanel>
            <TextBlock Text="Funciones de Windows" Style="{StaticResource PageTitle}"/>
            <TextBlock Text="Componentes opcionales que trae Windows. Activar o desactivar uno necesita reiniciar el PC." Style="{StaticResource PageSub}" Margin="0,4,0,6"/>
            <TextBlock x:Name="featSummary" Text="Comprobando el estado..." Foreground="#34D399" FontSize="12" Margin="0,0,0,14"/>
          </StackPanel>
          <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto">
            <UniformGrid Columns="2" VerticalAlignment="Top" Margin="0,0,0,10">$featCards</UniformGrid>
          </ScrollViewer>
        </Grid>

        <!-- HERRAMIENTAS -->
        <Grid x:Name="page_Tools" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <StackPanel>
            <TextBlock Text="Herramientas" Style="{StaticResource PageTitle}"/>
            <TextBlock Text="Acciones de un clic para arreglar y mantener Windows." Style="{StaticResource PageSub}"/>
          </StackPanel>
          <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto">
            <UniformGrid Columns="2" VerticalAlignment="Top" Margin="0,0,0,10">$toolCards</UniformGrid>
          </ScrollViewer>
        </Grid>

        <!-- PROGRAMAS -->
        <Grid x:Name="page_Apps" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <StackPanel>
            <TextBlock Text="Programas" Style="{StaticResource PageTitle}"/>
            <TextBlock Text="Se instalan con winget, el instalador oficial de Microsoft, desde la fuente oficial de cada programa. Sin publicidad ni extras." Style="{StaticResource PageSub}" Margin="0,4,0,6"/>
            <TextBlock x:Name="appsSummary" Text="Comprobando qu&#233; programas tienes instalados..." Foreground="#34D399" FontSize="12" Margin="0,0,0,14"/>
          </StackPanel>
          <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto">
            <StackPanel Margin="0,0,0,10">$appSections</StackPanel>
          </ScrollViewer>
        </Grid>

        <!-- MI EQUIPO -->
        <Grid x:Name="page_Hw" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <StackPanel>
            <TextBlock Text="Mi equipo" Style="{StaticResource PageTitle}"/>
            <TextBlock Text="Diagn&#243;stico r&#225;pido. Verde: bien. Naranja: se puede mejorar a mano. Esta p&#225;gina no cambia nada." Style="{StaticResource PageSub}"/>
          </StackPanel>
          <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto">
            <UniformGrid Columns="2" VerticalAlignment="Top" Margin="0,0,0,10">$hwCards</UniformGrid>
          </ScrollViewer>
        </Grid>

        <!-- ACTIVIDAD -->
        <Grid x:Name="page_Log" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <StackPanel>
            <TextBlock Text="Actividad" Style="{StaticResource PageTitle}"/>
            <TextBlock x:Name="logPath" Text="" Style="{StaticResource PageSub}"/>
          </StackPanel>
          <Border Grid.Row="1" Background="#0F0E15" BorderBrush="#262236" BorderThickness="1" CornerRadius="12" Padding="12" Margin="0,0,12,12">
            <TextBox x:Name="txtLog" IsReadOnly="True" Background="Transparent" Foreground="#D8B4FE" BorderThickness="0"
                     FontFamily="Cascadia Mono, Consolas" FontSize="12" VerticalScrollBarVisibility="Auto" TextWrapping="Wrap"/>
          </Border>
        </Grid>
      </Grid>

      <!-- ===== Barra inferior ===== -->
      <Border Grid.Row="2" Background="#0F0E15" BorderBrush="#1C1928" BorderThickness="0,1,0,0" Padding="32,14">
        <DockPanel LastChildFill="True">
          <StackPanel x:Name="bar_Tweaks" DockPanel.Dock="Right" Orientation="Horizontal" Visibility="Collapsed">
            <Button x:Name="btnSelRec" Content="Recomendado"/>
            <Button x:Name="btnSelNone" Content="Ninguno"/>
            <Button x:Name="btnUndo" Content="Deshacer marcados"/>
            <Button x:Name="btnApply" Content="Aplicar" Style="{StaticResource Primary}" Margin="0"/>
          </StackPanel>
          <StackPanel x:Name="bar_Prefs" DockPanel.Dock="Right" Orientation="Horizontal" Visibility="Collapsed">
            <Button x:Name="btnExplorer" Content="Reiniciar Explorador" Margin="0"/>
          </StackPanel>
          <StackPanel x:Name="bar_Apps" DockPanel.Dock="Right" Orientation="Horizontal" Visibility="Collapsed">
            <Button x:Name="btnUpgrade" Content="Actualizar todo"/>
            <Button x:Name="btnInstall" Content="Instalar marcados" Style="{StaticResource Primary}" Margin="0"/>
          </StackPanel>
          <StackPanel x:Name="bar_Startup" DockPanel.Dock="Right" Orientation="Horizontal" Visibility="Collapsed">
            <Button x:Name="btnTaskMgr" Content="Abrir Administrador de tareas"/>
            <Button x:Name="btnStartupRefresh" Content="Actualizar lista" Margin="0"/>
          </StackPanel>
          <StackPanel x:Name="bar_Hw" DockPanel.Dock="Right" Orientation="Horizontal" Visibility="Collapsed">
            <Button x:Name="btnHwRefresh" Content="Volver a revisar" Margin="0"/>
          </StackPanel>
          <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
            <Ellipse Width="7" Height="7" Fill="#A855F7" Margin="0,0,10,0"/>
            <StackPanel VerticalAlignment="Center">
              <TextBlock x:Name="txtStatus" Text="Listo" Foreground="#8B84A3" FontSize="12" TextTrimming="CharacterEllipsis" MaxWidth="520"/>
              <Grid x:Name="progBox" Visibility="Collapsed" Margin="0,6,0,0" Width="300" HorizontalAlignment="Left">
                <Border Height="4" CornerRadius="2" Background="#262236"/>
                <Border x:Name="progFill" Height="4" CornerRadius="2" HorizontalAlignment="Left" Width="0">
                  <Border.Background>
                    <LinearGradientBrush StartPoint="0,0" EndPoint="1,0">
                      <GradientStop Color="#9333EA" Offset="0"/>
                      <GradientStop Color="#D946EF" Offset="1"/>
                    </LinearGradientBrush>
                  </Border.Background>
                </Border>
              </Grid>
            </StackPanel>
          </StackPanel>
        </DockPanel>
      </Border>
    </Grid>
  </Grid>
</Window>
"@

$reader = New-Object System.Xml.XmlNodeReader $xaml
$sync.Window = [Windows.Markup.XamlReader]::Load($reader)
$W = $sync.Window
$sync.Log    = $W.FindName('txtLog')
$sync.Status = $W.FindName('txtStatus')
$W.FindName('logPath').Text = "Todo lo que hace $AppName queda guardado en: $logFile"

# ---------- Tarjetas: resaltar al marcar y clic en toda la tarjeta ----------
function Set-CardState($chk) {
    $card = $sync.Window.FindName("card_$($chk.Tag)")
    if ($card) { $card.BorderBrush = if ($chk.IsChecked) { Get-Brush '#7E3FD0' } else { Get-Brush '#262236' } }
}
function Add-CardBehavior($chk, [switch]$IsPref) {
    $chk.Add_Checked({ Set-CardState $this })
    $chk.Add_Unchecked({ Set-CardState $this })
    $card = $sync.Window.FindName("card_$($chk.Tag)")
    if ($IsPref) {
        $card.Add_MouseLeftButtonUp({
            $c = $sync.Window.FindName("pref_$($this.Tag.Substring(2))")
            $c.IsChecked = -not $c.IsChecked
            Invoke-Pref $c
        })
    } else {
        $card.Add_MouseLeftButtonUp({
            $c = $sync.Prefix[$this.Tag]
            $c.IsChecked = -not $c.IsChecked
        })
    }
}
$sync.Prefix = @{}

$sync.Checks = @{}
foreach ($t in $Tweaks) {
    $c = $W.FindName("chk_$($t.Id)")
    $sync.Checks[$t.Id] = $c
    $sync.Prefix["t_$($t.Id)"] = $c
    Add-CardBehavior $c
    [void]$sync.Search.Add(@{ El = $W.FindName("card_t_$($t.Id)"); Text = "$($t.Name) $([System.Net.WebUtility]::HtmlDecode($t.Title)) $([System.Net.WebUtility]::HtmlDecode($t.Desc))".ToLower() })
}

function Invoke-Pref($c) {
    $entry = $sync.Prefs[$c.Tag]
    $on = [bool]$c.IsChecked
    try {
        & $entry.Def.Set $on
        $estado = if ($on) { 'ACTIVADO' } else { 'DESACTIVADO' }
        Write-Log ">> $([System.Net.WebUtility]::HtmlDecode($entry.Def.Title)): $estado"
        if ($entry.Def.Explorer) { Write-Log "   (se ve tras 'Reiniciar Explorador' o al reiniciar el PC)" }
    } catch { Write-Log "   [!!] Error: $($_.Exception.Message)" }
}
$sync.Prefs = @{}
foreach ($p in $Prefs) {
    $c = $W.FindName("pref_$($p.Id)")
    $sync.Prefs["p_$($p.Id)"] = @{ Def = $p; Ctl = $c }
    try { $c.IsChecked = [bool](& $p.Get) } catch { $c.IsChecked = $false }
    Set-CardState $c
    Add-CardBehavior $c -IsPref
    $c.Add_Click({ Invoke-Pref $this })
    [void]$sync.Search.Add(@{ El = $W.FindName("card_p_$($p.Id)"); Text = "$([System.Net.WebUtility]::HtmlDecode($p.Title)) $([System.Net.WebUtility]::HtmlDecode($p.Desc))".ToLower() })
}

$sync.AppChecks = @{}
foreach ($a in $Apps) {
    $c = $W.FindName("app_$($a.Key.Substring(2))")
    $sync.AppChecks[$a.Key] = $c
    $sync.Prefix[$a.Key] = $c
    Add-CardBehavior $c
    [void]$sync.Search.Add(@{ El = $W.FindName("card_$($a.Key)"); Text = "$($a.Name) $($a.Cat) $($a.Id)".ToLower() })
}

# ---------- Navegacion ----------
$sync.PageNames = 'Home','Tweaks','Prefs','Startup','Apps','Features','Tools','Hw','Log'
function Set-Page($name) {
    foreach ($p in $sync.PageNames) {
        $sync.Window.FindName("page_$p").Visibility = if ($p -eq $name) { 'Visible' } else { 'Collapsed' }
        $bar = $sync.Window.FindName("bar_$p")
        if ($bar) { $bar.Visibility = if ($p -eq $name) { 'Visible' } else { 'Collapsed' } }
    }
    $sync.Window.FindName("nav_$name").IsChecked = $true
    if ($name -eq 'Hw' -and -not $sync.HwLoaded) { Update-Hardware }
    if ($name -eq 'Startup' -and -not $sync.StartupLoaded) { Update-Startup }
    if ($name -eq 'Apps' -and -not $sync.IconsLoaded) { Show-AppIcons }
    if ($name -eq 'Apps' -and -not $sync.AppsLoaded -and -not $sync.JobRunning) { Update-AppState }
    if ($name -eq 'Features' -and -not $sync.FeatLoaded -and -not $sync.JobRunning) { Update-FeatState }
}

# ---------- Logos de los programas ----------
# Se cargan al abrir Programas por primera vez. Si un logo no carga (sin internet, o no existe),
# se ve el icono de su categoria. La descarga es asincrona: la ventana no se para.
$sync.IconGlyph = @{}
function Show-AppIcons {
    $sync.IconsLoaded = $true
    $localDir = if ($LocalScript) { Join-Path (Split-Path $LocalScript -Parent) 'icons' } else { $null }
    foreach ($a in $Apps) {
        $img   = $sync.Window.FindName("img_$($a.Key)")
        $glyph = $sync.Window.FindName("glyph_$($a.Key)")
        if (-not $img) { continue }
        $file  = Get-IconName $a.Id
        $local = if ($localDir) { Join-Path $localDir $file } else { $null }
        try {
            $bmp = New-Object System.Windows.Media.Imaging.BitmapImage
            $bmp.BeginInit()
            if ($local -and (Test-Path $local)) { $bmp.UriSource = [uri]$local; $bmp.CacheOption = 'OnLoad' }
            else { $bmp.UriSource = [uri]($IconBase + [uri]::EscapeDataString($file)) }
            $bmp.DecodePixelWidth = 64
            $bmp.EndInit()
            $sync.IconGlyph[$bmp] = $glyph
            $bmp.Add_DownloadFailed({ $g = $sync.IconGlyph[$this]; if ($g) { $g.Visibility = 'Visible' } })
            $bmp.Add_DecodeFailed({ $g = $sync.IconGlyph[$this]; if ($g) { $g.Visibility = 'Visible' } })
            $img.Source = $bmp
        } catch { $glyph.Visibility = 'Visible' }
    }
}

# ---------- Arranque ----------
$sync.StartupSearch = New-Object System.Collections.ArrayList
function Invoke-StartupToggle($chk) {
    $en = $sync.Startup[[int]$chk.Tag]
    $on = [bool]$chk.IsChecked
    Set-StartupEntry $en $on
    $on = [bool]$en.Enabled; $chk.IsChecked = $on
    $estado = if ($on) { 'ACTIVADO' } else { 'DESACTIVADO' }
    Write-Log ">> Arranque de '$($en.Name)': $estado"
    $chk.Parent.Parent.BorderBrush = if ($on) { Get-Brush '#7E3FD0' } else { Get-Brush '#262236' }
}
function Update-Startup {
    $grid = $sync.Window.FindName('startupGrid')
    $grid.Children.Clear()
    $sync.StartupSearch.Clear()
    $sync.Startup = @(Get-StartupEntries)
    $ns = 'xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"'
    for ($n = 0; $n -lt $sync.Startup.Count; $n++) {
        $e = $sync.Startup[$n]
        $hint = ($StartupHints | Where-Object { $e.Name -match $_.Rx -or $e.Cmd -match $_.Rx } | Select-Object -First 1).Hint
        $exe = if ($e.Cmd -match '"([^"]+)"') { $Matches[1] } else { ($e.Cmd -split ' ')[0] }
        if (-not $hint) {
            $hint = switch ($e.Kind) {
                'Task'  { 'Tarea programada &#183; ' + [System.Security.SecurityElement]::Escape($exe) }
                'Store' { 'App de la Microsoft Store' }
                default { [System.Security.SecurityElement]::Escape($exe) }
            }
        }
        $title = [System.Security.SecurityElement]::Escape($e.Name)
        $x = "<Border $ns Style=`"{DynamicResource Card}`"><Grid><Grid.ColumnDefinitions><ColumnDefinition Width=`"Auto`"/><ColumnDefinition Width=`"*`"/><ColumnDefinition Width=`"Auto`"/></Grid.ColumnDefinitions>" +
             "<Border Style=`"{DynamicResource Bubble}`"><TextBlock Text=`"&#x$($I.Rocket);`" Style=`"{DynamicResource Icon}`"/></Border>" +
             "<StackPanel Grid.Column=`"1`" Margin=`"14,0,12,0`" VerticalAlignment=`"Center`"><TextBlock Text=`"$title`" Style=`"{DynamicResource CardTitle}`" TextTrimming=`"CharacterEllipsis`"/><TextBlock Text=`"$hint`" Style=`"{DynamicResource CardDesc}`"/></StackPanel>" +
             "<CheckBox Grid.Column=`"2`" Tag=`"$n`" Style=`"{DynamicResource Switch}`" VerticalAlignment=`"Center`"/></Grid></Border>"
        $card = [Windows.Markup.XamlReader]::Parse($x)
        $chk = $card.Child.Children[2]
        $chk.IsChecked = $e.Enabled
        $card.BorderBrush = if ($e.Enabled) { Get-Brush '#7E3FD0' } else { Get-Brush '#262236' }
        $chk.Add_Click({ Invoke-StartupToggle $this })
        $card.Add_MouseLeftButtonUp({ $c = $this.Child.Children[2]; $c.IsChecked = -not $c.IsChecked; Invoke-StartupToggle $c })
        [void]$grid.Children.Add($card)
        [void]$sync.StartupSearch.Add(@{ El = $card; Text = "$($e.Name) $($e.Cmd) arranque inicio".ToLower() })
    }
    $act = @($sync.Startup | Where-Object Enabled).Count
    $sync.Status.Text = "$act de $($sync.Startup.Count) programas arrancan con Windows"
    $sync.StartupLoaded = $true
}
foreach ($p in $sync.PageNames) { $W.FindName("nav_$p").Add_Checked({ Set-Page $this.Tag }) }

# ---------- Diagnostico ----------
function Set-Dot($el, $state) {
    $el.Fill = switch ($state) { 'ok' { Get-Brush $Pal.Ok } 'warn' { Get-Brush $Pal.Warn } default { Get-Brush $Pal.Info } }
}
function Update-Hardware {
    $sync.Status.Text = 'Revisando el equipo...'; Update-UI
    $h = Get-HwInfo
    $sync.Hw = $h
    foreach ($k in $h.Keys) {
        $val  = [System.Net.WebUtility]::HtmlDecode("$($h[$k].Val)")
        $hint = [System.Net.WebUtility]::HtmlDecode("$($h[$k].Hint)")
        $v = $sync.Window.FindName("hwval_$k"); if ($v) { $v.Text = $val }
        $t = $sync.Window.FindName("hwhint_$k"); if ($t) { $t.Text = $hint }
        $d = $sync.Window.FindName("hwdot_$k"); if ($d) { Set-Dot $d $h[$k].State }
        $sv = $sync.Window.FindName("sval_$k"); if ($sv) { $sv.Text = $val }
        $sd = $sync.Window.FindName("sdot_$k"); if ($sd) { Set-Dot $sd $h[$k].State }
    }
    $warns = @($h.Keys | Where-Object { $h[$_].State -eq 'warn' })
    $sync.Window.FindName('homeHint').Text = switch ($warns.Count) {
        0       { 'Todo en orden.' }
        1       { "Hay 1 cosa que se puede mejorar: mira 'Mi equipo'." }
        default { "Hay $_ cosas que se pueden mejorar: mira 'Mi equipo'." }
    }
    $sync.HwLoaded = $true
    $sync.Status.Text = 'Listo'
}

# ---------- Buscador ----------
$W.FindName('txtSearch').Add_TextChanged({
    $q = $this.Text.Trim().ToLower()
    $sync.Window.FindName('searchHint').Visibility = if ($q) { 'Collapsed' } else { 'Visible' }
    foreach ($s in @($sync.Search) + @($sync.StartupSearch)) { $s.El.Visibility = if (-not $q -or $s.Text.Contains($q)) { 'Visible' } else { 'Collapsed' } }
    if ($q -and $sync.Window.FindName('page_Home').Visibility -eq 'Visible') { Set-Page 'Tweaks' }
})

# ---------- Estado "Aplicado" ----------
function Update-Applied {
    $map = Get-AppliedMap
    $done = 0; $testable = 0
    foreach ($t in $Tweaks) {
        if ($TweakTests[$t.Id]) { $testable++ }
        $applied = [bool]$map[$t.Id]
        if ($applied) { $done++ }
        $sync.Applied[$t.Id] = $applied
        $b = $sync.Window.FindName("badge_t_$($t.Id)")
        if ($b) { $b.Visibility = if ($applied) { 'Visible' } else { 'Collapsed' } }
    }
    $sync.Window.FindName('appliedSummary').Text = "$done de $testable ajustes comprobables ya est" + [char]0xE1 + "n aplicados en este PC."
}
# Marca solo los ajustes pendientes de una lista (y el punto de restauracion si hay alguno)
function Select-Pending {
    param([string[]]$ids)
    $pending = @($ids | Where-Object { $_ -ne 'RestorePoint' -and -not $sync.Applied[$_] })
    foreach ($t in $Tweaks) { $sync.Checks[$t.Id].IsChecked = ($pending -contains $t.Id) }
    if ($pending.Count) { $sync.Checks['RestorePoint'].IsChecked = $true }
    return $pending.Count
}

# ---------- Perfiles ----------
foreach ($pr in $Profiles) {
    $W.FindName("prof_$($pr.Id)").Add_Click({
        $prof = $Profiles | Where-Object Id -eq $this.Tag
        $cnt = Select-Pending $prof.Ids
        if ($cnt) { Write-Log "Perfil '$($prof.Title)': $cnt ajustes pendientes marcados. Revisa y pulsa Aplicar." }
        else { Write-Log "Perfil '$($prof.Title)': ya tienes todo aplicado." }
        Set-Page 'Tweaks'
    })
}

# ---------- Bloqueo mientras trabaja ----------
$sync.Buttons = @(@('btnApply','btnUndo','btnSelRec','btnSelNone','btnExplorer','btnInstall','btnUpgrade','btnHwRefresh','btnStartupRefresh') | ForEach-Object { $W.FindName($_) }) +
                @($Tools | ForEach-Object { $W.FindName("tool_$($_.Id)") })
function Set-Busy {
    param([bool]$busy)
    foreach ($b in $sync.Buttons) { if ($b) { $b.IsEnabled = -not $busy } }
    $sync.Window.Cursor = if ($busy) { [System.Windows.Input.Cursors]::AppStarting } else { $null }
}

# ---------- Trabajo en segundo plano ----------
# Las tareas largas se ejecutan en otro hilo (runspace) para que la ventana no se congele.
# Ese hilo recibe el texto de las funciones y del codigo de cada paso, nunca objetos de este hilo.
$WorkerFns = 'Write-Log','Set-Reg','Remove-Reg','Get-Reg','Test-Laptop','New-RestorePoint','Remove-Apps','Read-RegBackup','Write-RegBackup','Save-RegBackup','Restore-RegBackup'
$sync.Prelude = "Add-Type -AssemblyName PresentationFramework`nfunction Update-UI {}`n" +
    (($WorkerFns | ForEach-Object { "function $_ {`n" + (Get-Item "function:$_").ScriptBlock.ToString() + "`n}" }) -join "`n")

function Start-Work {
    param([string]$Title, [object[]]$Items, [scriptblock]$OnDone)
    if ($sync.JobRunning) { [System.Windows.MessageBox]::Show('Espera a que termine la tarea actual.', $AppName) | Out-Null; return }
    $sync.JobTotal = @($Items).Count; $sync.JobCount = 0; $sync.JobFinished = $false; $sync.JobRunning = $true
    $sync.RestoreOk = $true; $sync.OnDone = $OnDone
    Write-Log "=== $Title ($(Get-Date -Format 'dd/MM/yyyy HH:mm')) ==="
    Set-Busy $true
    $sync.Window.FindName('progFill').Width = 0
    $sync.Window.FindName('progBox').Visibility = 'Visible'
    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
    foreach ($v in 'sync','logFile','AppName','CDM','ADV','AdsKeys','DrsDir','BackupDir','RegBackupFile') { $rs.SessionStateProxy.SetVariable($v, (Get-Variable $v -ValueOnly)) }
    $rs.SessionStateProxy.SetVariable('WorkItems', @($Items | ForEach-Object { @{ Name = "$($_.Name)"; Code = "$($_.Code)" } }))
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    [void]$ps.AddScript($sync.Prelude + @'

foreach ($wi in $WorkItems) {
    Write-Log ">> $($wi.Name)"
    try { & ([scriptblock]::Create($wi.Code)) | Out-Null } catch { Write-Log "   [!!] Error: $($_.Exception.Message)" }
    $sync.JobCount++
    if (-not $sync.RestoreOk) { Write-Log "Cancelado: no se pudo crear el punto de restauracion."; break }
}
$sync.JobFinished = $true
'@)
    $sync.Job = @{ PS = $ps; RS = $rs; Handle = $ps.BeginInvoke() }
}

# El temporizador vuelca el registro en pantalla, mueve la barra de progreso y cierra la tarea al acabar
function Invoke-Tick {
    $m = $null; $sb = New-Object System.Text.StringBuilder; $last = ''
    while ($sync.Queue.TryDequeue([ref]$m)) { [void]$sb.AppendLine($m); if ("$m".Trim()) { $last = "$m".Trim() } }
    if ($sb.Length) { $sync.Log.AppendText($sb.ToString()); $sync.Log.ScrollToEnd(); if ($last) { $sync.Status.Text = $last } }
    if ($sync.UpdTask -and $sync.UpdTask.IsCompleted) {
        $task = $sync.UpdTask; $sync.UpdTask = $null
        if (-not $task.IsFaulted -and -not $task.IsCanceled) {
            $remote = [regex]::Match($task.Result, "AppVersion\s*=\s*'([\d\.]+)'").Groups[1].Value
            try {
                if ($remote -and ([version]$remote -gt [version]$AppVersion)) {
                    $sync.Window.FindName('updTitle').Text = "Hay una versi" + [char]0xF3 + "n nueva de ${AppName}: $remote (tienes la $AppVersion)"
                    $sync.Window.FindName('updBanner').Visibility = 'Visible'
                    Write-Log "Hay una version nueva de $AppName disponible: $remote"
                }
            } catch {}
        }
    }
    if ($sync.JobRunning) {
        $pct = if ($sync.JobTotal) { [math]::Min([double]1.0, [double]$sync.JobCount / [double]$sync.JobTotal) } else { 0.0 }
        $sync.Window.FindName('progFill').Width = 300 * $pct
        if ($sync.JobFinished -or $sync.Job.Handle.IsCompleted) {
            try { $sync.Job.PS.EndInvoke($sync.Job.Handle) | Out-Null } catch { Write-Log "   [!!] $($_.Exception.Message)" }
            foreach ($er in $sync.Job.PS.Streams.Error) { Write-Log "   [!!] $er" }
            $sync.Job.PS.Dispose(); $sync.Job.RS.Dispose()
            $sync.JobRunning = $false
            $sync.Window.FindName('progBox').Visibility = 'Collapsed'
            Set-Busy $false
            if ($sync.OnDone) { $cb = $sync.OnDone; $sync.OnDone = $null; & $cb }
        }
    }
}
$sync.Timer = New-Object System.Windows.Threading.DispatcherTimer
$sync.Timer.Interval = [TimeSpan]::FromMilliseconds(120)
$sync.Timer.Add_Tick({ Invoke-Tick })

# ---------- Ventana de resumen ----------
function Show-Summary {
    param([string]$Heading, [object[]]$Rows, [string]$Note, [string]$NoteColor = '#9A95AD', [string]$OkText = 'Aplicar')
    $rowsXaml = ($Rows | ForEach-Object {
        $chips = ''
        if ($_.Reboot)  { $chips += '<Border Background="#3A2A0E" CornerRadius="5" Padding="6,1" Margin="8,0,0,0" VerticalAlignment="Center"><TextBlock Text="REINICIO" Foreground="#F59E0B" FontSize="10" FontWeight="Bold"/></Border>' }
        if ($_.Applied) { $chips += '<Border Background="#12352A" CornerRadius="5" Padding="6,1" Margin="8,0,0,0" VerticalAlignment="Center"><TextBlock Text="YA APLICADO" Foreground="#34D399" FontSize="10" FontWeight="Bold"/></Border>' }
        "<StackPanel Margin=`"0,0,0,12`"><StackPanel Orientation=`"Horizontal`"><TextBlock Text=`"&#x2022;  $($_.Title)`" Foreground=`"#F4F1FA`" FontWeight=`"SemiBold`" FontSize=`"13`"/>$chips</StackPanel><TextBlock Text=`"$($_.Desc)`" Foreground=`"#9A95AD`" FontSize=`"12`" TextWrapping=`"Wrap`" Margin=`"14,2,0,0`"/></StackPanel>"
    }) -join ''
    [xml]$dx = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="$AppName" Width="600" SizeToContent="Height" WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        ResizeMode="NoResize" WindowStartupLocation="CenterOwner" ShowInTaskbar="False" FontFamily="Segoe UI Variable Text, Segoe UI">
  <Border Background="#15131D" BorderBrush="#3A2D5C" BorderThickness="1" CornerRadius="16" Padding="26,22">
    <DockPanel>
      <TextBlock DockPanel.Dock="Top" Text="$Heading" FontSize="20" FontWeight="SemiBold" Foreground="#F4F1FA" Margin="0,0,0,16"/>
      <StackPanel DockPanel.Dock="Bottom">
        <TextBlock Text="$Note" Foreground="$NoteColor" FontSize="12" TextWrapping="Wrap" Margin="0,6,0,18"/>
        <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
          <Button x:Name="dlgCancel" Content="Cancelar" IsCancel="True"/>
          <Button x:Name="dlgOk" Content="$OkText" Style="{DynamicResource Primary}" Margin="0" IsDefault="True"/>
        </StackPanel>
      </StackPanel>
      <ScrollViewer VerticalScrollBarVisibility="Auto" MaxHeight="400"><StackPanel>$rowsXaml</StackPanel></ScrollViewer>
    </DockPanel>
  </Border>
</Window>
"@
    $dlg = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $dx))
    $dlg.Resources.MergedDictionaries.Add($sync.Window.Resources)
    $dlg.Owner = $sync.Window
    $sync.Dlg = $dlg; $sync.DlgOk = $false
    $dlg.FindName('dlgOk').Add_Click({ $sync.DlgOk = $true; $sync.Dlg.Close() })
    $dlg.Add_MouseLeftButtonDown({ try { $this.DragMove() } catch {} })
    [void]$dlg.ShowDialog()
    return [bool]$sync.DlgOk
}

# ---------- Optimizar ----------
$W.FindName('btnSelRec').Add_Click({
    $cnt = Select-Pending @($Tweaks | Where-Object Rec | ForEach-Object Id)
    Write-Log "$cnt ajustes recomendados pendientes marcados."
})
$W.FindName('btnSelNone').Add_Click({ foreach ($t in $Tweaks) { $sync.Checks[$t.Id].IsChecked = $false } })

$W.FindName('btnApply').Add_Click({
    $sel = @($Tweaks | Where-Object { $sync.Checks[$_.Id].IsChecked })
    if ($sel.Count -eq 0) { [System.Windows.MessageBox]::Show('No has marcado ningun ajuste.', $AppName) | Out-Null; return }
    $rows = @($sel | ForEach-Object { @{ Title = $_.Title; Desc = $_.Desc; Reboot = ($TweakReboot -contains $_.Id); Applied = [bool]$sync.Applied[$_.Id] } })
    $hasRP = @($sel | ForEach-Object Id) -contains 'RestorePoint'
    if ($hasRP) { $note = 'Lo primero ser&#225; crear un punto de restauraci&#243;n. Tambi&#233;n puedes deshacer cada ajuste con &quot;Deshacer marcados&quot;.'; $col = '#9A95AD' }
    else { $note = '&#9888;  No has marcado &quot;Crear punto de restauraci&#243;n&quot;: si algo sale mal no podr&#225;s volver atr&#225;s f&#225;cilmente.'; $col = '#F59E0B' }
    if (-not (Show-Summary -Heading "Vas a aplicar $($sel.Count) ajustes" -Rows $rows -Note $note -NoteColor $col -OkText 'Aplicar')) { return }
    $ordered = @($sel | Where-Object Id -eq 'RestorePoint') + @($sel | Where-Object Id -ne 'RestorePoint')
    $sync.NeedReboot = [bool]($sel | Where-Object { $TweakReboot -contains $_.Id })
    Start-Work -Title "APLICANDO $($sel.Count) AJUSTES" -Items @($ordered | ForEach-Object { @{ Name = $_.Name; Code = $_.Run.ToString() } }) -OnDone {
        Update-Applied
        foreach ($t in $Tweaks) { $sync.Checks[$t.Id].IsChecked = $false }
        $sync.HwLoaded = $false
        if (-not $sync.RestoreOk) { return }
        Write-Log "=== TERMINADO ==="
        if ($sync.NeedReboot) {
            $r = [System.Windows.MessageBox]::Show("Listo. Algunos cambios necesitan reiniciar el PC.`n`nReiniciar ahora?", $AppName, 'YesNo', 'Information')
            if ("$r" -eq 'Yes') { Restart-Computer -Force }
        } else { [System.Windows.MessageBox]::Show('Listo. Todo aplicado.', $AppName) | Out-Null }
    }
})

$W.FindName('btnUndo').Add_Click({
    $sel = @($Tweaks | Where-Object { $sync.Checks[$_.Id].IsChecked -and $_.Id -ne 'RestorePoint' })
    if ($sel.Count -eq 0) { [System.Windows.MessageBox]::Show('Marca los ajustes que quieres deshacer.', $AppName) | Out-Null; return }
    $rows = @($sel | ForEach-Object { @{ Title = $_.Title; Desc = $_.Desc; Reboot = ($TweakReboot -contains $_.Id); Applied = $false } })
    if (-not (Show-Summary -Heading "Vas a deshacer $($sel.Count) ajustes" -Rows $rows -Note 'Cada ajuste vuelve a como estaba antes de aplicarlo con PKTools (o, si se aplic&#243; con una versi&#243;n anterior, a como lo trae Windows). Las apps quitadas no vuelven solas: se reinstalan desde Microsoft Store.' -OkText 'Deshacer')) { return }
    Start-Work -Title "DESHACIENDO $($sel.Count) AJUSTES" -Items @($sel | ForEach-Object { @{ Name = $_.Name; Code = $_.Undo.ToString() } }) -OnDone {
        Update-Applied
        foreach ($t in $Tweaks) { $sync.Checks[$t.Id].IsChecked = $false }
        Write-Log "=== DESHECHO. Reinicia el PC para que se aplique todo. ==="
    }
})

# ---------- Preferencias ----------
$W.FindName('btnExplorer').Add_Click({
    $tool = $Tools | Where-Object Id -eq 'Explorer'
    Start-Work -Title 'REINICIAR EXPLORADOR' -Items @(@{ Name = 'Reiniciar el Explorador'; Code = $tool.Run.ToString() }) -OnDone {}
})

# ---------- Programas ----------
$sync.AppState = @{}
function Update-AppState {
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        $sync.Window.FindName('appsSummary').Text = 'winget no est' + [char]0xE1 + ' disponible en este PC: no se puede comprobar ni instalar.'
        $sync.AppsLoaded = $true; return
    }
    Start-Work -Title 'REVISANDO PROGRAMAS INSTALADOS' -Items @(@{ Name = 'Programas instalados y actualizaciones'; Code = $AppScanCode }) -OnDone { Set-AppBadges }
}
function Set-AppBadges {
    $ni = 0; $nu = 0
    foreach ($a in $Apps) {
        $inst = (@($sync.WgIds) -contains $a.Id) -or [bool](@($sync.InstNames) | Where-Object { $_ -match $a.Match } | Select-Object -First 1)
        $upd  = $inst -and ("$($sync.WgUpgrade)" -match ('\s' + [regex]::Escape($a.Id) + '\s'))
        $sync.AppState[$a.Id] = if ($upd) { 'update' } elseif ($inst) { 'installed' } else { '' }
        if ($inst) { $ni++ }
        if ($upd) { $nu++ }
        $b1 = $sync.Window.FindName("badge_$($a.Key)");  if ($b1) { $b1.Visibility = if ($inst) { 'Visible' } else { 'Collapsed' } }
        $b2 = $sync.Window.FindName("badge2_$($a.Key)"); if ($b2) { $b2.Visibility = if ($upd) { 'Visible' } else { 'Collapsed' } }
    }
    $txt = "$ni de $($Apps.Count) programas de la lista ya est" + [char]0xE1 + "n instalados"
    if ($nu) { $txt += " ($nu con actualizaci" + [char]0xF3 + "n: pulsa 'Actualizar todo')" }
    $sync.Window.FindName('appsSummary').Text = $txt + '.'
    $sync.AppsLoaded = $true
}

$W.FindName('btnInstall').Add_Click({
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) { [System.Windows.MessageBox]::Show('winget no esta disponible. Instala "Instalador de aplicacion" desde Microsoft Store.', $AppName) | Out-Null; return }
    $sel = @($Apps | Where-Object { $sync.AppChecks[$_.Key].IsChecked })
    if ($sel.Count -eq 0) { [System.Windows.MessageBox]::Show('No has marcado ningun programa.', $AppName) | Out-Null; return }
    $rows = @($sel | ForEach-Object { @{ Title = $_.Name; Desc = "winget: $([Security.SecurityElement]::Escape($_.Id))"; Reboot = $false; Applied = [bool]$sync.AppState[$_.Id] } })
    if (-not (Show-Summary -Heading "Vas a instalar $($sel.Count) programas" -Rows $rows -Note 'Se descargan de la fuente oficial de cada programa. Puede tardar unos minutos; puedes seguir usando PKTools mientras tanto.' -OkText 'Instalar')) { return }
    Start-Work -Title "INSTALANDO $($sel.Count) PROGRAMAS" -Items @($sel | ForEach-Object { @{ Name = $_.Name; Code = (Get-WingetCode $_.Id $_.Name) } }) -OnDone {
        foreach ($c in $sync.AppChecks.Values) { $c.IsChecked = $false }
        Write-Log "=== INSTALACION TERMINADA ==="
        Update-AppState
    }
})

$W.FindName('btnUpgrade').Add_Click({
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) { return }
    $r = [System.Windows.MessageBox]::Show('Se actualizaran todos los programas que winget sepa actualizar. Puede tardar varios minutos. Continuar?', $AppName, 'YesNo', 'Question')
    if ("$r" -ne 'Yes') { return }
    Start-Work -Title 'ACTUALIZANDO PROGRAMAS' -Items @(@{ Name = 'winget upgrade --all'; Code = '& winget upgrade --all --silent --accept-package-agreements --accept-source-agreements --disable-interactivity | Out-Null; Write-Log "   Terminado (codigo $LASTEXITCODE)"' }) -OnDone { Update-AppState }
})

# ---------- Funciones de Windows ----------
$FeatTpl = @'
try {{ {0} -FeatureName '{1}' -ErrorAction Stop | Out-Null; Write-Log '   [OK] {1}' }} catch {{ Write-Log "   [!!] {1}: $($_.Exception.Message)" }}
'@
function Update-FeatState {
    foreach ($ft in $Features) { $sync.Window.FindName("feat_$($ft.Id)").IsEnabled = $false }
    Start-Work -Title 'REVISANDO FUNCIONES DE WINDOWS' -Items @(@{ Name = 'Estado de las funciones'; Code = $FeatScanCode }) -OnDone { Set-FeatSwitches }
}
function Set-FeatSwitches {
    $on = 0; $pend = 0
    foreach ($ft in $Features) {
        $states = @($ft.Names | ForEach-Object { "$($sync.FeatState[$_])" })
        $chk  = $sync.Window.FindName("feat_$($ft.Id)")
        $card = $sync.Window.FindName("card_f_$($ft.Id)")
        if (($states -contains 'NoDisponible') -or -not $states[0]) { $chk.IsChecked = $false; $chk.IsEnabled = $false; $card.Opacity = 0.45; continue }
        $isOn = -not ($states | Where-Object { $_ -notmatch '^Enable' })
        $chk.IsChecked = $isOn; $chk.IsEnabled = $true; $card.Opacity = 1
        $card.BorderBrush = if ($isOn) { Get-Brush '#7E3FD0' } else { Get-Brush '#262236' }
        if ($isOn) { $on++ }
        if ($states | Where-Object { $_ -match 'Pending' }) { $pend++ }
    }
    $txt = "$on de $($Features.Count) activadas."
    if ($pend) { $txt += ' Hay cambios pendientes: reinicia el PC para terminarlos.' }
    $sync.Window.FindName('featSummary').Text = $txt
    $sync.FeatLoaded = $true
}
function Invoke-FeatToggle($chk) {
    $ft = $Features | Where-Object Id -eq $chk.Tag.Substring(2)
    $want = [bool]$chk.IsChecked
    $verb = if ($want) { 'Activar' } else { 'Desactivar' }
    $tname = [System.Net.WebUtility]::HtmlDecode($ft.Title)
    $r = [System.Windows.MessageBox]::Show("$verb $tname ? Hara falta reiniciar el PC para terminar.", $AppName, 'YesNo', 'Question')
    if ("$r" -ne 'Yes') { $chk.IsChecked = -not $want; return }
    $cmd = if ($want) { 'Enable-WindowsOptionalFeature -Online -All -NoRestart' } else { 'Disable-WindowsOptionalFeature -Online -NoRestart' }
    $code = (($ft.Names | ForEach-Object { $FeatTpl -f $cmd, $_ }) -join "`n") + "`nWrite-Log '   Reinicia el PC para terminar.'"
    Start-Work -Title ("$verb $tname").ToUpper() -Items @(@{ Name = "$verb $tname"; Code = $code }) -OnDone { $sync.FeatLoaded = $false; Update-FeatState }
}
foreach ($ft in $Features) {
    $fc = $W.FindName("feat_$($ft.Id)")
    $fc.IsEnabled = $false
    $fc.Add_Click({ Invoke-FeatToggle $this })
    $W.FindName("card_f_$($ft.Id)").Add_MouseLeftButtonUp({
        $c = $sync.Window.FindName("feat_$($this.Tag.Substring(2))")
        if ($c.IsEnabled -and -not $sync.JobRunning) { $c.IsChecked = -not $c.IsChecked; Invoke-FeatToggle $c }
    })
}

# ---------- Exportar / importar configuracion ----------
function Export-PKConfig {
    $applied = Get-AppliedMap
    $ids = @($Tweaks | Where-Object { $_.Id -ne 'RestorePoint' -and ($applied[$_.Id] -or $sync.Checks[$_.Id].IsChecked) } | ForEach-Object Id)
    $pf = [ordered]@{}
    foreach ($p in $Prefs) { try { $pf[$p.Id] = [bool](& $p.Get) } catch {} }
    $progs = @($Apps | Where-Object { $sync.AppState[$_.Id] -or $sync.AppChecks[$_.Key].IsChecked } | ForEach-Object Id)
    $dlg = New-Object Microsoft.Win32.SaveFileDialog
    $dlg.Filter = 'Configuracion de PKTools (*.pktools.json)|*.pktools.json'
    $dlg.FileName = 'mi-pc.pktools.json'
    $dlg.InitialDirectory = [Environment]::GetFolderPath('MyDocuments')
    if (-not $dlg.ShowDialog($sync.Window)) { return }
    $cfg = [ordered]@{ PKTools = $AppVersion; Creado = (Get-Date -Format 'yyyy-MM-dd HH:mm'); Ajustes = $ids; Preferencias = $pf; Programas = $progs }
    [IO.File]::WriteAllText($dlg.FileName, ($cfg | ConvertTo-Json -Depth 4), (New-Object Text.UTF8Encoding $false))
    Write-Log ">> Configuracion exportada: $($dlg.FileName)"
    Write-Log "   $($ids.Count) ajustes, $($pf.Count) preferencias, $($progs.Count) programas"
    if (-not $sync.AppsLoaded) { Write-Log "   Consejo: abre antes la pagina Programas para incluir los que ya tienes instalados." }
}

function Import-PKConfig {
    $dlg = New-Object Microsoft.Win32.OpenFileDialog
    $dlg.Filter = 'Configuracion de PKTools (*.pktools.json)|*.pktools.json|JSON (*.json)|*.json'
    $dlg.InitialDirectory = [Environment]::GetFolderPath('MyDocuments')
    if (-not $dlg.ShowDialog($sync.Window)) { return }
    try { $cfg = Get-Content $dlg.FileName -Raw | ConvertFrom-Json -ErrorAction Stop }
    catch { [System.Windows.MessageBox]::Show('El archivo no es una configuracion valida de PKTools.', $AppName) | Out-Null; return }
    $plan = Get-ConfigPlan $cfg
    $total = $plan.Tweaks.Count + $plan.Prefs.Count + $plan.Apps.Count
    if (-not $total) { [System.Windows.MessageBox]::Show('Este PC ya tiene todo lo que pide el archivo.', $AppName) | Out-Null; return }
    $rows = @()
    $rows += @($plan.Tweaks | ForEach-Object { @{ Title = $_.Title; Desc = $_.Desc; Reboot = ($TweakReboot -contains $_.Id); Applied = $false } })
    foreach ($k in $plan.Prefs.Keys) {
        $def = $Prefs | Where-Object Id -eq $k
        $estado = if ($plan.Prefs[$k]) { 'activar' } else { 'desactivar' }
        $rows += @{ Title = "Preferencia: $($def.Title)"; Desc = "Se va a $estado al momento."; Reboot = $false; Applied = $false }
    }
    $rows += @($plan.Apps | ForEach-Object { @{ Title = "Instalar $($_.Name)"; Desc = "winget: $([Security.SecurityElement]::Escape($_.Id))"; Reboot = $false; Applied = [bool]$sync.AppState[$_.Id] } })
    if (-not (Show-Summary -Heading "Importar: $total cambios" -Rows $rows -Note 'Antes de los ajustes se crea un punto de restauraci&#243;n. Lo que este PC ya tiene no se toca.' -OkText 'Importar')) { return }
    foreach ($k in $plan.Prefs.Keys) {
        $def = $Prefs | Where-Object Id -eq $k
        try { & $def.Set $plan.Prefs[$k]; $ctl = $sync.Prefs["p_$k"].Ctl; $ctl.IsChecked = $plan.Prefs[$k]; Set-CardState $ctl } catch {}
        Write-Log ">> Preferencia $k aplicada"
    }
    $items = @()
    if ($plan.Tweaks.Count) {
        $items += @{ Name = 'Punto de restauracion'; Code = 'New-RestorePoint' }
        $items += @($plan.Tweaks | ForEach-Object { @{ Name = $_.Name; Code = $_.Run.ToString() } })
    }
    if ($plan.Apps.Count -and (Get-Command winget -ErrorAction SilentlyContinue)) { $items += @($plan.Apps | ForEach-Object { @{ Name = $_.Name; Code = (Get-WingetCode $_.Id $_.Name) } }) }
    elseif ($plan.Apps.Count) { Write-Log '   [!!] winget no esta disponible: no se instalan los programas' }
    if (-not $items.Count) { Write-Log '=== IMPORTACION TERMINADA ==='; return }
    $sync.NeedReboot = [bool]($plan.Tweaks | Where-Object { $TweakReboot -contains $_.Id })
    Start-Work -Title 'IMPORTANDO CONFIGURACION' -Items $items -OnDone {
        Update-Applied
        $sync.AppsLoaded = $false
        Write-Log '=== IMPORTACION TERMINADA ==='
        if ($sync.NeedReboot -and $sync.RestoreOk) {
            $r = [System.Windows.MessageBox]::Show("Listo. Algunos cambios necesitan reiniciar el PC.`n`nReiniciar ahora?", $AppName, 'YesNo', 'Information')
            if ("$r" -eq 'Yes') { Restart-Computer -Force }
        }
    }
}

# ---------- Mi equipo ----------
$W.FindName('btnHwRefresh').Add_Click({ Update-Hardware })

# ---------- Arranque ----------
$W.FindName('btnStartupRefresh').Add_Click({ Update-Startup; Write-Log "Lista de arranque actualizada" })
$W.FindName('btnTaskMgr').Add_Click({ Start-Process taskmgr.exe -ArgumentList '/0 /startup' })

# ---------- Herramientas ----------
foreach ($tl in $Tools) {
    $W.FindName("tool_$($tl.Id)").Add_Click({
        $tool = $Tools | Where-Object Id -eq $this.Tag
        if ($tool.UI) { & $tool.Run; return }
        $tname = [System.Net.WebUtility]::HtmlDecode($tool.Title)
        Start-Work -Title $tname.ToUpper() -Items @(@{ Name = $tname; Code = $tool.Run.ToString() }) -OnDone { Update-Applied }
    })
}

# ---------- Version nueva ----------
$W.FindName('btnUpdate').Add_Click({ Start-Process $RepoUrl })

# ---------- Cierre ----------
$W.Add_Closing({
    param($s, $e)
    if ($sync.JobRunning) {
        $r = [System.Windows.MessageBox]::Show('Hay una tarea en marcha. Si cierras ahora puede quedar a medias. Cerrar igualmente?', $AppName, 'YesNo', 'Warning')
        if ("$r" -ne 'Yes') { $e.Cancel = $true }
    }
})
$W.Add_Closed({ $sync.Timer.Stop() })

# ---------- Arranque del programa ----------
Set-Page 'Home'
$W.Add_ContentRendered({
    Update-Hardware
    Update-Applied
    [void](Select-Pending @($Tweaks | Where-Object Rec | ForEach-Object Id))
    # Solo se avisa de versiones nuevas si se usa el archivo descargado (con irm siempre es la ultima)
    if ($LocalScript) {
        try { $sync.UpdTask = (New-Object System.Net.WebClient).DownloadStringTaskAsync("$($ScriptUrl)?nc=$(Get-Random)") } catch {}
    }
})
# Prueba automatica (GitHub Actions): la ventana se construye entera pero no se muestra
if ($env:PKTOOLS_SMOKETEST) {
    Write-Host "SMOKE OK: ventana construida ($($Tweaks.Count) ajustes, $($Prefs.Count) preferencias, $($Apps.Count) programas, $($Tools.Count) herramientas)"
    return
}
$sync.Timer.Start()
Write-Log "$AppName v$AppVersion listo."
Write-Log "Si algo va mal: Windows > 'Recuperacion' > 'Abrir Restaurar sistema' > 'Antes de PKTools'."
$W.ShowDialog() | Out-Null

}
