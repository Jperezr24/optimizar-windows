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
    $ap = @($cfg.Programas | Where-Object { $_ } | ForEach-Object {
        $aid = "$_"; $a = $Apps | Where-Object Id -eq $aid
        if ($a) { $a } else { [pscustomobject]@{ Name = $aid; Id = $aid } }
    })
    return @{ Tweaks = $tw; Prefs = $pf; Apps = $ap }
}
