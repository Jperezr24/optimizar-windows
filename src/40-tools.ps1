# ============================================================
#  HERRAMIENTAS (acciones de un clic)
# ============================================================
$DrsDir    = 'C:\ProgramData\NVIDIA Corporation\Drs'
$BackupDir = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'PKTools\NVIDIA'
$Tools = @(
    [pscustomobject]@{ Id='FixSearch'; Icon=$I.Search; Btn='Reparar'; Title='Reparar el buscador'
        Desc='Activa la indexaci&#243;n en modo Cl&#225;sica (solo tus carpetas) y reinicia el buscador. Quita el aviso &quot;Se deshabilit&#243; la indexaci&#243;n&quot;.'
        Run={
            try { Set-Service WSearch -StartupType Automatic -ErrorAction Stop; Start-Service WSearch -ErrorAction Stop; Write-Log "   [OK] Servicio Windows Search activo" } catch { Write-Log "   [!!] $($_.Exception.Message)" }
            Set-Reg 'HKLM:\SOFTWARE\Microsoft\Windows Search\Gather\Windows\SystemIndex' 'EnableFindMyFiles' 0
            Get-Process SearchHost, SearchApp -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
            Write-Log "   [OK] Indexacion en modo Clasica y buscador reiniciado"
        } }
    [pscustomobject]@{ Id='RestoreNow'; Icon=$I.Restore; Btn='Crear'; Title='Crear punto de restauraci&#243;n'
        Desc='Guarda ahora mismo una copia de la configuraci&#243;n de Windows.'
        Run={ New-RestorePoint; $sync.HwLoaded = $false } }
    [pscustomobject]@{ Id='OpenRestore'; Icon=$I.Undo; Btn='Abrir'; Title='Volver a un punto de restauraci&#243;n'
        Desc='Abre Restaurar sistema para deshacer cambios volviendo a un punto anterior.'
        Run={ Start-Process rstrui.exe; Write-Log "   [OK] Restaurar sistema abierto" } }
    [pscustomobject]@{ Id='NvBackup'; Icon=$I.Save; Btn='Guardar'; Title='Copia de ajustes de NVIDIA'
        Desc='Guarda tus ajustes 3D (baja latencia, l&#237;mite de FPS, G-SYNC...) en Documentos\PKTools\NVIDIA.'
        Run={
            if (-not (Test-Path "$DrsDir\nvdrsdb0.bin")) { Write-Log "   [--] No hay ajustes de NVIDIA en este PC"; return }
            $dst = Join-Path $BackupDir (Get-Date -Format 'yyyy-MM-dd_HH-mm')
            New-Item -ItemType Directory -Force $dst | Out-Null
            Copy-Item "$DrsDir\nvdrsdb*.bin" $dst -Force
            Write-Log "   [OK] Copia guardada en $dst"
        } }
    [pscustomobject]@{ Id='NvRestore'; Icon=$I.Undo; Btn='Restaurar'; Title='Restaurar ajustes de NVIDIA'
        Desc='Recupera la &#250;ltima copia. &#218;til si una actualizaci&#243;n del driver te los ha borrado. La pantalla puede parpadear.'
        Run={
            $last = Get-ChildItem $BackupDir -Directory -ErrorAction SilentlyContinue | Sort-Object Name | Select-Object -Last 1
            if (-not $last) { Write-Log "   [--] No hay ninguna copia. Usa antes 'Copia de ajustes de NVIDIA'."; return }
            $r = [System.Windows.MessageBox]::Show("Restaurar los ajustes de NVIDIA de $($last.Name)? La pantalla puede parpadear un momento.", $AppName, 'YesNo', 'Question')
            if ($r -ne 'Yes') { return }
            try {
                Stop-Service 'NVDisplay.ContainerLocalSystem' -Force -ErrorAction Stop
                Copy-Item "$($last.FullName)\nvdrsdb*.bin" $DrsDir -Force -ErrorAction Stop
                Write-Log "   [OK] Ajustes de NVIDIA restaurados desde $($last.Name)"
            } catch { Write-Log "   [!!] $($_.Exception.Message)" }
            finally { Start-Service 'NVDisplay.ContainerLocalSystem' -ErrorAction SilentlyContinue }
        } }
    [pscustomobject]@{ Id='Explorer'; Icon=$I.Refresh; Btn='Reiniciar'; Title='Reiniciar el Explorador'
        Desc='Aplica al momento los cambios de la barra de tareas, iconos y Explorador sin reiniciar el PC.'
        Run={
            Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue
            Start-Sleep -Milliseconds 1500
            if (-not (Get-Process explorer -ErrorAction SilentlyContinue)) { Start-Process explorer.exe }
            Write-Log "   [OK] Explorador reiniciado"
        } }
    [pscustomobject]@{ Id='RepairWin'; Icon=$I.Shield; Btn='Abrir'; Title='Reparar archivos de Windows'
        Desc='Ejecuta SFC y DISM en una ventana aparte. Tarda 10-20 minutos. &#218;til si Windows da errores raros.'
        Run={
            Start-Process powershell.exe -ArgumentList '-NoProfile -NoExit -Command "Write-Host ''PKTools - Reparando Windows (no cierres esta ventana)'' -ForegroundColor Magenta; DISM /Online /Cleanup-Image /RestoreHealth; sfc /scannow; Write-Host ''Terminado. Ya puedes cerrar esta ventana.'' -ForegroundColor Green"'
            Write-Log "   [OK] Reparacion iniciada en otra ventana"
        } }
    [pscustomobject]@{ Id='DiskClean'; Icon=$I.Trash; Btn='Abrir'; Title='Liberador de espacio'
        Desc='La herramienta de Windows para borrar restos de actualizaciones, miniaturas y la papelera.'
        Run={ Start-Process cleanmgr.exe; Write-Log "   [OK] Liberador de espacio abierto" } }
    [pscustomobject]@{ Id='DevDrive'; Icon=$I.Code; Btn='Abrir'; Title='Crear una Dev Drive'
        Desc='Una unidad para tus proyectos de c&#243;digo: git, npm y las compilaciones van m&#225;s r&#225;pido porque el antivirus la revisa en modo ligero. Se crea en Configuraci&#243;n &gt; Discos y vol&#250;menes.'
        Run={
            $b = [Environment]::OSVersion.Version.Build
            if ($b -lt 22621) { Write-Log "   [--] Dev Drive necesita Windows 11 22H2 o posterior (tienes la compilacion $b)"; return }
            Start-Process 'ms-settings:disksandvolumes'
            Write-Log "   [OK] Abierto Discos y volumenes: pulsa 'Crear Dev Drive'"
        } }
    [pscustomobject]@{ Id='ResetNet'; Icon=$I.Globe; Btn='Resetear'; Title='Resetear la red'
        Desc='Si internet va mal o no conecta: reinicia Winsock, TCP/IP y la cach&#233; DNS. Hay que reiniciar el PC despu&#233;s.'
        Run={
            netsh winsock reset | Out-Null
            netsh int ip reset | Out-Null
            ipconfig /flushdns | Out-Null
            Write-Log "   [OK] Red reseteada (Winsock, TCP/IP y cache DNS). Reinicia el PC."
        } }
    [pscustomobject]@{ Id='FixWU'; Icon=$I.Refresh; Btn='Reparar'; Title='Reparar Windows Update'
        Desc='Si las actualizaciones se atascan o dan error: para el servicio, vac&#237;a su cach&#233; y lo vuelve a arrancar.'
        Run={
            $svcs = 'wuauserv', 'bits', 'cryptsvc', 'msiserver'
            foreach ($s in $svcs) { Stop-Service $s -Force -ErrorAction SilentlyContinue }
            foreach ($d in "$env:windir\SoftwareDistribution", "$env:windir\System32\catroot2") {
                if (Test-Path "$d.old") { Remove-Item "$d.old" -Recurse -Force -ErrorAction SilentlyContinue }
                if (Test-Path $d) {
                    try { Rename-Item $d "$(Split-Path $d -Leaf).old" -ErrorAction Stop; Write-Log "   [OK] Cache vaciada: $d" }
                    catch { Write-Log "   [!!] No se pudo vaciar $d : $($_.Exception.Message)" }
                }
            }
            foreach ($s in $svcs) { Start-Service $s -ErrorAction SilentlyContinue }
            Write-Log "   [OK] Windows Update reiniciado. Vuelve a buscar actualizaciones."
        } }
    [pscustomobject]@{ Id='Export'; Icon=$I.Save; Btn='Exportar'; UI=$true; Title='Exportar mi configuraci&#243;n'
        Desc='Guarda en un archivo tus ajustes aplicados, tus preferencias y tus programas, para dejar otro PC igual que este.'
        Run={ Export-PKConfig } }
    [pscustomobject]@{ Id='Import'; Icon=$I.Undo; Btn='Importar'; UI=$true; Title='Importar configuraci&#243;n'
        Desc='Abre un archivo .pktools.json y aplica en este PC lo que falte: ajustes, preferencias y programas. Antes ver&#225;s un resumen.'
        Run={ Import-PKConfig } }
)
