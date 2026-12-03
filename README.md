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

### Novedades 2.6
- **Deshacer de verdad:** antes de aplicar un ajuste se guarda cómo estaba cada valor (en `Documentos\PKTools\copia-ajustes.json`) y **Deshacer marcados** vuelve exactamente a eso, no a los valores de fábrica
- **Mi equipo:** el aviso de **XMP/EXPO** ya distingue DDR4 y **DDR5**, avisa si la RAM va en **canal simple** (un solo módulo) y hay una tarjeta nueva, **Otros discos**, que avisa si tienes un disco conectado **sin formato**
- **Arranque:** ahora también salen las **tareas programadas** que se abren al iniciar sesión y las **apps de la Microsoft Store** (Spotify, Teams, Terminal…), cada una con su interruptor. Consejos nuevos para EA app, Epic y los actualizadores de drivers
- **Para programar:** interruptores de **rutas largas**, **Modo de desarrollador** y **ruta completa en el Explorador**, y la herramienta **Crear una Dev Drive**

### Novedades 2.5.2
- **Importar configuración más seguro:** los programas que no están en la lista de PKTools se ignoran (antes un archivo `.pktools.json` preparado podía ejecutar código)
- **Modo automático:** `-Config` funciona aunque la ruta tenga espacios, y al pedir administrador se usa la misma versión que abriste

### Novedades 2.5
- **74 programas** (antes 44): ahora también el navegador **Helium**: Battle.net, Playnite, Heroic, Prism Launcher, Parsec, GPU-Z, CrystalDiskMark, OCCT, FanControl, DDU, GitHub Desktop, Visual Studio, IntelliJ, PyCharm, DBeaver, Bruno, Oh My Posh, Flow Launcher, LocalSend, NanaZip, Ditto, Greenshot, KeePassXC, WizTree, ImageGlass, MPC-HC, Kdenlive, Paint.NET y Blender
- **Logos oficiales** de cada programa en su tarjeta (y el icono de su categoría si no hay internet)

### Novedades 2.4
- Código reorganizado: ajustes, preferencias y programas en **archivos JSON** (`config/`), código dividido en `src/` y compilado con `build.ps1`
- **Pruebas automáticas** en GitHub en cada subida
- **Enlaces fijos por versión** y página de Releases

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

## Versiones fijas

Cada versión tiene su propio enlace que **no cambia nunca**, por si una actualización sale mal:

```powershell
irm https://raw.githubusercontent.com/Jperezr24/optimizar-windows/v2.4/Optimizar-Windows.ps1 | iex
```

Todas las versiones están en [Releases](https://github.com/Jperezr24/optimizar-windows/releases).

## Desarrollo

```
src/        Código, dividido por partes (se une en orden: 00-header, 10-utils...)
config/     Datos: ajustes, preferencias, programas, perfiles, funciones de Windows
build.ps1   Une src/ y config/ en Optimizar-Windows.ps1 (el archivo que se publica)
tests/      Pruebas (las ejecuta GitHub Actions en cada subida)
tools/      Publish-GitHub.ps1: compila, prueba y sube en un solo commit
            Update-Icons.ps1: descarga el logo oficial de los programas nuevos
icons/      Logos de los programas (PNG 64x64)
```

Para añadir un programa: una línea en `config/apps.json` (con su `Url` oficial) y `.\tools\Update-Icons.ps1`. Si la web no da un buen icono, se puede poner a mano con `IconUrl`; `IconBackground` pone un fondo de color a los logos oscuros y `NoIcon` usa el icono de su categoría.

`Optimizar-Windows.ps1` se genera: **no se edita a mano**. Tras cambiar algo:

```powershell
.\build.ps1                    # compilar
.\tests\Test-PKTools.ps1       # probar (no cambia nada del PC)
.\tools\Publish-GitHub.ps1 -Mensaje "Lo que has cambiado"           # subir
.\tools\Publish-GitHub.ps1 -Mensaje "PKTools 2.5" -Version          # subir y sacar versión
```

### Añadir un ajuste

Basta con añadirlo a `config/tweaks.json`. Si solo toca el registro, el programa genera solo cómo aplicarlo, deshacerlo y comprobar si ya está aplicado:

```json
{
  "Id": "Ejemplo", "Section": "Esenciales", "Icon": "Star", "Recommended": false,
  "Name": "Ejemplo", "Title": "T&#237;tulo de la tarjeta", "Description": "Qu&#233; hace.",
  "Registry": [
    { "Path": "HKCU:\\Software\\...", "Name": "Valor", "Value": 0, "Original": 1 }
  ]
}
```

- `Value`: lo que se escribe al aplicar. `Original`: lo que se pone al deshacer (`null` = borrar el valor).
- Opcional: `Script` / `UndoScript` (código extra), `Test` (comprobación propia), `DesktopOnly` (se salta en portátiles), `Reboot` (pide reiniciar), `"Type": "String"`.
- Los acentos van como entidades (`&#225;` = á, `&#233;` = é, `&#237;` = í, `&#243;` = ó, `&#250;` = ú, `&#241;` = ñ).

Las preferencias (`config/prefs.json`) funcionan igual, con `On` / `Off` en vez de `Value` / `Original`.

> Úsalo bajo tu responsabilidad. Crea siempre el punto de restauración.
