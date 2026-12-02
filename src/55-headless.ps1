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
        foreach ($a in $plan.Apps) { Write-Log ">> $($a.Name)"; & ([scriptblock]::Create(($WingetTpl -f $a.Id, $a.Name))) }
    }
    Write-Host ""
    Write-Host "  Terminado." -ForegroundColor Green
    if ($Reiniciar) { Write-Host "  Reiniciando en 10 segundos..."; Start-Sleep 10; Restart-Computer -Force }
    else { Write-Host "  Reinicia el PC para que se aplique todo." }
    return
}
