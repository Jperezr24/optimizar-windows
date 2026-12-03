# ---------- Tarjetas: resaltar al marcar y clic en toda la tarjeta ----------
function Set-CardState($chk) {
    $card = $sync.Window.FindName("card_$($chk.Tag)")
    if ($card) { $card.BorderBrush = if ($chk.IsChecked) { Get-Brush '#7E3FD0' } else { Get-Brush '#262236' } }
}
function Add-CardBehavior($chk, [switch]$IsPref) {
    $chk.Add_Checked({ Set-CardState $this })
    $chk.Add_Unchecked({ Set-CardState $this })
    $card = $sync.Window.FindName("card_$($chk.Tag)")
    if ($IsPref) {
        $card.Add_MouseLeftButtonUp({
            $c = $sync.Window.FindName("pref_$($this.Tag.Substring(2))")
            $c.IsChecked = -not $c.IsChecked
            Invoke-Pref $c
        })
    } else {
        $card.Add_MouseLeftButtonUp({
            $c = $sync.Prefix[$this.Tag]
            $c.IsChecked = -not $c.IsChecked
        })
    }
}
$sync.Prefix = @{}

$sync.Checks = @{}
foreach ($t in $Tweaks) {
    $c = $W.FindName("chk_$($t.Id)")
    $sync.Checks[$t.Id] = $c
    $sync.Prefix["t_$($t.Id)"] = $c
    Add-CardBehavior $c
    [void]$sync.Search.Add(@{ El = $W.FindName("card_t_$($t.Id)"); Text = "$($t.Name) $([System.Net.WebUtility]::HtmlDecode($t.Title)) $([System.Net.WebUtility]::HtmlDecode($t.Desc))".ToLower() })
}

function Invoke-Pref($c) {
    $entry = $sync.Prefs[$c.Tag]
    $on = [bool]$c.IsChecked
    try {
        & $entry.Def.Set $on
        $estado = if ($on) { 'ACTIVADO' } else { 'DESACTIVADO' }
        Write-Log ">> $([System.Net.WebUtility]::HtmlDecode($entry.Def.Title)): $estado"
        if ($entry.Def.Explorer) { Write-Log "   (se ve tras 'Reiniciar Explorador' o al reiniciar el PC)" }
    } catch { Write-Log "   [!!] Error: $($_.Exception.Message)" }
}
$sync.Prefs = @{}
foreach ($p in $Prefs) {
    $c = $W.FindName("pref_$($p.Id)")
    $sync.Prefs["p_$($p.Id)"] = @{ Def = $p; Ctl = $c }
    try { $c.IsChecked = [bool](& $p.Get) } catch { $c.IsChecked = $false }
    Set-CardState $c
    Add-CardBehavior $c -IsPref
    $c.Add_Click({ Invoke-Pref $this })
    [void]$sync.Search.Add(@{ El = $W.FindName("card_p_$($p.Id)"); Text = "$([System.Net.WebUtility]::HtmlDecode($p.Title)) $([System.Net.WebUtility]::HtmlDecode($p.Desc))".ToLower() })
}

$sync.AppChecks = @{}
foreach ($a in $Apps) {
    $c = $W.FindName("app_$($a.Key.Substring(2))")
    $sync.AppChecks[$a.Key] = $c
    $sync.Prefix[$a.Key] = $c
    Add-CardBehavior $c
    [void]$sync.Search.Add(@{ El = $W.FindName("card_$($a.Key)"); Text = "$($a.Name) $($a.Cat) $($a.Id)".ToLower() })
}

# ---------- Navegacion ----------
$sync.PageNames = 'Home','Tweaks','Prefs','Startup','Apps','Features','Tools','Hw','Log'
function Set-Page($name) {
    foreach ($p in $sync.PageNames) {
        $sync.Window.FindName("page_$p").Visibility = if ($p -eq $name) { 'Visible' } else { 'Collapsed' }
        $bar = $sync.Window.FindName("bar_$p")
        if ($bar) { $bar.Visibility = if ($p -eq $name) { 'Visible' } else { 'Collapsed' } }
    }
    $sync.Window.FindName("nav_$name").IsChecked = $true
    if ($name -eq 'Hw' -and -not $sync.HwLoaded) { Update-Hardware }
    if ($name -eq 'Startup' -and -not $sync.StartupLoaded) { Update-Startup }
    if ($name -eq 'Apps' -and -not $sync.IconsLoaded) { Show-AppIcons }
    if ($name -eq 'Apps' -and -not $sync.AppsLoaded -and -not $sync.JobRunning) { Update-AppState }
    if ($name -eq 'Features' -and -not $sync.FeatLoaded -and -not $sync.JobRunning) { Update-FeatState }
}

# ---------- Logos de los programas ----------
# Se cargan al abrir Programas por primera vez. Si un logo no carga (sin internet, o no existe),
# se ve el icono de su categoria. La descarga es asincrona: la ventana no se para.
$sync.IconGlyph = @{}
function Show-AppIcons {
    $sync.IconsLoaded = $true
    $localDir = if ($LocalScript) { Join-Path (Split-Path $LocalScript -Parent) 'icons' } else { $null }
    foreach ($a in $Apps) {
        $img   = $sync.Window.FindName("img_$($a.Key)")
        $glyph = $sync.Window.FindName("glyph_$($a.Key)")
        if (-not $img) { continue }
        $file  = Get-IconName $a.Id
        $local = if ($localDir) { Join-Path $localDir $file } else { $null }
        try {
            $bmp = New-Object System.Windows.Media.Imaging.BitmapImage
            $bmp.BeginInit()
            if ($local -and (Test-Path $local)) { $bmp.UriSource = [uri]$local; $bmp.CacheOption = 'OnLoad' }
            else { $bmp.UriSource = [uri]($IconBase + [uri]::EscapeDataString($file)) }
            $bmp.DecodePixelWidth = 64
            $bmp.EndInit()
            $sync.IconGlyph[$bmp] = $glyph
            $bmp.Add_DownloadFailed({ $g = $sync.IconGlyph[$this]; if ($g) { $g.Visibility = 'Visible' } })
            $bmp.Add_DecodeFailed({ $g = $sync.IconGlyph[$this]; if ($g) { $g.Visibility = 'Visible' } })
            $img.Source = $bmp
        } catch { $glyph.Visibility = 'Visible' }
    }
}

# ---------- Arranque ----------
$sync.StartupSearch = New-Object System.Collections.ArrayList
function Invoke-StartupToggle($chk) {
    $en = $sync.Startup[[int]$chk.Tag]
    $on = [bool]$chk.IsChecked
    Set-StartupEntry $en $on
    $on = [bool]$en.Enabled; $chk.IsChecked = $on
    $estado = if ($on) { 'ACTIVADO' } else { 'DESACTIVADO' }
    Write-Log ">> Arranque de '$($en.Name)': $estado"
    $chk.Parent.Parent.BorderBrush = if ($on) { Get-Brush '#7E3FD0' } else { Get-Brush '#262236' }
}
function Update-Startup {
    $grid = $sync.Window.FindName('startupGrid')
    $grid.Children.Clear()
    $sync.StartupSearch.Clear()
    $sync.Startup = @(Get-StartupEntries)
    $ns = 'xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"'
    for ($n = 0; $n -lt $sync.Startup.Count; $n++) {
        $e = $sync.Startup[$n]
        $hint = ($StartupHints | Where-Object { $e.Name -match $_.Rx -or $e.Cmd -match $_.Rx } | Select-Object -First 1).Hint
        $exe = if ($e.Cmd -match '"([^"]+)"') { $Matches[1] } else { ($e.Cmd -split ' ')[0] }
        if (-not $hint) {
            $hint = switch ($e.Kind) {
                'Task'  { 'Tarea programada &#183; ' + [System.Security.SecurityElement]::Escape($exe) }
                'Store' { 'App de la Microsoft Store' }
                default { [System.Security.SecurityElement]::Escape($exe) }
            }
        }
        $title = [System.Security.SecurityElement]::Escape($e.Name)
        $x = "<Border $ns Style=`"{DynamicResource Card}`"><Grid><Grid.ColumnDefinitions><ColumnDefinition Width=`"Auto`"/><ColumnDefinition Width=`"*`"/><ColumnDefinition Width=`"Auto`"/></Grid.ColumnDefinitions>" +
             "<Border Style=`"{DynamicResource Bubble}`"><TextBlock Text=`"&#x$($I.Rocket);`" Style=`"{DynamicResource Icon}`"/></Border>" +
             "<StackPanel Grid.Column=`"1`" Margin=`"14,0,12,0`" VerticalAlignment=`"Center`"><TextBlock Text=`"$title`" Style=`"{DynamicResource CardTitle}`" TextTrimming=`"CharacterEllipsis`"/><TextBlock Text=`"$hint`" Style=`"{DynamicResource CardDesc}`"/></StackPanel>" +
             "<CheckBox Grid.Column=`"2`" Tag=`"$n`" Style=`"{DynamicResource Switch}`" VerticalAlignment=`"Center`"/></Grid></Border>"
        $card = [Windows.Markup.XamlReader]::Parse($x)
        $chk = $card.Child.Children[2]
        $chk.IsChecked = $e.Enabled
        $card.BorderBrush = if ($e.Enabled) { Get-Brush '#7E3FD0' } else { Get-Brush '#262236' }
        $chk.Add_Click({ Invoke-StartupToggle $this })
        $card.Add_MouseLeftButtonUp({ $c = $this.Child.Children[2]; $c.IsChecked = -not $c.IsChecked; Invoke-StartupToggle $c })
        [void]$grid.Children.Add($card)
        [void]$sync.StartupSearch.Add(@{ El = $card; Text = "$($e.Name) $($e.Cmd) arranque inicio".ToLower() })
    }
    $act = @($sync.Startup | Where-Object Enabled).Count
    $sync.Status.Text = "$act de $($sync.Startup.Count) programas arrancan con Windows"
    $sync.StartupLoaded = $true
}
foreach ($p in $sync.PageNames) { $W.FindName("nav_$p").Add_Checked({ Set-Page $this.Tag }) }

# ---------- Diagnostico ----------
function Set-Dot($el, $state) {
    $el.Fill = switch ($state) { 'ok' { Get-Brush $Pal.Ok } 'warn' { Get-Brush $Pal.Warn } default { Get-Brush $Pal.Info } }
}
function Update-Hardware {
    $sync.Status.Text = 'Revisando el equipo...'; Update-UI
    $h = Get-HwInfo
    $sync.Hw = $h
    foreach ($k in $h.Keys) {
        $val  = [System.Net.WebUtility]::HtmlDecode("$($h[$k].Val)")
        $hint = [System.Net.WebUtility]::HtmlDecode("$($h[$k].Hint)")
        $v = $sync.Window.FindName("hwval_$k"); if ($v) { $v.Text = $val }
        $t = $sync.Window.FindName("hwhint_$k"); if ($t) { $t.Text = $hint }
        $d = $sync.Window.FindName("hwdot_$k"); if ($d) { Set-Dot $d $h[$k].State }
        $sv = $sync.Window.FindName("sval_$k"); if ($sv) { $sv.Text = $val }
        $sd = $sync.Window.FindName("sdot_$k"); if ($sd) { Set-Dot $sd $h[$k].State }
    }
    $warns = @($h.Keys | Where-Object { $h[$_].State -eq 'warn' })
    $sync.Window.FindName('homeHint').Text = switch ($warns.Count) {
        0       { 'Todo en orden.' }
        1       { "Hay 1 cosa que se puede mejorar: mira 'Mi equipo'." }
        default { "Hay $_ cosas que se pueden mejorar: mira 'Mi equipo'." }
    }
    $sync.HwLoaded = $true
    $sync.Status.Text = 'Listo'
}

# ---------- Buscador ----------
$W.FindName('txtSearch').Add_TextChanged({
    $q = $this.Text.Trim().ToLower()
    $sync.Window.FindName('searchHint').Visibility = if ($q) { 'Collapsed' } else { 'Visible' }
    foreach ($s in @($sync.Search) + @($sync.StartupSearch)) { $s.El.Visibility = if (-not $q -or $s.Text.Contains($q)) { 'Visible' } else { 'Collapsed' } }
    if ($q -and $sync.Window.FindName('page_Home').Visibility -eq 'Visible') { Set-Page 'Tweaks' }
})

# ---------- Estado "Aplicado" ----------
function Update-Applied {
    $map = Get-AppliedMap
    $done = 0; $testable = 0
    foreach ($t in $Tweaks) {
        if ($TweakTests[$t.Id]) { $testable++ }
        $applied = [bool]$map[$t.Id]
        if ($applied) { $done++ }
        $sync.Applied[$t.Id] = $applied
        $b = $sync.Window.FindName("badge_t_$($t.Id)")
        if ($b) { $b.Visibility = if ($applied) { 'Visible' } else { 'Collapsed' } }
    }
    $sync.Window.FindName('appliedSummary').Text = "$done de $testable ajustes comprobables ya est" + [char]0xE1 + "n aplicados en este PC."
}
# Marca solo los ajustes pendientes de una lista (y el punto de restauracion si hay alguno)
function Select-Pending {
    param([string[]]$ids)
    $pending = @($ids | Where-Object { $_ -ne 'RestorePoint' -and -not $sync.Applied[$_] })
    foreach ($t in $Tweaks) { $sync.Checks[$t.Id].IsChecked = ($pending -contains $t.Id) }
    if ($pending.Count) { $sync.Checks['RestorePoint'].IsChecked = $true }
    return $pending.Count
}

# ---------- Perfiles ----------
foreach ($pr in $Profiles) {
    $W.FindName("prof_$($pr.Id)").Add_Click({
        $prof = $Profiles | Where-Object Id -eq $this.Tag
        $cnt = Select-Pending $prof.Ids
        if ($cnt) { Write-Log "Perfil '$($prof.Title)': $cnt ajustes pendientes marcados. Revisa y pulsa Aplicar." }
        else { Write-Log "Perfil '$($prof.Title)': ya tienes todo aplicado." }
        Set-Page 'Tweaks'
    })
}

# ---------- Bloqueo mientras trabaja ----------
$sync.Buttons = @(@('btnApply','btnUndo','btnSelRec','btnSelNone','btnExplorer','btnInstall','btnUpgrade','btnHwRefresh','btnStartupRefresh') | ForEach-Object { $W.FindName($_) }) +
                @($Tools | ForEach-Object { $W.FindName("tool_$($_.Id)") })
function Set-Busy {
    param([bool]$busy)
    foreach ($b in $sync.Buttons) { if ($b) { $b.IsEnabled = -not $busy } }
    $sync.Window.Cursor = if ($busy) { [System.Windows.Input.Cursors]::AppStarting } else { $null }
}

# ---------- Trabajo en segundo plano ----------
# Las tareas largas se ejecutan en otro hilo (runspace) para que la ventana no se congele.
# Ese hilo recibe el texto de las funciones y del codigo de cada paso, nunca objetos de este hilo.
$WorkerFns = 'Write-Log','Set-Reg','Remove-Reg','Get-Reg','Test-Laptop','New-RestorePoint','Remove-Apps','Read-RegBackup','Write-RegBackup','Save-RegBackup','Restore-RegBackup'
$sync.Prelude = "Add-Type -AssemblyName PresentationFramework`nfunction Update-UI {}`n" +
    (($WorkerFns | ForEach-Object { "function $_ {`n" + (Get-Item "function:$_").ScriptBlock.ToString() + "`n}" }) -join "`n")

function Start-Work {
    param([string]$Title, [object[]]$Items, [scriptblock]$OnDone)
    if ($sync.JobRunning) { [System.Windows.MessageBox]::Show('Espera a que termine la tarea actual.', $AppName) | Out-Null; return }
    $sync.JobTotal = @($Items).Count; $sync.JobCount = 0; $sync.JobFinished = $false; $sync.JobRunning = $true
    $sync.RestoreOk = $true; $sync.OnDone = $OnDone
    Write-Log "=== $Title ($(Get-Date -Format 'dd/MM/yyyy HH:mm')) ==="
    Set-Busy $true
    $sync.Window.FindName('progFill').Width = 0
    $sync.Window.FindName('progBox').Visibility = 'Visible'
    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
    foreach ($v in 'sync','logFile','AppName','CDM','ADV','AdsKeys','DrsDir','BackupDir','RegBackupFile') { $rs.SessionStateProxy.SetVariable($v, (Get-Variable $v -ValueOnly)) }
    $rs.SessionStateProxy.SetVariable('WorkItems', @($Items | ForEach-Object { @{ Name = "$($_.Name)"; Code = "$($_.Code)" } }))
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    [void]$ps.AddScript($sync.Prelude + @'

foreach ($wi in $WorkItems) {
    Write-Log ">> $($wi.Name)"
    try { & ([scriptblock]::Create($wi.Code)) | Out-Null } catch { Write-Log "   [!!] Error: $($_.Exception.Message)" }
    $sync.JobCount++
    if (-not $sync.RestoreOk) { Write-Log "Cancelado: no se pudo crear el punto de restauracion."; break }
}
$sync.JobFinished = $true
'@)
    $sync.Job = @{ PS = $ps; RS = $rs; Handle = $ps.BeginInvoke() }
}

# El temporizador vuelca el registro en pantalla, mueve la barra de progreso y cierra la tarea al acabar
function Invoke-Tick {
    $m = $null; $sb = New-Object System.Text.StringBuilder; $last = ''
    while ($sync.Queue.TryDequeue([ref]$m)) { [void]$sb.AppendLine($m); if ("$m".Trim()) { $last = "$m".Trim() } }
    if ($sb.Length) { $sync.Log.AppendText($sb.ToString()); $sync.Log.ScrollToEnd(); if ($last) { $sync.Status.Text = $last } }
    if ($sync.UpdTask -and $sync.UpdTask.IsCompleted) {
        $task = $sync.UpdTask; $sync.UpdTask = $null
        if (-not $task.IsFaulted -and -not $task.IsCanceled) {
            $remote = [regex]::Match($task.Result, "AppVersion\s*=\s*'([\d\.]+)'").Groups[1].Value
            try {
                if ($remote -and ([version]$remote -gt [version]$AppVersion)) {
                    $sync.Window.FindName('updTitle').Text = "Hay una versi" + [char]0xF3 + "n nueva de ${AppName}: $remote (tienes la $AppVersion)"
                    $sync.Window.FindName('updBanner').Visibility = 'Visible'
                    Write-Log "Hay una version nueva de $AppName disponible: $remote"
                }
            } catch {}
        }
    }
    if ($sync.JobRunning) {
        $pct = if ($sync.JobTotal) { [math]::Min([double]1.0, [double]$sync.JobCount / [double]$sync.JobTotal) } else { 0.0 }
        $sync.Window.FindName('progFill').Width = 300 * $pct
        if ($sync.JobFinished -or $sync.Job.Handle.IsCompleted) {
            try { $sync.Job.PS.EndInvoke($sync.Job.Handle) | Out-Null } catch { Write-Log "   [!!] $($_.Exception.Message)" }
            foreach ($er in $sync.Job.PS.Streams.Error) { Write-Log "   [!!] $er" }
            $sync.Job.PS.Dispose(); $sync.Job.RS.Dispose()
            $sync.JobRunning = $false
            $sync.Window.FindName('progBox').Visibility = 'Collapsed'
            Set-Busy $false
            if ($sync.OnDone) { $cb = $sync.OnDone; $sync.OnDone = $null; & $cb }
        }
    }
}
$sync.Timer = New-Object System.Windows.Threading.DispatcherTimer
$sync.Timer.Interval = [TimeSpan]::FromMilliseconds(120)
$sync.Timer.Add_Tick({ Invoke-Tick })

# ---------- Ventana de resumen ----------
function Show-Summary {
    param([string]$Heading, [object[]]$Rows, [string]$Note, [string]$NoteColor = '#9A95AD', [string]$OkText = 'Aplicar')
    $rowsXaml = ($Rows | ForEach-Object {
        $chips = ''
        if ($_.Reboot)  { $chips += '<Border Background="#3A2A0E" CornerRadius="5" Padding="6,1" Margin="8,0,0,0" VerticalAlignment="Center"><TextBlock Text="REINICIO" Foreground="#F59E0B" FontSize="10" FontWeight="Bold"/></Border>' }
        if ($_.Applied) { $chips += '<Border Background="#12352A" CornerRadius="5" Padding="6,1" Margin="8,0,0,0" VerticalAlignment="Center"><TextBlock Text="YA APLICADO" Foreground="#34D399" FontSize="10" FontWeight="Bold"/></Border>' }
        "<StackPanel Margin=`"0,0,0,12`"><StackPanel Orientation=`"Horizontal`"><TextBlock Text=`"&#x2022;  $($_.Title)`" Foreground=`"#F4F1FA`" FontWeight=`"SemiBold`" FontSize=`"13`"/>$chips</StackPanel><TextBlock Text=`"$($_.Desc)`" Foreground=`"#9A95AD`" FontSize=`"12`" TextWrapping=`"Wrap`" Margin=`"14,2,0,0`"/></StackPanel>"
    }) -join ''
    [xml]$dx = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="$AppName" Width="600" SizeToContent="Height" WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        ResizeMode="NoResize" WindowStartupLocation="CenterOwner" ShowInTaskbar="False" FontFamily="Segoe UI Variable Text, Segoe UI">
  <Border Background="#15131D" BorderBrush="#3A2D5C" BorderThickness="1" CornerRadius="16" Padding="26,22">
    <DockPanel>
      <TextBlock DockPanel.Dock="Top" Text="$Heading" FontSize="20" FontWeight="SemiBold" Foreground="#F4F1FA" Margin="0,0,0,16"/>
      <StackPanel DockPanel.Dock="Bottom">
        <TextBlock Text="$Note" Foreground="$NoteColor" FontSize="12" TextWrapping="Wrap" Margin="0,6,0,18"/>
        <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
          <Button x:Name="dlgCancel" Content="Cancelar" IsCancel="True"/>
          <Button x:Name="dlgOk" Content="$OkText" Style="{DynamicResource Primary}" Margin="0" IsDefault="True"/>
        </StackPanel>
      </StackPanel>
      <ScrollViewer VerticalScrollBarVisibility="Auto" MaxHeight="400"><StackPanel>$rowsXaml</StackPanel></ScrollViewer>
    </DockPanel>
  </Border>
</Window>
"@
    $dlg = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $dx))
    $dlg.Resources.MergedDictionaries.Add($sync.Window.Resources)
    $dlg.Owner = $sync.Window
    $sync.Dlg = $dlg; $sync.DlgOk = $false
    $dlg.FindName('dlgOk').Add_Click({ $sync.DlgOk = $true; $sync.Dlg.Close() })
    $dlg.Add_MouseLeftButtonDown({ try { $this.DragMove() } catch {} })
    [void]$dlg.ShowDialog()
    return [bool]$sync.DlgOk
}
