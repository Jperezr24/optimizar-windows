# ---------- Optimizar ----------
$W.FindName('btnSelRec').Add_Click({
    $cnt = Select-Pending @($Tweaks | Where-Object Rec | ForEach-Object Id)
    Write-Log "$cnt ajustes recomendados pendientes marcados."
})
$W.FindName('btnSelNone').Add_Click({ foreach ($t in $Tweaks) { $sync.Checks[$t.Id].IsChecked = $false } })

$W.FindName('btnApply').Add_Click({
    $sel = @($Tweaks | Where-Object { $sync.Checks[$_.Id].IsChecked })
    if ($sel.Count -eq 0) { [System.Windows.MessageBox]::Show('No has marcado ningun ajuste.', $AppName) | Out-Null; return }
    $rows = @($sel | ForEach-Object { @{ Title = $_.Title; Desc = $_.Desc; Reboot = ($TweakReboot -contains $_.Id); Applied = [bool]$sync.Applied[$_.Id] } })
    $hasRP = @($sel | ForEach-Object Id) -contains 'RestorePoint'
    if ($hasRP) { $note = 'Lo primero ser&#225; crear un punto de restauraci&#243;n. Tambi&#233;n puedes deshacer cada ajuste con &quot;Deshacer marcados&quot;.'; $col = '#9A95AD' }
    else { $note = '&#9888;  No has marcado &quot;Crear punto de restauraci&#243;n&quot;: si algo sale mal no podr&#225;s volver atr&#225;s f&#225;cilmente.'; $col = '#F59E0B' }
    if (-not (Show-Summary -Heading "Vas a aplicar $($sel.Count) ajustes" -Rows $rows -Note $note -NoteColor $col -OkText 'Aplicar')) { return }
    $ordered = @($sel | Where-Object Id -eq 'RestorePoint') + @($sel | Where-Object Id -ne 'RestorePoint')
    $sync.NeedReboot = [bool]($sel | Where-Object { $TweakReboot -contains $_.Id })
    Start-Work -Title "APLICANDO $($sel.Count) AJUSTES" -Items @($ordered | ForEach-Object { @{ Name = $_.Name; Code = $_.Run.ToString() } }) -OnDone {
        Update-Applied
        foreach ($t in $Tweaks) { $sync.Checks[$t.Id].IsChecked = $false }
        $sync.HwLoaded = $false
        if (-not $sync.RestoreOk) { return }
        Write-Log "=== TERMINADO ==="
        if ($sync.NeedReboot) {
            $r = [System.Windows.MessageBox]::Show("Listo. Algunos cambios necesitan reiniciar el PC.`n`nReiniciar ahora?", $AppName, 'YesNo', 'Information')
            if ("$r" -eq 'Yes') { Restart-Computer -Force }
        } else { [System.Windows.MessageBox]::Show('Listo. Todo aplicado.', $AppName) | Out-Null }
    }
})

$W.FindName('btnUndo').Add_Click({
    $sel = @($Tweaks | Where-Object { $sync.Checks[$_.Id].IsChecked -and $_.Id -ne 'RestorePoint' })
    if ($sel.Count -eq 0) { [System.Windows.MessageBox]::Show('Marca los ajustes que quieres deshacer.', $AppName) | Out-Null; return }
    $rows = @($sel | ForEach-Object { @{ Title = $_.Title; Desc = $_.Desc; Reboot = ($TweakReboot -contains $_.Id); Applied = $false } })
    if (-not (Show-Summary -Heading "Vas a deshacer $($sel.Count) ajustes" -Rows $rows -Note 'Cada ajuste vuelve a como estaba antes de aplicarlo con PKTools (o, si se aplic&#243; con una versi&#243;n anterior, a como lo trae Windows). Las apps quitadas no vuelven solas: se reinstalan desde Microsoft Store.' -OkText 'Deshacer')) { return }
    Start-Work -Title "DESHACIENDO $($sel.Count) AJUSTES" -Items @($sel | ForEach-Object { @{ Name = $_.Name; Code = $_.Undo.ToString() } }) -OnDone {
        Update-Applied
        foreach ($t in $Tweaks) { $sync.Checks[$t.Id].IsChecked = $false }
        Write-Log "=== DESHECHO. Reinicia el PC para que se aplique todo. ==="
    }
})

# ---------- Preferencias ----------
$W.FindName('btnExplorer').Add_Click({
    $tool = $Tools | Where-Object Id -eq 'Explorer'
    Start-Work -Title 'REINICIAR EXPLORADOR' -Items @(@{ Name = 'Reiniciar el Explorador'; Code = $tool.Run.ToString() }) -OnDone {}
})

# ---------- Programas ----------
$sync.AppState = @{}
function Update-AppState {
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        $sync.Window.FindName('appsSummary').Text = 'winget no est' + [char]0xE1 + ' disponible en este PC: no se puede comprobar ni instalar.'
        $sync.AppsLoaded = $true; return
    }
    Start-Work -Title 'REVISANDO PROGRAMAS INSTALADOS' -Items @(@{ Name = 'Programas instalados y actualizaciones'; Code = $AppScanCode }) -OnDone { Set-AppBadges }
}
function Set-AppBadges {
    $ni = 0; $nu = 0
    foreach ($a in $Apps) {
        $inst = (@($sync.WgIds) -contains $a.Id) -or [bool](@($sync.InstNames) | Where-Object { $_ -match $a.Match } | Select-Object -First 1)
        $upd  = $inst -and ("$($sync.WgUpgrade)" -match ('\s' + [regex]::Escape($a.Id) + '\s'))
        $sync.AppState[$a.Id] = if ($upd) { 'update' } elseif ($inst) { 'installed' } else { '' }
        if ($inst) { $ni++ }
        if ($upd) { $nu++ }
        $b1 = $sync.Window.FindName("badge_$($a.Key)");  if ($b1) { $b1.Visibility = if ($inst) { 'Visible' } else { 'Collapsed' } }
        $b2 = $sync.Window.FindName("badge2_$($a.Key)"); if ($b2) { $b2.Visibility = if ($upd) { 'Visible' } else { 'Collapsed' } }
    }
    $txt = "$ni de $($Apps.Count) programas de la lista ya est" + [char]0xE1 + "n instalados"
    if ($nu) { $txt += " ($nu con actualizaci" + [char]0xF3 + "n: pulsa 'Actualizar todo')" }
    $sync.Window.FindName('appsSummary').Text = $txt + '.'
    $sync.AppsLoaded = $true
}

$W.FindName('btnInstall').Add_Click({
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) { [System.Windows.MessageBox]::Show('winget no esta disponible. Instala "Instalador de aplicacion" desde Microsoft Store.', $AppName) | Out-Null; return }
    $sel = @($Apps | Where-Object { $sync.AppChecks[$_.Key].IsChecked })
    if ($sel.Count -eq 0) { [System.Windows.MessageBox]::Show('No has marcado ningun programa.', $AppName) | Out-Null; return }
    $rows = @($sel | ForEach-Object { @{ Title = $_.Name; Desc = "winget: $([Security.SecurityElement]::Escape($_.Id))"; Reboot = $false; Applied = [bool]$sync.AppState[$_.Id] } })
    if (-not (Show-Summary -Heading "Vas a instalar $($sel.Count) programas" -Rows $rows -Note 'Se descargan de la fuente oficial de cada programa. Puede tardar unos minutos; puedes seguir usando PKTools mientras tanto.' -OkText 'Instalar')) { return }
    Start-Work -Title "INSTALANDO $($sel.Count) PROGRAMAS" -Items @($sel | ForEach-Object { @{ Name = $_.Name; Code = (Get-WingetCode $_.Id $_.Name) } }) -OnDone {
        foreach ($c in $sync.AppChecks.Values) { $c.IsChecked = $false }
        Write-Log "=== INSTALACION TERMINADA ==="
        Update-AppState
    }
})

$W.FindName('btnUpgrade').Add_Click({
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) { return }
    $r = [System.Windows.MessageBox]::Show('Se actualizaran todos los programas que winget sepa actualizar. Puede tardar varios minutos. Continuar?', $AppName, 'YesNo', 'Question')
    if ("$r" -ne 'Yes') { return }
    Start-Work -Title 'ACTUALIZANDO PROGRAMAS' -Items @(@{ Name = 'winget upgrade --all'; Code = '& winget upgrade --all --silent --accept-package-agreements --accept-source-agreements --disable-interactivity | Out-Null; Write-Log "   Terminado (codigo $LASTEXITCODE)"' }) -OnDone { Update-AppState }
})

# ---------- Funciones de Windows ----------
$FeatTpl = @'
try {{ {0} -FeatureName '{1}' -ErrorAction Stop | Out-Null; Write-Log '   [OK] {1}' }} catch {{ Write-Log "   [!!] {1}: $($_.Exception.Message)" }}
'@
function Update-FeatState {
    foreach ($ft in $Features) { $sync.Window.FindName("feat_$($ft.Id)").IsEnabled = $false }
    Start-Work -Title 'REVISANDO FUNCIONES DE WINDOWS' -Items @(@{ Name = 'Estado de las funciones'; Code = $FeatScanCode }) -OnDone { Set-FeatSwitches }
}
function Set-FeatSwitches {
    $on = 0; $pend = 0
    foreach ($ft in $Features) {
        $states = @($ft.Names | ForEach-Object { "$($sync.FeatState[$_])" })
        $chk  = $sync.Window.FindName("feat_$($ft.Id)")
        $card = $sync.Window.FindName("card_f_$($ft.Id)")
        if (($states -contains 'NoDisponible') -or -not $states[0]) { $chk.IsChecked = $false; $chk.IsEnabled = $false; $card.Opacity = 0.45; continue }
        $isOn = -not ($states | Where-Object { $_ -notmatch '^Enable' })
        $chk.IsChecked = $isOn; $chk.IsEnabled = $true; $card.Opacity = 1
        $card.BorderBrush = if ($isOn) { Get-Brush '#7E3FD0' } else { Get-Brush '#262236' }
        if ($isOn) { $on++ }
        if ($states | Where-Object { $_ -match 'Pending' }) { $pend++ }
    }
    $txt = "$on de $($Features.Count) activadas."
    if ($pend) { $txt += ' Hay cambios pendientes: reinicia el PC para terminarlos.' }
    $sync.Window.FindName('featSummary').Text = $txt
    $sync.FeatLoaded = $true
}
function Invoke-FeatToggle($chk) {
    $ft = $Features | Where-Object Id -eq $chk.Tag.Substring(2)
    $want = [bool]$chk.IsChecked
    $verb = if ($want) { 'Activar' } else { 'Desactivar' }
    $tname = [System.Net.WebUtility]::HtmlDecode($ft.Title)
    $r = [System.Windows.MessageBox]::Show("$verb $tname ? Hara falta reiniciar el PC para terminar.", $AppName, 'YesNo', 'Question')
    if ("$r" -ne 'Yes') { $chk.IsChecked = -not $want; return }
    $cmd = if ($want) { 'Enable-WindowsOptionalFeature -Online -All -NoRestart' } else { 'Disable-WindowsOptionalFeature -Online -NoRestart' }
    $code = (($ft.Names | ForEach-Object { $FeatTpl -f $cmd, $_ }) -join "`n") + "`nWrite-Log '   Reinicia el PC para terminar.'"
    Start-Work -Title ("$verb $tname").ToUpper() -Items @(@{ Name = "$verb $tname"; Code = $code }) -OnDone { $sync.FeatLoaded = $false; Update-FeatState }
}
foreach ($ft in $Features) {
    $fc = $W.FindName("feat_$($ft.Id)")
    $fc.IsEnabled = $false
    $fc.Add_Click({ Invoke-FeatToggle $this })
    $W.FindName("card_f_$($ft.Id)").Add_MouseLeftButtonUp({
        $c = $sync.Window.FindName("feat_$($this.Tag.Substring(2))")
        if ($c.IsEnabled -and -not $sync.JobRunning) { $c.IsChecked = -not $c.IsChecked; Invoke-FeatToggle $c }
    })
}

# ---------- Exportar / importar configuracion ----------
function Export-PKConfig {
    $applied = Get-AppliedMap
    $ids = @($Tweaks | Where-Object { $_.Id -ne 'RestorePoint' -and ($applied[$_.Id] -or $sync.Checks[$_.Id].IsChecked) } | ForEach-Object Id)
    $pf = [ordered]@{}
    foreach ($p in $Prefs) { try { $pf[$p.Id] = [bool](& $p.Get) } catch {} }
    $progs = @($Apps | Where-Object { $sync.AppState[$_.Id] -or $sync.AppChecks[$_.Key].IsChecked } | ForEach-Object Id)
    $dlg = New-Object Microsoft.Win32.SaveFileDialog
    $dlg.Filter = 'Configuracion de PKTools (*.pktools.json)|*.pktools.json'
    $dlg.FileName = 'mi-pc.pktools.json'
    $dlg.InitialDirectory = [Environment]::GetFolderPath('MyDocuments')
    if (-not $dlg.ShowDialog($sync.Window)) { return }
    $cfg = [ordered]@{ PKTools = $AppVersion; Creado = (Get-Date -Format 'yyyy-MM-dd HH:mm'); Ajustes = $ids; Preferencias = $pf; Programas = $progs }
    [IO.File]::WriteAllText($dlg.FileName, ($cfg | ConvertTo-Json -Depth 4), (New-Object Text.UTF8Encoding $false))
    Write-Log ">> Configuracion exportada: $($dlg.FileName)"
    Write-Log "   $($ids.Count) ajustes, $($pf.Count) preferencias, $($progs.Count) programas"
    if (-not $sync.AppsLoaded) { Write-Log "   Consejo: abre antes la pagina Programas para incluir los que ya tienes instalados." }
}

function Import-PKConfig {
    $dlg = New-Object Microsoft.Win32.OpenFileDialog
    $dlg.Filter = 'Configuracion de PKTools (*.pktools.json)|*.pktools.json|JSON (*.json)|*.json'
    $dlg.InitialDirectory = [Environment]::GetFolderPath('MyDocuments')
    if (-not $dlg.ShowDialog($sync.Window)) { return }
    try { $cfg = Get-Content $dlg.FileName -Raw | ConvertFrom-Json -ErrorAction Stop }
    catch { [System.Windows.MessageBox]::Show('El archivo no es una configuracion valida de PKTools.', $AppName) | Out-Null; return }
    $plan = Get-ConfigPlan $cfg
    $total = $plan.Tweaks.Count + $plan.Prefs.Count + $plan.Apps.Count
    if (-not $total) { [System.Windows.MessageBox]::Show('Este PC ya tiene todo lo que pide el archivo.', $AppName) | Out-Null; return }
    $rows = @()
    $rows += @($plan.Tweaks | ForEach-Object { @{ Title = $_.Title; Desc = $_.Desc; Reboot = ($TweakReboot -contains $_.Id); Applied = $false } })
    foreach ($k in $plan.Prefs.Keys) {
        $def = $Prefs | Where-Object Id -eq $k
        $estado = if ($plan.Prefs[$k]) { 'activar' } else { 'desactivar' }
        $rows += @{ Title = "Preferencia: $($def.Title)"; Desc = "Se va a $estado al momento."; Reboot = $false; Applied = $false }
    }
    $rows += @($plan.Apps | ForEach-Object { @{ Title = "Instalar $($_.Name)"; Desc = "winget: $([Security.SecurityElement]::Escape($_.Id))"; Reboot = $false; Applied = [bool]$sync.AppState[$_.Id] } })
    if (-not (Show-Summary -Heading "Importar: $total cambios" -Rows $rows -Note 'Antes de los ajustes se crea un punto de restauraci&#243;n. Lo que este PC ya tiene no se toca.' -OkText 'Importar')) { return }
    foreach ($k in $plan.Prefs.Keys) {
        $def = $Prefs | Where-Object Id -eq $k
        try { & $def.Set $plan.Prefs[$k]; $ctl = $sync.Prefs["p_$k"].Ctl; $ctl.IsChecked = $plan.Prefs[$k]; Set-CardState $ctl } catch {}
        Write-Log ">> Preferencia $k aplicada"
    }
    $items = @()
    if ($plan.Tweaks.Count) {
        $items += @{ Name = 'Punto de restauracion'; Code = 'New-RestorePoint' }
        $items += @($plan.Tweaks | ForEach-Object { @{ Name = $_.Name; Code = $_.Run.ToString() } })
    }
    if ($plan.Apps.Count -and (Get-Command winget -ErrorAction SilentlyContinue)) { $items += @($plan.Apps | ForEach-Object { @{ Name = $_.Name; Code = (Get-WingetCode $_.Id $_.Name) } }) }
    elseif ($plan.Apps.Count) { Write-Log '   [!!] winget no esta disponible: no se instalan los programas' }
    if (-not $items.Count) { Write-Log '=== IMPORTACION TERMINADA ==='; return }
    $sync.NeedReboot = [bool]($plan.Tweaks | Where-Object { $TweakReboot -contains $_.Id })
    Start-Work -Title 'IMPORTANDO CONFIGURACION' -Items $items -OnDone {
        Update-Applied
        $sync.AppsLoaded = $false
        Write-Log '=== IMPORTACION TERMINADA ==='
        if ($sync.NeedReboot -and $sync.RestoreOk) {
            $r = [System.Windows.MessageBox]::Show("Listo. Algunos cambios necesitan reiniciar el PC.`n`nReiniciar ahora?", $AppName, 'YesNo', 'Information')
            if ("$r" -eq 'Yes') { Restart-Computer -Force }
        }
    }
}

# ---------- Mi equipo ----------
$W.FindName('btnHwRefresh').Add_Click({ Update-Hardware })

# ---------- Arranque ----------
$W.FindName('btnStartupRefresh').Add_Click({ Update-Startup; Write-Log "Lista de arranque actualizada" })
$W.FindName('btnTaskMgr').Add_Click({ Start-Process taskmgr.exe -ArgumentList '/0 /startup' })

# ---------- Herramientas ----------
foreach ($tl in $Tools) {
    $W.FindName("tool_$($tl.Id)").Add_Click({
        $tool = $Tools | Where-Object Id -eq $this.Tag
        if ($tool.UI) { & $tool.Run; return }
        $tname = [System.Net.WebUtility]::HtmlDecode($tool.Title)
        Start-Work -Title $tname.ToUpper() -Items @(@{ Name = $tname; Code = $tool.Run.ToString() }) -OnDone { Update-Applied }
    })
}

# ---------- Version nueva ----------
$W.FindName('btnUpdate').Add_Click({ Start-Process $RepoUrl })

# ---------- Cierre ----------
$W.Add_Closing({
    param($s, $e)
    if ($sync.JobRunning) {
        $r = [System.Windows.MessageBox]::Show('Hay una tarea en marcha. Si cierras ahora puede quedar a medias. Cerrar igualmente?', $AppName, 'YesNo', 'Warning')
        if ("$r" -ne 'Yes') { $e.Cancel = $true }
    }
})
$W.Add_Closed({ $sync.Timer.Stop() })
