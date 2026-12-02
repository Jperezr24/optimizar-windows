# ============================================================
#  ARRANQUE (programas que se abren con Windows)
# ============================================================
# Los consejos ($StartupHints) vienen de config/startup-hints.json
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
            [void]$list.Add([pscustomobject]@{ Name = $prop.Name; Cmd = "$($prop.Value)"; Ap = $s.Ap; Enabled = $enabled })
        }
    }
    foreach ($f in @(@{ Dir = [Environment]::GetFolderPath('Startup');       Ap = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder' },
                     @{ Dir = [Environment]::GetFolderPath('CommonStartup'); Ap = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder' })) {
        $ap = Get-ItemProperty $f.Ap -ErrorAction SilentlyContinue
        Get-ChildItem $f.Dir -File -ErrorAction SilentlyContinue | Where-Object Name -ne 'desktop.ini' | ForEach-Object {
            $raw = if ($ap) { $ap.($_.Name) } else { $null }
            $enabled = -not ($raw -and (($raw[0] -band 1) -eq 1))
            [void]$list.Add([pscustomobject]@{ Name = $_.Name; Cmd = $_.FullName; Ap = $f.Ap; Enabled = $enabled })
        }
    }
    return $list
}
function Set-StartupEntry($entry, [bool]$on) {
    $b = if ($on) { 2 } else { 3 }
    Set-Reg $entry.Ap $entry.Name ([byte[]]($b,0,0,0,0,0,0,0,0,0,0,0)) 'Binary'
    $entry.Enabled = $on
}
