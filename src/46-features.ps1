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
