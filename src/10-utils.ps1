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
