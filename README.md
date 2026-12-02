# PKTools

**Windows, sin ponzoña.** Limpieza y optimización segura de Windows 11 con una interfaz moderna en morado y negro.

## Uso

Abre **PowerShell** o **Terminal** (clic derecho en Inicio) y pega:

```powershell
irm https://raw.githubusercontent.com/Jperezr24/optimizar-windows/main/Optimizar-Windows.ps1 | iex
```

Pide permisos de administrador solo.

## Secciones

| Sección | Qué hace |
|---|---|
| **Inicio** | Perfiles con un clic (**Gaming**, **Privacidad**, **Limpieza**, **Completo**) y estado rápido del PC |
| **Optimizar** | Ajustes en tarjetas con explicación: punto de restauración, apps de relleno, publicidad, telemetría, Widgets, Edge dormido, Game DVR, Alto rendimiento*, hibernación*, temporales… y una sección de **avanzados** (Copilot, ubicación, apps en segundo plano, almacenamiento reservado). Botones **Aplicar** y **Deshacer marcados** |
| **Preferencias** | Interruptores que muestran cómo está tu Windows y se aplican al instante: tema oscuro, transparencias, extensiones, archivos ocultos, modo de juego, Bing en Inicio, barra centrada, aceleración del ratón, Bloq Num, icono de Spotlight, programación de GPU acelerada (HAGS)… |
| **Arranque** | Todos los programas que se abren con Windows, cada uno con su interruptor y un consejo (qué conviene dejar y qué no) |
| **Herramientas** | Reparar el buscador (aviso de indexación), crear o volver a un punto de restauración, copia y restauración de los ajustes de NVIDIA, reiniciar el Explorador, reparar Windows (SFC + DISM), liberador de espacio |
| **Programas** | Instala Chrome, Firefox, Steam, Discord, 7-Zip, VLC, OBS, VS Code, Git, Python… con **winget** (oficial de Microsoft) y actualiza todo de una vez |
| **Mi equipo** | Diagnóstico: RAM (avisa si falta **XMP/EXPO**), Hz del monitor, **Resizable BAR**, disco, energía, puntos de restauración y programas de arranque |
| **Actividad** | Registro de todo lo que se ha hecho |

\* En portátiles se saltan automáticamente.

### Novedades 2.3
- **Programas:** 44 programas en 8 categorías, con etiquetas **INSTALADO** y **ACTUALIZAR** según lo que ya tienes
- **Funciones de Windows:** activa o desactiva **WSL**, **Windows Sandbox**, **Hyper-V** y **.NET 3.5** con un interruptor
- **Herramientas nuevas:** **Resetear la red**, **Reparar Windows Update**, **Exportar** e **Importar configuración** (`.pktools.json`) para dejar otro PC igual que el tuyo
- **Aviso de versión nueva** al abrirlo (si usas el archivo descargado)
- **Modo automático** sin ventana:

```powershell
# Aplicar un perfil
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/Jperezr24/optimizar-windows/main/Optimizar-Windows.ps1))) -Perfil Gaming

# Aplicar una configuración exportada y reiniciar al terminar
.\Optimizar-Windows.ps1 -Config .\mi-pc.pktools.json -Reiniciar
```
Perfiles: `Gaming`, `Privacidad`, `Limpieza`, `Completo`. Solo aplica lo que falta y crea antes un punto de restauración.

### Novedades 2.2
- **Ya no se congela:** aplicar ajustes, instalar programas o usar las herramientas se hace en segundo plano, con **barra de progreso**
- **Etiqueta "APLICADO"** en cada ajuste que tu PC ya tiene, y al abrir solo se marcan los **pendientes**
- **Resumen antes de aplicar:** lista de lo que va a cambiar, qué necesita **reinicio** y aviso si no has marcado el punto de restauración

## Qué NO hace (a propósito)

- No desinstala Edge (puede romper partes de Windows)
- No toca Windows Update, Defender ni el firewall
- No borra datos personales

## Cómo deshacerlo

- Marca los ajustes y pulsa **Deshacer marcados**, o
- Tecla Windows → **Recuperación** → **Abrir Restaurar sistema** → **"Antes de PKTools"**

Las apps quitadas se pueden reinstalar desde Microsoft Store.

## Sin internet

Descarga `Optimizar-Windows.ps1` y ejecútalo:

```powershell
powershell -ExecutionPolicy Bypass -File .\Optimizar-Windows.ps1
```

Cada ejecución guarda un registro en `Documentos\PKTools-log-FECHA.txt`.

> Úsalo bajo tu responsabilidad. Crea siempre el punto de restauración.
