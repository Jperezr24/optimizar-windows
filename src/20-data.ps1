# ============================================================
#  DATOS: ajustes, preferencias, programas, perfiles...
#  Se escriben en /config/*.json. build.ps1 los incrusta aqui
#  para que el programa siga siendo un solo archivo.
# ============================================================
#region PKDATA
$PKData = @{}
foreach ($n in 'tweaks', 'prefs', 'apps', 'profiles', 'features', 'startup-hints') {
    $PKData[$n] = Get-Content (Join-Path $PSScriptRoot "..\config\$n.json") -Raw | ConvertFrom-Json
}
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
