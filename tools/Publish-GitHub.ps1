<#
.SYNOPSIS
    Compila, prueba y sube PKTools a GitHub en un solo commit. No necesita Git:
    usa GitHub CLI (gh) con la sesion iniciada.

.EXAMPLE
    .\tools\Publish-GitHub.ps1 -Mensaje "Nuevo ajuste: desactivar X"

.EXAMPLE
    .\tools\Publish-GitHub.ps1 -Mensaje "PKTools 2.5" -Version
    Ademas crea la etiqueta v2.5 (segun $AppVersion). GitHub Actions publica entonces la
    release y el enlace fijo .../v2.5/Optimizar-Windows.ps1
#>
param(
    [Parameter(Mandatory)][string]$Mensaje,
    [switch]$Version,
    [switch]$SinPruebas,
    [string]$Repo = 'Jperezr24/optimizar-windows'
)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$gh = (Get-Command gh -ErrorAction SilentlyContinue).Source
if (-not $gh) { $gh = 'C:\Program Files\GitHub CLI\gh.exe' }
if (-not (Test-Path $gh)) { throw 'GitHub CLI no esta instalado: winget install GitHub.cli' }
$ErrorActionPreference = 'Continue'
& $gh auth status 2>&1 | Out-Null
$sesion = ($LASTEXITCODE -eq 0)
$ErrorActionPreference = 'Stop'
if (-not $sesion) { throw 'No hay sesion de GitHub. Ejecuta: gh auth login' }

# 1) Compilar y probar: si algo falla, no se sube nada
& powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'build.ps1')
if ($LASTEXITCODE) { throw 'Fallo al compilar: no se sube nada.' }
if (-not $SinPruebas) {
    & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'tests\Test-PKTools.ps1')
    if ($LASTEXITCODE) { throw 'Hay pruebas fallidas: no se sube nada.' }
}

# 2) Archivos que forman el repositorio
$include = 'Optimizar-Windows.ps1', 'Optimizar-Windows.bat', 'README.md', 'LEEME.txt', 'build.ps1',
           'src\*.ps1', 'config\*.json', 'tests\*.ps1', 'tools\*.ps1', '.github\workflows\*.yml', 'icons\*.png'
$files = @(foreach ($pat in $include) { Get-ChildItem (Join-Path $root $pat) -File -ErrorAction SilentlyContinue })

function Invoke-GhJson {
    param([string]$Method, [string]$Endpoint, $Body)
    $tmp = [IO.Path]::GetTempFileName()
    try {
        [IO.File]::WriteAllText($tmp, ($Body | ConvertTo-Json -Depth 6 -Compress), (New-Object System.Text.UTF8Encoding $false))
        $r = & $gh api -X $Method $Endpoint --input $tmp
        if ($LASTEXITCODE) { throw "GitHub devolvio un error en $Endpoint" }
        return ($r | ConvertFrom-Json)
    } finally { Remove-Item $tmp -Force -ErrorAction SilentlyContinue }
}

# 3) Un solo commit con todos los archivos (blobs -> arbol -> commit -> mover main)
$head     = (& $gh api "repos/$Repo/git/ref/heads/main" | ConvertFrom-Json).object.sha
$baseTree = (& $gh api "repos/$Repo/git/commits/$head" | ConvertFrom-Json).tree.sha
$tree = foreach ($f in $files) {
    $rel  = $f.FullName.Substring($root.Length + 1).Replace('\', '/')
    $blob = Invoke-GhJson POST "repos/$Repo/git/blobs" @{ content = [Convert]::ToBase64String([IO.File]::ReadAllBytes($f.FullName)); encoding = 'base64' }
    @{ path = $rel; mode = '100644'; type = 'blob'; sha = $blob.sha }
}
$newTree = Invoke-GhJson POST "repos/$Repo/git/trees" @{ base_tree = $baseTree; tree = @($tree) }
if ($newTree.sha -eq $baseTree) { Write-Host 'No hay cambios que subir.' -ForegroundColor Yellow }
else {
    $commit = Invoke-GhJson POST "repos/$Repo/git/commits" @{ message = $Mensaje; tree = $newTree.sha; parents = @($head) }
    [void](Invoke-GhJson PATCH "repos/$Repo/git/refs/heads/main" @{ sha = $commit.sha })
    $head = $commit.sha
    Write-Host ("Subido {0}: {1} ({2} archivos)" -f $head.Substring(0, 7), $Mensaje, $files.Count) -ForegroundColor Green
}

# 4) Etiqueta de version (enlace fijo + release)
if ($Version) {
    $v = [regex]::Match((Get-Content (Join-Path $root 'Optimizar-Windows.ps1') -Raw), "\`$AppVersion = '([^']+)'").Groups[1].Value
    $tag = "v$v"
    # Que no exista la etiqueta es lo normal (404): que no corte el script
    $ErrorActionPreference = 'Continue'
    & $gh api "repos/$Repo/git/ref/tags/$tag" 2>&1 | Out-Null
    $existe = ($LASTEXITCODE -eq 0)
    $ErrorActionPreference = 'Stop'
    if ($existe) { Write-Host "La etiqueta $tag ya existe: sube AppVersion en src\00-header.ps1 para sacar otra." -ForegroundColor Yellow }
    else {
        [void](Invoke-GhJson POST "repos/$Repo/git/refs" @{ ref = "refs/tags/$tag"; sha = $head })
        Write-Host "Etiqueta $tag creada. Enlace fijo:" -ForegroundColor Green
        Write-Host "  irm https://raw.githubusercontent.com/$Repo/$tag/Optimizar-Windows.ps1 | iex"
    }
}
