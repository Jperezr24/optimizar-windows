<#
.SYNOPSIS
    Pruebas de PKTools. Las ejecuta GitHub Actions en cada subida, y se pueden lanzar a mano:
        .\tests\Test-PKTools.ps1
    No cambia nada del PC: solo compila, revisa y abre el programa en "modo prueba".
#>
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$script:fallos = 0
function Test-Step {
    param([string]$Nombre, [scriptblock]$Prueba)
    try { $r = & $Prueba; Write-Host "  [OK]    $Nombre $r" -ForegroundColor Green }
    catch { $script:fallos++; Write-Host "  [FALLO] $Nombre`n          $($_.Exception.Message)" -ForegroundColor Red }
}
Write-Host "`nPruebas de PKTools`n" -ForegroundColor Magenta

# ---------- 1. Compilacion ----------
Test-Step 'El archivo publicado esta al dia con /src y /config' {
    & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'build.ps1') -Check | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'Optimizar-Windows.ps1 no coincide con lo compilado: ejecuta .\build.ps1' }
}
$built = Join-Path $root 'Optimizar-Windows.ps1'
$code = Get-Content $built -Raw
Test-Step 'Sin errores de sintaxis' {
    $errs = $null
    [void][System.Management.Automation.Language.Parser]::ParseInput($code, [ref]$null, [ref]$errs)
    if ($errs.Count) { throw "$($errs.Count) errores, el primero en la linea $($errs[0].Extent.StartLineNumber): $($errs[0].Message)" }
}
Test-Step 'Solo caracteres ASCII (necesario para irm | iex)' {
    $n = [regex]::Matches($code, '[^\x00-\x7F]').Count
    if ($n) { throw "$n caracteres no ASCII" }
}

# ---------- 2. Datos (config/*.json) ----------
$cfg = @{}
foreach ($j in Get-ChildItem (Join-Path $root 'config') -Filter *.json) { $cfg[$j.BaseName] = Get-Content $j.FullName -Raw | ConvertFrom-Json }
$iconKeys = [regex]::Matches((Get-Content (Join-Path $root 'src\10-utils.ps1') -Raw), "(\w+)='E[0-9A-F]{3}'") | ForEach-Object { $_.Groups[1].Value }
function Assert-Fields($obj, [string[]]$fields, $donde) {
    foreach ($f in $fields) { if ($null -eq $obj.$f -or "$($obj.$f)" -eq '') { throw "$donde : falta '$f'" } }
}
function Assert-Unique($list, $donde) {
    $dup = $list | Group-Object | Where-Object Count -gt 1 | ForEach-Object Name
    if ($dup) { throw "$donde repetidos: $($dup -join ', ')" }
}
Test-Step 'tweaks.json' {
    $ids = @()
    foreach ($t in $cfg['tweaks']) {
        Assert-Fields $t 'Id','Section','Icon','Name','Title','Description' "ajuste $($t.Id)"
        if ($t.Section -notin 'Esenciales','Avanzados') { throw "ajuste $($t.Id): Section debe ser Esenciales o Avanzados" }
        if ($t.Icon -notin $iconKeys) { throw "ajuste $($t.Id): icono '$($t.Icon)' no existe" }
        if (-not $t.Registry -and -not $t.Script) { throw "ajuste $($t.Id): necesita Registry o Script" }
        foreach ($r in @($t.Registry)) { if ($r) { Assert-Fields $r 'Path','Name' "ajuste $($t.Id) (registro)"; if ($null -eq $r.Value) { throw "ajuste $($t.Id): un valor de Registry no tiene Value" } } }
        foreach ($s in 'Script','UndoScript','Test') { if ($t.$s) { $e = $null; [void][System.Management.Automation.Language.Parser]::ParseInput($t.$s, [ref]$null, [ref]$e); if ($e.Count) { throw "ajuste $($t.Id): $s tiene errores de sintaxis" } } }
        $ids += $t.Id
    }
    Assert-Unique $ids 'Ids de ajustes'
    "($($ids.Count) ajustes)"
}
Test-Step 'prefs.json' {
    $ids = @()
    foreach ($p in $cfg['prefs']) {
        Assert-Fields $p 'Id','Icon','Title','Description' "preferencia $($p.Id)"
        if ($p.Icon -notin $iconKeys) { throw "preferencia $($p.Id): icono '$($p.Icon)' no existe" }
        if (-not $p.Registry) { throw "preferencia $($p.Id): necesita Registry" }
        if ($p.Section -and $p.Section -ne 'Programacion') { throw "preferencia $($p.Id): Section solo puede ser Programacion (o no ponerla)" }
        foreach ($r in @($p.Registry)) { Assert-Fields $r 'Path','Name' "preferencia $($p.Id) (registro)" }
        $ids += $p.Id
    }
    Assert-Unique $ids 'Ids de preferencias'
    "($($ids.Count) preferencias)"
}
Test-Step 'apps.json' {
    $cats = 'Navegadores','Juegos','Comunicacion','Multimedia','Utilidades','Hardware','Programacion','Productividad'
    foreach ($a in $cfg['apps']) {
        Assert-Fields $a 'Category','Name','Id','Match','Url' "programa $($a.Name)"
        if ($a.Category -notin $cats) { throw "programa $($a.Name): categoria '$($a.Category)' no existe" }
        try { [void][regex]::new($a.Match) } catch { throw "programa $($a.Name): Match no es una expresion valida" }
    }
    Assert-Unique ($cfg['apps'] | ForEach-Object Id) 'Ids de winget'
    "($(@($cfg['apps']).Count) programas)"
}
Test-Step 'Iconos de los programas (icons/*.png, 64x64)' {
    Add-Type -AssemblyName System.Drawing
    $con = 0
    foreach ($a in $cfg['apps']) {
        $f = Join-Path $root ('icons\' + ($a.Id -replace '[^A-Za-z0-9.\-]', '_') + '.png')
        if ($a.NoIcon) { if (Test-Path $f) { throw "$($a.Name) tiene NoIcon pero hay un icono" }; continue }
        if (-not (Test-Path $f)) { throw "Falta el icono de $($a.Name): ejecuta .\tools\Update-Icons.ps1" }
        $img = [System.Drawing.Image]::FromFile($f)
        try { if ($img.Width -ne 64 -or $img.Height -ne 64) { throw "El icono de $($a.Name) mide $($img.Width)x$($img.Height)" } } finally { $img.Dispose() }
        $con++
    }
    "($con iconos)"
}
Test-Step 'profiles.json usa ajustes que existen' {
    $tids = $cfg['tweaks'] | ForEach-Object Id
    foreach ($p in $cfg['profiles']) {
        Assert-Fields $p 'Id','Icon','Title','Description','Tweaks' "perfil $($p.Id)"
        if ($p.Tweaks -is [string]) { if ($p.Tweaks -ne 'Recommended') { throw "perfil $($p.Id): Tweaks debe ser una lista o 'Recommended'" } }
        else { $bad = @($p.Tweaks | Where-Object { $_ -notin $tids }); if ($bad) { throw "perfil $($p.Id): no existen $($bad -join ', ')" } }
    }
}
Test-Step 'features.json y startup-hints.json' {
    foreach ($f in $cfg['features']) { Assert-Fields $f 'Id','Icon','Names','Title','Description' "funcion $($f.Id)" }
    foreach ($h in $cfg['startup-hints']) { Assert-Fields $h 'Match','Hint' 'consejo de arranque'; [void][regex]::new($h.Match) }
}

# ---------- 3. PSScriptAnalyzer ----------
if (Get-Module -ListAvailable PSScriptAnalyzer) {
    Test-Step 'PSScriptAnalyzer (errores graves)' {
        $res = @(Invoke-ScriptAnalyzer -Path $built -Severity Error)
        if ($res.Count) { throw (($res | Select-Object -First 10 | ForEach-Object { "linea $($_.Line): [$($_.RuleName)] $($_.Message)" }) -join "`n          ") }
    }
} else {
    Write-Host "  [--]    PSScriptAnalyzer no instalado: se omite (en GitHub si se ejecuta)" -ForegroundColor DarkGray
}

# ---------- 4. Arrancar el programa sin cambiar nada ----------
# Copia temporal sin la peticion de administrador, para poder probarlo en cualquier PC
$tmpDir = Join-Path ([IO.Path]::GetTempPath()) ('pktools-test-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory $tmpDir | Out-Null
$copy = Join-Path $tmpDir 'pktools.ps1'
$patched = $code.Replace("if (-not `$isAdmin -or `$PSVersionTable.PSEdition -eq 'Core') {", 'if ($false) {')
[IO.File]::WriteAllText($copy, $patched, (New-Object System.Text.UTF8Encoding $false))

Test-Step 'La ventana se construye entera (modo prueba)' {
    $env:PKTOOLS_SMOKETEST = '1'
    try { $out = & powershell -NoProfile -STA -ExecutionPolicy Bypass -File $copy 2>&1 | Out-String } finally { Remove-Item Env:\PKTOOLS_SMOKETEST }
    if ($out -notmatch 'SMOKE OK') { throw "No llego a construir la ventana:`n$out" }
    '(' + ([regex]::Match($out, 'SMOKE OK: ventana construida \((.*)\)').Groups[1].Value) + ')'
}
Test-Step 'Arranca con "irm | iex" (como lo usa la gente)' {
    $env:PKTOOLS_SMOKETEST = '1'
    try { $out = & powershell -NoProfile -STA -Command "Get-Content -LiteralPath '$copy' -Raw | Invoke-Expression" 2>&1 | Out-String }
    finally { Remove-Item Env:\PKTOOLS_SMOKETEST }
    if ($out -notmatch 'SMOKE OK') { throw "Con iex no arranca:`n$out" }
}
Test-Step 'Rechaza un perfil inventado' {
    $out = & powershell -NoProfile -ExecutionPolicy Bypass -File $copy -Perfil Turbo 2>&1 | Out-String
    if ($out -notmatch 'Perfil no valido') { throw "No lo rechazo:`n$out" }
}
Test-Step 'Modo automatico con una configuracion vacia no cambia nada' {
    $empty = Join-Path $tmpDir 'vacia.pktools.json'
    '{ "Ajustes": [], "Preferencias": {}, "Programas": [] }' | Set-Content $empty -Encoding ASCII
    $out = & powershell -NoProfile -ExecutionPolicy Bypass -File $copy -Config $empty 2>&1 | Out-String
    if ($out -notmatch 'No se ha cambiado nada') { throw "Respuesta inesperada:`n$out" }
}
Test-Step 'Importar un archivo con programas inventados no ejecuta nada' {
    $marca = Join-Path $tmpDir 'inyectado.txt'
    $malo = Join-Path $tmpDir 'malo.pktools.json'
    # En la version 2.5.1 este Id se ejecutaba: acababa dentro de una cadena "..." de la plantilla de winget
    $trampa = 'x$(Set-Content -LiteralPath "' + $marca + '" si)'
    @{ Ajustes = @(); Preferencias = @{}; Programas = @($trampa, "y' ; Set-Content -LiteralPath '$marca' si #", 'Programa<Button/>Raro') } | ConvertTo-Json | Set-Content $malo -Encoding ASCII
    $out = & powershell -NoProfile -ExecutionPolicy Bypass -File $copy -Config $malo 2>&1 | Out-String
    if (Test-Path $marca) { throw 'Se ejecuto el codigo metido en el archivo' }
    if ($out -notmatch 'Programa desconocido ignorado') { throw "No aviso de los programas desconocidos:`n$out" }
    if ($out -notmatch 'No se ha cambiado nada') { throw "Respuesta inesperada:`n$out" }
}

# Funciones sueltas del archivo compilado, para probarlas sin abrir el programa
$ast = [System.Management.Automation.Language.Parser]::ParseInput($code, [ref]$null, [ref]$null)
function Import-PKFunction([string]$Name) {
    $f = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $Name }, $true)
    if (-not $f) { throw "No existe la funcion $Name" }
    . ([scriptblock]::Create($f.Extent.Text.Replace("function $Name", "function global:$Name")))
}

Test-Step 'Get-WingetCode solo acepta Ids de winget' {
    Import-PKFunction 'Get-WingetCode'
    $tpl = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq '$WingetTpl' }, $true)
    $global:WingetTpl = & ([scriptblock]::Create($tpl.Right.Extent.Text))
    $ok = Get-WingetCode 'Valve.Steam' "O'Steam"
    $e = $null; [void][System.Management.Automation.Language.Parser]::ParseInput($ok, [ref]$null, [ref]$e)
    if ($e.Count) { throw 'El codigo generado para un nombre con comilla no es valido' }
    foreach ($bad in "x' ; calc ; '", 'a b', '', '<x/>') {
        $fallo = $false; try { [void](Get-WingetCode $bad 'X') } catch { $fallo = $true }
        if (-not $fallo) { throw "Acepto el Id no valido: $bad" }
    }
}

Test-Step 'Relanzar como administrador pasa bien -Config (espacios y comillas)' {
    Import-PKFunction 'Get-PKRelaunchArgs'
    $dir = Join-Path $tmpDir "carpeta con espacios"
    New-Item -ItemType Directory $dir | Out-Null
    $eco = Join-Path $dir 'eco.ps1'
    $res = Join-Path $tmpDir 'eco.txt'
    "param([string]`$Perfil, [string]`$Config, [switch]`$Reiniciar)`nSet-Content -LiteralPath '$res' (`"`$Perfil|`$Config|`$Reiniciar`")" | Set-Content $eco -Encoding ASCII
    $cfgPath = Join-Path $dir "mi pc's.pktools.json"
    $esperado = "Gaming|$cfgPath|True"

    # Desde un archivo local (-File)
    $a = (Get-PKRelaunchArgs -ScriptPath $eco -Perfil Gaming -Config $cfgPath -Reiniciar $true -TagUrl 'x' -MainUrl 'x') -replace '^-NoExit ', ''
    Start-Process powershell.exe -ArgumentList $a -Wait -WindowStyle Hidden
    $r = (Get-Content -LiteralPath $res -Raw).Trim()
    if ($r -ne $esperado) { throw "Con -File llego: [$r]" }
    Remove-Item -LiteralPath $res

    # Desde irm (-Command): si la etiqueta no existe, usa la de main
    $noExiste = ([Uri](Join-Path $tmpDir 'no-existe.ps1')).AbsoluteUri
    $a = (Get-PKRelaunchArgs -ScriptPath '' -Perfil Gaming -Config $cfgPath -Reiniciar $true -TagUrl $noExiste -MainUrl ([Uri]$eco).AbsoluteUri) -replace '^-NoExit ', ''
    Start-Process powershell.exe -ArgumentList $a -Wait -WindowStyle Hidden
    if (-not (Test-Path -LiteralPath $res)) { throw "Con -Command no llego a ejecutarse: $a" }
    $r = (Get-Content -LiteralPath $res -Raw).Trim()
    if ($r -ne $esperado) { throw "Con -Command llego: [$r]" }
}
Test-Step 'Deshacer vuelve a los valores reales (copia antes de aplicar)' {
    foreach ($f in 'Set-Reg', 'Remove-Reg', 'Read-RegBackup', 'Write-RegBackup', 'Save-RegBackup', 'Restore-RegBackup') { Import-PKFunction $f }
    function global:Write-Log($m) {}
    $global:RegBackupFile = Join-Path $tmpDir 'copia.json'
    $k = 'HKCU:\Software\PKTools-Prueba-' + [guid]::NewGuid().ToString('N').Substring(0, 8)
    try {
        New-Item $k -Force | Out-Null
        Set-ItemProperty $k 'Numero' 7 -Type DWord
        Set-ItemProperty $k 'Texto' 'hola' -Type String
        Set-ItemProperty $k 'Bytes' ([byte[]](3, 0, 1)) -Type Binary
        $vals = @(@{ P = $k; N = 'Numero' }, @{ P = $k; N = 'Texto' }, @{ P = $k; N = 'Bytes' }, @{ P = $k; N = 'NoExiste' })
        Save-RegBackup 'Prueba' $vals
        # "Aplicar": cambia todo
        Set-ItemProperty $k 'Numero' 0 -Type DWord; Set-ItemProperty $k 'Texto' 'adios'
        Set-ItemProperty $k 'Bytes' ([byte[]](9)) -Type Binary; Set-ItemProperty $k 'NoExiste' 1 -Type DWord
        # Aplicar otra vez no debe pisar la copia de antes
        Save-RegBackup 'Prueba' $vals
        if (-not (Restore-RegBackup 'Prueba')) { throw 'No encontro la copia' }
        $p = Get-ItemProperty $k
        if ($p.Numero -ne 7 -or $p.Texto -ne 'hola' -or (($p.Bytes) -join ',') -ne '3,0,1') { throw "Valores restaurados: $($p.Numero) / $($p.Texto) / $($p.Bytes -join ',')" }
        if ((Get-Item $k).GetValueKind('Numero') -ne 'DWord') { throw 'El tipo del valor no se conservo' }
        if ($null -ne $p.NoExiste) { throw 'Un valor que no existia antes no se borro' }
        if (Restore-RegBackup 'Prueba') { throw 'La copia no se borro despues de deshacer' }
    } finally { Remove-Item $k -Recurse -Force -ErrorAction SilentlyContinue }
}

Test-Step 'Aviso de la RAM (XMP, DDR5 y canal simple)' {
    Import-PKFunction 'Get-RamVerdict'
    function M($mhz, $type, $gb = 16) { [pscustomobject]@{ ConfiguredClockSpeed = $mhz; SMBIOSMemoryType = $type; Capacity = $gb * 1GB } }
    $casos = @(
        @{ N = 'DDR4 3200 x2';           Mods = @((M 3200 26), (M 3200 26)); Lap = $false; Estado = 'ok' }
        @{ N = 'DDR4 2133 x2 sin XMP';   Mods = @((M 2133 26), (M 2133 26)); Lap = $false; Estado = 'warn' }
        @{ N = 'DDR5 4800 x2 sin EXPO';  Mods = @((M 4800 34), (M 4800 34)); Lap = $false; Estado = 'warn' }
        @{ N = 'DDR5 6000 x2';           Mods = @((M 6000 34), (M 6000 34)); Lap = $false; Estado = 'ok' }
        @{ N = 'DDR5 6000 x1';           Mods = @((M 6000 34 32));           Lap = $false; Estado = 'warn' }
        @{ N = 'Portatil DDR4 2400 x1';  Mods = @((M 2400 26));              Lap = $true;  Estado = 'ok' }
        @{ N = 'Tipo desconocido 5600';  Mods = @((M 5600 0), (M 5600 0));   Lap = $false; Estado = 'ok' }
    )
    foreach ($c in $casos) {
        $r = Get-RamVerdict -Modules $c.Mods -IsLaptop $c.Lap
        if ($r.State -ne $c.Estado) { throw "$($c.N): esperaba '$($c.Estado)' y salio '$($r.State)' ($($r.Hint))" }
    }
    $r = Get-RamVerdict -Modules @((M 4800 34), (M 4800 34)) -IsLaptop $false
    if ($r.Val -ne '32 GB DDR5 a 4800 MHz') { throw "Texto inesperado: $($r.Val)" }
}

Test-Step 'Lista de arranque (registro, tareas y Store) sin errores' {
    Import-PKFunction 'Get-StartupEntries'
    $global:StoreStartupKey = 'HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\SystemAppData'
    $e = @(Get-StartupEntries)
    $bad = @($e | Where-Object { $_.Kind -notin 'Run', 'Task', 'Store' -or -not $_.Name -or $null -eq $_.Enabled })
    if ($bad) { throw "Entradas incompletas: $(($bad | ForEach-Object Name) -join ', ')" }
    $t = @($e | Where-Object Kind -eq 'Task' | Where-Object { $_.TaskPath -like '\Microsoft\*' })
    if ($t) { throw 'Incluye tareas de Microsoft' }
    '(' + (($e | Group-Object Kind | ForEach-Object { "$($_.Count) $($_.Name)" }) -join ', ') + ')'
}
Remove-Item $tmpDir -Recurse -Force -ErrorAction SilentlyContinue

Write-Host ''
if ($script:fallos) { Write-Host "$($script:fallos) prueba(s) fallida(s)." -ForegroundColor Red; exit 1 }
Write-Host 'Todas las pruebas correctas.' -ForegroundColor Green
