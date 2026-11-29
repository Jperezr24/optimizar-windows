# ============================================================
#  Optimizar Windows - limpieza segura con ventana de casillas
#
#  Uso desde internet (PowerShell):
#      irm <URL-del-script> | iex
#  Uso local: doble clic en Optimizar-Windows.bat
#
#  - Pide administrador solo
#  - Crea punto de restauracion antes de tocar nada
#  - No desinstala Edge ni toca Windows Update ni el antivirus
# ============================================================

& {

# >>> Cambia esta direccion por la de tu archivo en GitHub (boton "Raw") <<<
$ScriptUrl = 'https://raw.githubusercontent.com/Jperezr24/optimizar-windows/main/Optimizar-Windows.ps1'

# ---------- Administrador + Windows PowerShell 5.1 ----------
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin -or $PSVersionTable.PSEdition -eq 'Core') {
    if ($PSCommandPath) {
        $relaunch = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
    } else {
        $relaunch = "-NoProfile -ExecutionPolicy Bypass -Command `"irm '$ScriptUrl' | iex`""
    }
    Write-Host "Abriendo Optimizar Windows como administrador..." -ForegroundColor Cyan
    try { Start-Process powershell.exe -Verb RunAs -ArgumentList $relaunch -ErrorAction Stop }
    catch { Write-Host "Se necesitan permisos de administrador para continuar." -ForegroundColor Red }
    return
}

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

$sync = @{ RestoreOk = $true }
$logFile = Join-Path ([Environment]::GetFolderPath('MyDocuments')) ("Optimizar-Windows-log-{0}.txt" -f (Get-Date -Format 'yyyyMMdd-HHmmss'))

# ---------- Utilidades ----------
function Update-UI {
    $sync.Window.Dispatcher.Invoke([Action]{}, [System.Windows.Threading.DispatcherPriority]::Background)
}
function Write-Log([string]$msg) {
    $sync.Log.AppendText("$msg`r`n")
    $sync.Log.ScrollToEnd()
    try { Add-Content -Path $logFile -Value $msg -ErrorAction Stop } catch {}
    Update-UI
}
function Set-Reg($path, $name, $value, $type = 'DWord') {
    try {
        if (-not (Test-Path $path)) { New-Item -Path $path -Force -ErrorAction Stop | Out-Null }
        Set-ItemProperty -Path $path -Name $name -Value $value -Type $type -ErrorAction Stop
    } catch {
        Write-Log "   [!!] No se pudo cambiar $name : $($_.Exception.Message)"
    }
}
function Remove-Apps([string[]]$names) {
    foreach ($n in $names) {
        Get-AppxPackage -AllUsers -Name $n -ErrorAction SilentlyContinue | ForEach-Object {
            $p = $_
            try { $p | Remove-AppxPackage -AllUsers -ErrorAction Stop; Write-Log "   [OK] Quitada: $($p.Name)" }
            catch {
                try { $p | Remove-AppxPackage -ErrorAction Stop; Write-Log "   [OK] Quitada: $($p.Name)" }
                catch { Write-Log "   [!!] No se pudo quitar $($p.Name)" }
            }
        }
        Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue | Where-Object DisplayName -like $n | ForEach-Object {
            try { Remove-AppxProvisionedPackage -Online -PackageName $_.PackageName -ErrorAction Stop | Out-Null } catch {}
        }
    }
}

# ---------- Lista de ajustes ----------
# Label/Tip admiten entidades XML para acentos (&#225; = a con tilde, &#243; = o con tilde...)
$Tweaks = @(
    [pscustomobject]@{ Id='RestorePoint'; Group='Seguridad'; Rec=$true; Name='Punto de restauracion'
        Label='Crear punto de restauraci&#243;n (muy recomendado)'
        Tip='Guarda una copia de la configuraci&#243;n de Windows para poder deshacer todo.'
        Run={
            try {
                Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction Stop
                $k = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'
                Set-Reg $k 'SystemRestorePointCreationFrequency' 0
                Checkpoint-Computer -Description 'Antes de Optimizar-Windows' -RestorePointType MODIFY_SETTINGS -ErrorAction Stop
                Remove-ItemProperty -Path $k -Name 'SystemRestorePointCreationFrequency' -ErrorAction SilentlyContinue
                Write-Log "   [OK] Punto 'Antes de Optimizar-Windows' creado"
            } catch {
                Write-Log "   [!!] No se pudo crear: $($_.Exception.Message)"
                $r = [System.Windows.MessageBox]::Show('No se pudo crear el punto de restauracion. Continuar igualmente?', 'Optimizar Windows', 'YesNo', 'Warning')
                if ($r -ne 'Yes') { $sync.RestoreOk = $false }
            }
        } }

    [pscustomobject]@{ Id='Bloat'; Group='Limpieza'; Rec=$true; Name='Apps de relleno'
        Label='Quitar apps de relleno'
        Tip='Noticias, Tiempo, Solitario, Clipchamp, Power Automate, Teams, nuevo Outlook, To Do, Dev Home, Feedback Hub, Consejos, Skype, Candy Crush, TikTok... (se reinstalan desde Microsoft Store)'
        Run={
            Remove-Apps @('Microsoft.BingNews','Microsoft.BingWeather','Microsoft.BingSearch',
                'Microsoft.MicrosoftSolitaireCollection','Clipchamp.Clipchamp','Microsoft.PowerAutomateDesktop',
                'MSTeams','MicrosoftTeams','Microsoft.OutlookForWindows','Microsoft.Todos','Microsoft.Windows.DevHome',
                'Microsoft.WindowsFeedbackHub','Microsoft.Getstarted','Microsoft.MicrosoftOfficeHub','Microsoft.People',
                'Microsoft.ZuneVideo','Microsoft.MixedReality.Portal','Microsoft.SkypeApp','Microsoft.549981C3F5F10',
                'Microsoft.WindowsMaps','*CandyCrush*','*king.com*','*TikTok*','*Instagram*','*Facebook*',
                '*Disney*','*LinkedIn*','*AmazonPrimeVideo*','*BytedancePte*')
        } }

    [pscustomobject]@{ Id='Copilot'; Group='Limpieza'; Rec=$false; Name='Copilot'
        Label='Quitar Copilot (IA de Windows)'
        Tip='Desinstala la app de Copilot y lo desactiva por directiva.'
        Run={
            Remove-Apps @('*Copilot*')
            Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot' 'TurnOffWindowsCopilot' 1
            Set-Reg 'HKCU:\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot' 'TurnOffWindowsCopilot' 1
        } }

    [pscustomobject]@{ Id='Temp'; Group='Limpieza'; Rec=$true; Name='Archivos temporales'
        Label='Borrar archivos temporales'
        Tip='Vac&#237;a las carpetas TEMP del usuario y de Windows. Lo que est&#233; en uso se queda.'
        Run={
            $antes = 0; $despues = 0
            foreach ($d in @($env:TEMP, "$env:SystemRoot\Temp")) {
                if (Test-Path $d) {
                    $antes += (Get-ChildItem $d -Recurse -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
                    Get-ChildItem $d -Force -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
                    $despues += (Get-ChildItem $d -Recurse -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
                }
            }
            Write-Log ("   [OK] Liberados {0:N0} MB" -f (($antes - $despues) / 1MB))
        } }

    [pscustomobject]@{ Id='Ads'; Group='Privacidad y anuncios'; Rec=$true; Name='Publicidad'
        Label='Quitar publicidad y sugerencias'
        Tip='Apps recomendadas en Inicio, consejos, notificaciones de Microsoft, apps patrocinadas, anuncios de OneDrive en el Explorador.'
        Run={
            $cdm = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'
            foreach ($n in 'SubscribedContent-338388Enabled','SubscribedContent-338389Enabled','SubscribedContent-338393Enabled',
                           'SubscribedContent-353694Enabled','SubscribedContent-353696Enabled','SubscribedContent-310093Enabled',
                           'SubscribedContent-338387Enabled','SystemPaneSuggestionsEnabled','SoftLandingEnabled',
                           'SilentInstalledAppsEnabled','PreInstalledAppsEnabled','OemPreInstalledAppsEnabled',
                           'RotatingLockScreenOverlayEnabled') { Set-Reg $cdm $n 0 }
            $adv = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'
            Set-Reg $adv 'ShowSyncProviderNotifications' 0
            Set-Reg $adv 'Start_IrisRecommendations' 0
            Set-Reg $adv 'Start_AccountNotifications' 0
            Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\UserProfileEngagement' 'ScoobeSystemSettingEnabled' 0
            Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo' 'Enabled' 0
            Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Notifications\Settings\Windows.SystemToast.Suggested' 'Enabled' 0
            Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent' 'DisableWindowsConsumerFeatures' 1
            Write-Log "   [OK] Publicidad desactivada"
        } }

    [pscustomobject]@{ Id='Telemetry'; Group='Privacidad y anuncios'; Rec=$true; Name='Telemetria'
        Label='Reducir telemetr&#237;a e historial de actividad'
        Tip='Env&#237;a a Microsoft solo los datos m&#237;nimos obligatorios.'
        Run={
            Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' 'AllowTelemetry' 1
            Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' 'EnableActivityFeed' 0
            Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' 'PublishUserActivities' 0
            Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' 'UploadUserActivities' 0
            Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy' 'TailoredExperiencesWithDiagnosticDataEnabled' 0
            Write-Log "   [OK] Telemetria reducida"
        } }

    [pscustomobject]@{ Id='Widgets'; Group='Privacidad y anuncios'; Rec=$true; Name='Widgets'
        Label='Desactivar Widgets'
        Tip='Quita el panel de noticias, bolsa y el tiempo de la barra de tareas.'
        Run={ Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh' 'AllowNewsAndInterests' 0; Write-Log "   [OK] Widgets desactivados" } }

    [pscustomobject]@{ Id='Bing'; Group='Privacidad y anuncios'; Rec=$true; Name='Bing en Inicio'
        Label='Quitar Bing del buscador de Inicio'
        Tip='El buscador de Inicio solo buscar&#225; en el PC, sin mandar lo que escribes a internet.'
        Run={
            Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer' 'DisableSearchBoxSuggestions' 1
            Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' 'BingSearchEnabled' 0
            Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' 'CortanaConsent' 0
            Write-Log "   [OK] Bing quitado del buscador"
        } }

    [pscustomobject]@{ Id='Edge'; Group='Rendimiento y juegos'; Rec=$true; Name='Edge dormido'
        Label='Edge dormido (sin desinstalarlo)'
        Tip='Edge no arranca con Windows ni se queda en segundo plano. Se puede seguir usando.'
        Run={
            Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'StartupBoostEnabled' 0
            Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'BackgroundModeEnabled' 0
            $run = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
            $sa  = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run'
            $props = (Get-ItemProperty $run -ErrorAction SilentlyContinue).PSObject.Properties | Where-Object Name -like 'MicrosoftEdgeAutoLaunch*'
            foreach ($p in $props) { Set-Reg $sa $p.Name ([byte[]](3,0,0,0,0,0,0,0,0,0,0,0)) 'Binary' }
            Write-Log "   [OK] Edge ya no arranca solo"
        } }

    [pscustomobject]@{ Id='GameDVR'; Group='Rendimiento y juegos'; Rec=$true; Name='Game DVR'
        Label='Quitar grabaci&#243;n de fondo (Game DVR)'
        Tip='Windows deja de grabar las partidas en segundo plano. Da algo de FPS.'
        Run={
            Set-Reg 'HKCU:\System\GameConfigStore' 'GameDVR_Enabled' 0
            Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR' 'AppCaptureEnabled' 0
            Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR' 'AllowGameDVR' 0
            Write-Log "   [OK] Game DVR desactivado"
        } }

    [pscustomobject]@{ Id='GameMode'; Group='Rendimiento y juegos'; Rec=$true; Name='Modo de juego'
        Label='Activar Modo de juego'
        Tip='Windows da prioridad al juego cuando est&#225;s jugando.'
        Run={ Set-Reg 'HKCU:\Software\Microsoft\GameBar' 'AutoGameModeEnabled' 1; Write-Log "   [OK] Modo de juego activado" } }

    [pscustomobject]@{ Id='Power'; Group='Rendimiento y juegos'; Rec=$true; Name='Alto rendimiento'
        Label='Plan Alto rendimiento (solo sobremesa)'
        Tip='El procesador no baja de velocidad para ahorrar luz. En port&#225;tiles se salta autom&#225;ticamente.'
        Run={
            if (Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue) {
                Write-Log "   [--] Es un portatil: se deja el plan de energia como esta"
            } else {
                powercfg /setactive SCHEME_MIN | Out-Null
                Write-Log ("   [OK] " + (powercfg /getactivescheme))
            }
        } }

    [pscustomobject]@{ Id='Transparency'; Group='Rendimiento y juegos'; Rec=$false; Name='Transparencias'
        Label='Quitar transparencias'
        Tip='Ventanas y barra de tareas opacas. Ganancia peque&#241;a.'
        Run={ Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'EnableTransparency' 0; Write-Log "   [OK] Transparencias quitadas" } }

    [pscustomobject]@{ Id='FileExt'; Group='Comodidad'; Rec=$true; Name='Extensiones'
        Label='Mostrar extensiones de archivo (.exe, .pdf...)'
        Tip='M&#225;s seguro: ves si un archivo es realmente un programa.'
        Run={ Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'HideFileExt' 0; Write-Log "   [OK] Extensiones visibles" } }

    [pscustomobject]@{ Id='EndTask'; Group='Comodidad'; Rec=$true; Name='Finalizar tarea'
        Label='&quot;Finalizar tarea&quot; con clic derecho en la barra'
        Tip='Cierra programas colgados desde la barra de tareas.'
        Run={ Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced\TaskbarDeveloperSettings' 'TaskbarEndTask' 1; Write-Log "   [OK] Finalizar tarea activado" } }
)

# ---------- Revision de hardware ----------
function Test-Hardware {
    Write-Log ""
    Write-Log "=== REVISION DEL HARDWARE (no cambia nada) ==="
    try {
        $ram = Get-CimInstance Win32_PhysicalMemory
        $mhz = ($ram | Select-Object -First 1).ConfiguredClockSpeed
        $part = "$(($ram | Select-Object -First 1).PartNumber)".Trim()
        Write-Log ("RAM: {0} GB a {1} MHz ({2})" -f [int](($ram | Measure-Object Capacity -Sum).Sum / 1GB), $mhz, $part)
        if ($mhz -le 2666) { Write-Log "   [!!] RAM a velocidad basica: si es DDR4 3200/3600 o DDR5, activa XMP/EXPO en la BIOS." }
        else { Write-Log "   [OK] Velocidad de RAM correcta" }
    } catch {}
    try {
        Get-CimInstance Win32_VideoController | ForEach-Object {
            Write-Log ("Grafica: {0} | {1} Hz (max {2} Hz)" -f $_.Name, $_.CurrentRefreshRate, $_.MaxRefreshRate)
            if ($_.CurrentRefreshRate -and $_.MaxRefreshRate -gt ($_.CurrentRefreshRate + 5)) {
                Write-Log "   [!!] El monitor admite mas Hz: Configuracion > Sistema > Pantalla > Pantalla avanzada"
            }
        }
    } catch {}
    try {
        if (Get-Command nvidia-smi -ErrorAction SilentlyContinue) {
            $txt = (nvidia-smi -q -d MEMORY) -join "`n"
            if ($txt -match 'BAR1 Memory Usage\s+Total\s+:\s+(\d+)') {
                if ([int]$Matches[1] -gt 256) { Write-Log "   [OK] Resizable BAR activado ($($Matches[1]) MiB)" }
                else { Write-Log "   [!!] Resizable BAR apagado: activalo en la BIOS (Re-Size BAR + Above 4G Decoding)" }
            }
        }
    } catch {}
    try {
        $plan = powercfg /getactivescheme
        Write-Log "Energia: $plan"
    } catch {}
    try {
        $n = @(Get-ComputerRestorePoint -ErrorAction SilentlyContinue).Count
        Write-Log "Puntos de restauracion: $n"
    } catch {}
}

# ---------- Ventana ----------
$groups = 'Seguridad','Limpieza','Privacidad y anuncios','Rendimiento y juegos','Comodidad'
$groupXaml = foreach ($g in $groups) {
    $checks = foreach ($t in ($Tweaks | Where-Object Group -eq $g)) {
        $state = if ($t.Rec) { 'True' } else { 'False' }
        "<CheckBox x:Name=`"chk_$($t.Id)`" Content=`"$($t.Label)`" ToolTip=`"$($t.Tip)`" IsChecked=`"$state`" Margin=`"4,5`" Foreground=`"#EEEEEE`" FontSize=`"13`"/>"
    }
    "<GroupBox Header=`"$g`" Margin=`"6`" Padding=`"6`" Foreground=`"#4FC3F7`" BorderBrush=`"#3A3A3A`" FontSize=`"14`"><StackPanel>$($checks -join '')</StackPanel></GroupBox>"
}

[xml]$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Optimizar Windows" Width="860" Height="720" MinWidth="640" MinHeight="560"
        WindowStartupLocation="CenterScreen" Background="#1B1B1F" FontFamily="Segoe UI">
  <Window.Resources>
    <Style TargetType="Button">
      <Setter Property="Margin" Value="5"/>
      <Setter Property="Padding" Value="14,7"/>
      <Setter Property="Foreground" Value="White"/>
      <Setter Property="Background" Value="#2D2D35"/>
      <Setter Property="BorderBrush" Value="#44444F"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="Cursor" Value="Hand"/>
    </Style>
  </Window.Resources>
  <Grid Margin="12">
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="150"/>
    </Grid.RowDefinitions>
    <StackPanel Grid.Row="0" Margin="6,0,6,8">
      <TextBlock Text="Optimizar Windows" FontSize="24" FontWeight="SemiBold" Foreground="White"/>
      <TextBlock Foreground="#AAAAAA" FontSize="12" TextWrapping="Wrap"
                 Text="Marca lo que quieras y pulsa Aplicar. Pasa el rat&#243;n por encima de cada opci&#243;n para ver qu&#233; hace. No desinstala Edge ni toca Windows Update ni el antivirus."/>
    </StackPanel>
    <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto">
      <UniformGrid Columns="2" VerticalAlignment="Top">
        $($groupXaml -join "`n")
      </UniformGrid>
    </ScrollViewer>
    <DockPanel Grid.Row="2" Margin="0,6" LastChildFill="False">
      <Button x:Name="btnRec" Content="Recomendado" DockPanel.Dock="Left"/>
      <Button x:Name="btnNone" Content="Desmarcar todo" DockPanel.Dock="Left"/>
      <Button x:Name="btnHw" Content="Revisar hardware" DockPanel.Dock="Left"/>
      <Button x:Name="btnApply" Content="Aplicar" DockPanel.Dock="Right" Background="#0B7A3E" BorderBrush="#16A35A" FontWeight="SemiBold" Padding="26,7"/>
    </DockPanel>
    <TextBox x:Name="txtLog" Grid.Row="3" IsReadOnly="True" VerticalScrollBarVisibility="Auto" TextWrapping="Wrap"
             Background="#111114" Foreground="#9FE3B4" BorderBrush="#333" FontFamily="Consolas" FontSize="12" Padding="6"/>
  </Grid>
</Window>
"@

$reader = New-Object System.Xml.XmlNodeReader $xaml
$sync.Window = [Windows.Markup.XamlReader]::Load($reader)
$sync.Log = $sync.Window.FindName('txtLog')
$sync.Checks = @{}
foreach ($t in $Tweaks) { $sync.Checks[$t.Id] = $sync.Window.FindName("chk_$($t.Id)") }
$btnApply = $sync.Window.FindName('btnApply')
$btnRec   = $sync.Window.FindName('btnRec')
$btnNone  = $sync.Window.FindName('btnNone')
$btnHw    = $sync.Window.FindName('btnHw')

$btnRec.Add_Click({  foreach ($t in $Tweaks) { $sync.Checks[$t.Id].IsChecked = [bool]$t.Rec } })
$btnNone.Add_Click({ foreach ($t in $Tweaks) { $sync.Checks[$t.Id].IsChecked = $false } })
$btnHw.Add_Click({ Test-Hardware })

$btnApply.Add_Click({
    $sel = @($Tweaks | Where-Object { $sync.Checks[$_.Id].IsChecked })
    if ($sel.Count -eq 0) { [System.Windows.MessageBox]::Show('No has marcado nada.', 'Optimizar Windows') | Out-Null; return }
    $r = [System.Windows.MessageBox]::Show("Se van a aplicar $($sel.Count) ajustes. Continuar?", 'Optimizar Windows', 'YesNo', 'Question')
    if ($r -ne 'Yes') { return }

    foreach ($b in $btnApply, $btnRec, $btnNone, $btnHw) { $b.IsEnabled = $false }
    $sync.Window.Cursor = [System.Windows.Input.Cursors]::Wait
    Write-Log "=== APLICANDO ($(Get-Date -Format 'dd/MM/yyyy HH:mm')) ==="

    foreach ($t in $sel) {
        Write-Log ">> $($t.Name)"
        try { & $t.Run | Out-Null } catch { Write-Log "   [!!] Error: $($_.Exception.Message)" }
        if (-not $sync.RestoreOk) { Write-Log "Cancelado: no hay punto de restauracion."; break }
    }

    $sync.Window.Cursor = $null
    foreach ($b in $btnApply, $btnRec, $btnNone, $btnHw) { $b.IsEnabled = $true }
    if (-not $sync.RestoreOk) { $sync.RestoreOk = $true; return }

    Write-Log "=== TERMINADO. Registro guardado en: $logFile ==="
    Test-Hardware
    $r = [System.Windows.MessageBox]::Show("Listo. Hay que reiniciar para aplicar todos los cambios.`n`nReiniciar ahora?", 'Optimizar Windows', 'YesNo', 'Information')
    if ($r -eq 'Yes') { Restart-Computer -Force }
})

Write-Log "Listo. Las opciones recomendadas ya estan marcadas."
Write-Log "Si algo va mal: Windows > 'Recuperacion' > 'Abrir Restaurar sistema' > 'Antes de Optimizar-Windows'."
$sync.Window.ShowDialog() | Out-Null

}
