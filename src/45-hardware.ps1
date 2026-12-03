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
