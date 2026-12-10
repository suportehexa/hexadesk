<#
.SYNOPSIS
  Gera uma copia deste projeto com outro nome de aplicativo (ex.: ZuperDesk).

.DESCRIPTION
  Copia esta pasta do projeto para -Destino trocando, em todos os arquivos de
  texto e nomes de arquivo:
      HexaDesk -> <Nome>      hexadesk -> <nome em minusculas>
      Hexainfo -> <Empresa>   COLOQUE_O_DONO -> <Dono> (se informado)
  e, se informada, a pasta da marca (icone/logos). Servidor e chave ficam nos
  GitHub Secrets HX_SERVIDOR / HX_CHAVE do repositorio gerado (nunca no codigo).
  O resultado e uma pasta pronta para ser a raiz de um repositorio GitHub.

.EXAMPLE
  .\gerar-variante.ps1 -Nome ZuperDesk -Empresa ZuperDesk -Dono meuusuario `
      -Marca C:\marcas\zuperdesk -Destino C:\src\zuperdesk
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Nome,
    [Parameter(Mandatory = $true)][string]$Destino,
    [string]$Empresa = $Nome,
    [string]$Dono,
    [string]$Marca
)
$ErrorActionPreference = 'Stop'

if ($Nome -notmatch '^[A-Za-z][A-Za-z0-9]{2,30}$' -or $Nome -ieq 'RustDesk') { throw "Nome invalido: $Nome" }
$origem = Split-Path $PSScriptRoot -Parent
$Destino = [IO.Path]::GetFullPath($Destino)
if ($Destino.StartsWith($origem.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)) { throw 'O destino nao pode ficar dentro da pasta de origem.' }
if ((Test-Path -LiteralPath $Destino) -and (Get-ChildItem -LiteralPath $Destino -Force | Select-Object -First 1)) {
    throw "Destino ja existe e nao esta vazio: $Destino"
}

$minusculo = $Nome.ToLower()
$textos = '.bat', '.ps1', '.yml', '.yaml', '.json', '.md', '.txt', '.gitignore', '.cs', '.manifest'
$ignorar = 'foto-antes.json', 'CLAUDE.md'

Get-ChildItem -LiteralPath $origem -Recurse -File -Force | Where-Object { $ignorar -notcontains $_.Name } | ForEach-Object {
    $rel = $_.FullName.Substring($origem.Length).TrimStart('\')
    $relNovo = $rel.Replace('HexaDesk', $Nome).Replace('hexadesk', $minusculo)
    $alvo = Join-Path $Destino $relNovo
    New-Item -ItemType Directory -Path (Split-Path $alvo -Parent) -Force | Out-Null
    $ext = if ($_.Name -eq '.gitignore') { '.gitignore' } else { $_.Extension.ToLower() }
    if ($textos -contains $ext) {
        $t = [IO.File]::ReadAllText($_.FullName, [Text.Encoding]::UTF8)
        $t = $t.Replace('HexaDesk', $Nome).Replace('hexadesk', $minusculo).Replace('Hexainfo', $Empresa)
        # So as URLs/config ("COLOQUE_O_DONO/..."); a checagem do .bat e o README continuam.
        if ($Dono) { $t = $t.Replace('COLOQUE_O_DONO/', "$Dono/") }
        [IO.File]::WriteAllText($alvo, $t, (New-Object Text.UTF8Encoding($false)))
    } else {
        Copy-Item -LiteralPath $_.FullName -Destination $alvo -Force
    }
}

# Marca propria: substitui toda a pasta marca
if ($Marca) {
    $dm = Join-Path $Destino 'marca'
    Remove-Item -LiteralPath $dm -Recurse -Force
    New-Item -ItemType Directory -Path $dm | Out-Null
    Get-ChildItem -LiteralPath $Marca -File | Where-Object { $_.Name -match '^(icone\.(ico|png)|logo(_light|_dark)?\.png)$' } |
        Copy-Item -Destination $dm
    if (-not (Test-Path (Join-Path $dm 'icone.ico'))) { throw "A pasta $Marca precisa ter icone.ico" }
}

Write-Host "Variante $Nome gerada em $Destino" -ForegroundColor Green
Get-ChildItem -LiteralPath $Destino -Recurse -File -Force | ForEach-Object { '  ' + $_.FullName.Substring($Destino.Length + 1) }
