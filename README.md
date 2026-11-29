# Optimizar Windows

Limpieza y optimización **segura** de Windows 11 con una ventana de casillas: marcas lo que quieres y pulsas **Aplicar**.

## Uso

Abre **PowerShell** o **Terminal** (clic derecho en Inicio) y pega:

```powershell
irm https://raw.githubusercontent.com/Jperezr24/optimizar-windows/main/Optimizar-Windows.ps1 | iex
```

Pide permisos de administrador solo. Las opciones recomendadas vienen marcadas y, al pasar el ratón por encima de cada una, se explica qué hace.

## Qué hace

| Grupo | Opciones |
|---|---|
| **Seguridad** | Crea un punto de restauración antes de tocar nada |
| **Limpieza** | Quita apps de relleno (Noticias, Tiempo, Solitario, Clipchamp, Teams, nuevo Outlook, To Do, Candy Crush, TikTok…), Copilot (opcional) y archivos temporales |
| **Privacidad y anuncios** | Quita publicidad y sugerencias, reduce telemetría, desactiva Widgets y Bing en el buscador de Inicio |
| **Rendimiento y juegos** | Edge dormido (sin desinstalarlo), Game DVR desactivado, Modo de juego, plan Alto rendimiento (solo sobremesa), transparencias (opcional) |
| **Comodidad** | Ver extensiones de archivo, "Finalizar tarea" con clic derecho en la barra |

El botón **Revisar hardware** comprueba la velocidad de la RAM (XMP/EXPO), los Hz del monitor y Resizable BAR, y avisa si algo no está bien configurado.

## Qué NO hace (a propósito)

- No desinstala Edge (puede romper partes de Windows)
- No toca Windows Update, Defender ni el firewall
- No borra datos personales

## Cómo deshacerlo

Tecla Windows → **Recuperación** → **Abrir Restaurar sistema** → elige **"Antes de Optimizar-Windows"**.
Las apps quitadas se pueden reinstalar desde Microsoft Store.

## Sin internet

Descarga `Optimizar-Windows.ps1`, ponlo en una carpeta y ejecútalo con PowerShell como administrador:

```powershell
powershell -ExecutionPolicy Bypass -File .\Optimizar-Windows.ps1
```

Cada ejecución guarda un registro en `Documentos\Optimizar-Windows-log-FECHA.txt`.

> Úsalo bajo tu responsabilidad. Crea siempre el punto de restauración.
