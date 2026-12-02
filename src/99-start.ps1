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
