<#
.SYNOPSIS
Reconstruye OLTP_LaMasiaFC y DW_LaMasiaFC desde cualquier PC y cualquier ruta donde se haya clonado el repositorio.

.EXAMPLE
.\sql\reconstruir_todo.ps1
.\sql\reconstruir_todo.ps1 -Server "localhost\SQLEXPRESS"
#>
param(
    [string]$Server = ""
)

$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent $PSScriptRoot
$rutaRaw  = (Join-Path $repoRoot "data\raw") + "\"

if (-not (Test-Path $rutaRaw)) {
    throw "No se encontró la carpeta data\raw en: $rutaRaw"
}

if ([string]::IsNullOrWhiteSpace($Server)) {
    if (-not [string]::IsNullOrWhiteSpace($env:DW_SERVER)) {
        $Server = $env:DW_SERVER
    } else {
        $candidatos = @("localhost\ROLYDEV", "localhost", "localhost\SQLEXPRESS", ".\SQLEXPRESS")
        foreach ($cand in $candidatos) {
            & sqlcmd -S $cand -E -C -l 3 -Q "SET NOCOUNT ON; SELECT 1;" -h -1 2>$null | Out-Null
            if ($LASTEXITCODE -eq 0) {
                $Server = $cand
                break
            }
        }
    }
}

if ([string]::IsNullOrWhiteSpace($Server)) {
    throw "No se pudo detectar una instancia local de SQL Server. Pasa el nombre manualmente: .\sql\reconstruir_todo.ps1 -Server 'TU_SERVIDOR'"
}

Write-Host "================================================================"
Write-Host " Servidor SQL : $Server"
Write-Host " Ruta raw     : $rutaRaw"
Write-Host "================================================================"

$prevRuta = $env:DW_RUTA_RAW
Push-Location $repoRoot
try {
    $env:DW_RUTA_RAW = $rutaRaw
    & sqlcmd -f 65001 -S $Server -E -C -b -i "sql\ejecutar_todo.sql"
    if ($LASTEXITCODE -ne 0) {
        throw "sqlcmd finalizó con código de error $LASTEXITCODE"
    }
} finally {
    $env:DW_RUTA_RAW = $prevRuta
    Pop-Location
}
