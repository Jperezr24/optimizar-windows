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
