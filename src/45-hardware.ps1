# ============================================================
#  EQUIPO (diagnostico, no cambia nada)
# ============================================================
function Get-HwInfo {
    $h = [ordered]@{}
    try { $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
          $h.Cpu = @{ Val = ($cpu.Name.Trim() -replace '\(R\)|\(TM\)|CPU|\s+@.*$', '' -replace '\s+', ' '); Hint = "$($cpu.NumberOfCores) n&#250;cleos / $($cpu.NumberOfLogicalProcessors) hilos"; State = 'info' } } catch {}
    try {
        $ram = Get-CimInstance Win32_PhysicalMemory
        $mhz = ($ram | Select-Object -First 1).ConfiguredClockSpeed
        $gb = [int](($ram | Measure-Object Capacity -Sum).Sum / 1GB)
        if ($mhz -le 2666) { $h.Ram = @{ Val = "$gb GB a $mhz MHz"; Hint = 'Va a velocidad b&#225;sica: activa XMP/EXPO en la BIOS'; State = 'warn' } }
        else { $h.Ram = @{ Val = "$gb GB a $mhz MHz"; Hint = 'Velocidad correcta (XMP/EXPO activo)'; State = 'ok' } }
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
        $plan = (powercfg /getactivescheme) -replace '^.*\(', '' -replace '\)\s*$', ''
        $h.Power = @{ Val = $plan; Hint = $(if (Test-Laptop) { 'Port&#225;til' } else { 'Sobremesa' }); State = 'info' }
    } catch {}
    try {
        $n = @(Get-ComputerRestorePoint -ErrorAction SilentlyContinue).Count
        if ($n -eq 0) { $h.Restore = @{ Val = '0 puntos'; Hint = 'Crea uno en Optimizar antes de tocar nada'; State = 'warn' } }
        else { $h.Restore = @{ Val = "$n puntos"; Hint = 'Puedes volver atr&#225;s si algo falla'; State = 'ok' } }
    } catch {}
    try {
        $act = New-Object System.Collections.ArrayList
        foreach ($hive in 'HKCU', 'HKLM') {
            $p  = Get-ItemProperty "$($hive):\Software\Microsoft\Windows\CurrentVersion\Run" -ErrorAction SilentlyContinue
            $sa = Get-ItemProperty "$($hive):\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run" -ErrorAction SilentlyContinue
            if ($p) { $p.PSObject.Properties | Where-Object { $_.Name -notlike 'PS*' } | ForEach-Object {
                $off = $sa -and $sa.($_.Name) -and ($sa.($_.Name)[0] % 2 -eq 1)
                if (-not $off) { [void]$act.Add($_.Name) } } }
        }
        $st = if ($act.Count -gt 6) { 'warn' } else { 'ok' }
        $h.Startup = @{ Val = "$($act.Count) activos"; Hint = (($act | Select-Object -First 6) -join ', '); State = $st; List = $act }
    } catch {}
    try { $os = Get-CimInstance Win32_OperatingSystem
          $h.Os = @{ Val = ($os.Caption -replace 'Microsoft ', ''); Hint = "Compilaci&#243;n $($os.BuildNumber)"; State = 'info' } } catch {}
    return $h
}
