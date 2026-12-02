<#
.SYNOPSIS
    Instalador de la skill auditor-backend-clean-arch para Windows (PowerShell).
.DESCRIPTION
    Permite instalar la skill de forma global (para OpenCode, Antigravity y VS Code Copilot)
    o de forma local dentro de un proyecto específico, protegiendo el .gitignore.
.EXAMPLE
    .\install.ps1
    .\install.ps1 -Global
    .\install.ps1 -Project "C:\dev\mi-ecommerce"
    .\install.ps1 -Uninstall
#>

param(
    [switch]$Global,
    [string]$Project,
    [switch]$Uninstall
)

$ErrorActionPreference = "Stop"

$SkillName = "auditor-backend-clean-arch"
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$SourceDir = Join-Path $ScriptDir "skills\$SkillName"

if (-not (Test-Path $SourceDir)) {
    Write-Error "No se encontró la carpeta de la skill en: $SourceDir"
    exit 1
}

$GlobalTargets = @(
    (Join-Path $HOME ".agents\skills\$SkillName"),
    (Join-Path $HOME ".gemini\config\skills\$SkillName")
)

# Entradas que deben quedar ignoradas en el repo de entrega del alumno
$GitIgnoreEntries = @(".agents/", "INFORME_AUDITORIA.md", ".auditor-config.json")
$GitIgnoreHeader = "# Skills locales de agentes (no subir al repo de entrega)"

# Acepta: s, si, y, yes (-match no distingue mayúsculas)
$YesRegex = '^(s[i]?|y(es)?)$'

function Install-ToPath {
    param([string]$TargetPath)
    $ParentDir = Split-Path -Parent $TargetPath
    if (-not (Test-Path $ParentDir)) {
        New-Item -ItemType Directory -Path $ParentDir -Force | Out-Null
    }
    if (Test-Path $TargetPath) {
        Remove-Item -Path $TargetPath -Recurse -Force
    }
    Copy-Item -Path $SourceDir -Destination $TargetPath -Recurse -Force
    Write-Host "  [OK] Instalada en: $TargetPath" -ForegroundColor Green
}

# Devuelve $true si el contenido del .gitignore ya incluye la entrada (tolera espacios,
# "/" inicial y, para carpetas, la "/" final opcional). Funciona con finales LF y CRLF.
function Test-GitIgnoreEntry {
    param([string]$Content, [string]$Entry)
    $Base = $Entry.TrimEnd('/')
    $Suffix = if ($Entry.EndsWith('/')) { '/?' } else { '' }
    $Pattern = '(?m)^[ \t]*/?' + [regex]::Escape($Base) + $Suffix + '[ \t]*\r?$'
    return [regex]::IsMatch($Content, $Pattern)
}

function Ensure-GitIgnore {
    param([string]$ProjectPath)
    $GitIgnorePath = Join-Path $ProjectPath ".gitignore"
    if (Test-Path $GitIgnorePath) {
        $Content = [string](Get-Content -Path $GitIgnorePath -Raw)
        $Missing = @($GitIgnoreEntries | Where-Object { -not (Test-GitIgnoreEntry -Content $Content -Entry $_) })

        if ($Missing.Count -eq 0) {
            Write-Host "  [--] El .gitignore ya ignora: $($GitIgnoreEntries -join ', ')" -ForegroundColor DarkGray
            return
        }

        $Block = @()
        if ($Content.Length -gt 0 -and -not $Content.EndsWith("`n")) {
            $Block += ""   # El archivo no terminaba en salto de línea
        }
        $Block += ""
        $Block += $GitIgnoreHeader
        $Block += $Missing
        Add-Content -Path $GitIgnorePath -Value $Block
        Write-Host "  [OK] Se agregaron al .gitignore: $($Missing -join ', ')" -ForegroundColor Cyan
    } else {
        $Answer = Read-Host "  No se encontró .gitignore en el proyecto. ¿Querés crear uno ignorando $($GitIgnoreEntries -join ', ')? (S/N)"
        if ("$Answer".Trim() -match $YesRegex) {
            Set-Content -Path $GitIgnorePath -Value (@($GitIgnoreHeader) + $GitIgnoreEntries)
            Write-Host "  [OK] Archivo .gitignore creado." -ForegroundColor Cyan
        } else {
            Write-Host "  [!!] No se creó .gitignore. Acordate de no subir .agents/ ni INFORME_AUDITORIA.md a tu entrega." -ForegroundColor Yellow
        }
    }
}

if ($Uninstall) {
    Write-Host "Desinstalando '$SkillName' de las rutas globales..." -ForegroundColor Yellow
    foreach ($Target in $GlobalTargets) {
        if (Test-Path $Target) {
            Remove-Item -Path $Target -Recurse -Force
            Write-Host "  [OK] Eliminada de: $Target" -ForegroundColor Green
        } else {
            Write-Host "  [--] No estaba instalada en: $Target" -ForegroundColor DarkGray
        }
    }
    exit 0
}

if (-not $Global -and [string]::IsNullOrWhiteSpace($Project)) {
    Write-Host ""
    Write-Host "=== Instalador: $SkillName ===" -ForegroundColor Cyan
    Write-Host "1) Instalación GLOBAL (Recomendada - funciona en OpenCode, Antigravity y VS Code Copilot)"
    Write-Host "2) Instalación en un PROYECTO específico (.agents/skills/)"
    Write-Host "3) Desinstalar de rutas globales"
    Write-Host ""
    $Choice = Read-Host "Elegí una opción (1/2/3)"

    switch ($Choice) {
        "1" { $Global = $true }
        "2" {
            $Project = Read-Host "Ingresá la ruta completa a la carpeta raíz de tu proyecto"
        }
        "3" {
            & $MyInvocation.MyCommand.Path -Uninstall
            exit 0
        }
        default {
            Write-Host "Opción inválida. Operación cancelada." -ForegroundColor Red
            exit 1
        }
    }
}

if ($Global) {
    Write-Host "`nInstalando '$SkillName' de forma global..." -ForegroundColor Cyan
    foreach ($Target in $GlobalTargets) {
        Install-ToPath -TargetPath $Target
    }
    Write-Host "`nListo. Reiniciá o recargá tu editor (VS Code / OpenCode / Antigravity) si estaba abierto." -ForegroundColor Yellow
    Write-Host "Importante: la instalación global no modifica tus proyectos. Si generás INFORME_AUDITORIA.md," -ForegroundColor Yellow
    Write-Host "agregalo al .gitignore de tu proyecto (o borralo) antes de entregar." -ForegroundColor Yellow
}

if (-not [string]::IsNullOrWhiteSpace($Project)) {
    $ResolvedProject = Resolve-Path $Project -ErrorAction SilentlyContinue
    if (-not $ResolvedProject -or -not (Test-Path $ResolvedProject -PathType Container)) {
        Write-Error "La carpeta del proyecto no existe: $Project"
        exit 1
    }
    Write-Host "`nInstalando '$SkillName' en el proyecto: $ResolvedProject" -ForegroundColor Cyan
    $ProjectTarget = Join-Path $ResolvedProject ".agents\skills\$SkillName"
    Install-ToPath -TargetPath $ProjectTarget
    Ensure-GitIgnore -ProjectPath $ResolvedProject
    Write-Host "`nListo. Ya podés invocar la skill desde el chat de tu proyecto." -ForegroundColor Yellow
}
