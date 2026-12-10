<#
.SYNOPSIS
  Gera os instaladores silenciosos de Cliente e de Suporte (.exe).

.DESCRIPTION
  A partir do instalar-hexadesk.bat da raiz do projeto, gera em -Destino:
      instalar-hexadesk-cliente.exe   perfil Cliente, silencioso
      instalar-hexadesk-suporte.exe   perfil Suporte, silencioso
  Para cada perfil monta, numa pasta temporaria, uma copia do .bat principal
  so com Perfil e Silencioso fixos na configuracao, embute essa copia no .exe
  (build\instalador-exe, que pede administrador ao abrir) e apaga a copia.
  Nenhum .bat fica no destino. O job "instaladores" do hexadesk-build.yml
  roda este script e anexa os dois .exe a release.

  Silencioso = nao pergunta nada, instala/atualiza, abre o app e fecha a janela.
  Em caso de erro a janela espera ate 30 s para mostrar a mensagem.
  Codigo de saida: 0 = ok, 2 = outra instalacao em andamento, outro = erro
  (detalhes em C:\ProgramData\HexaDesk\instalador.log).

.EXAMPLE
  .\build\gerar-instaladores.ps1                 # gera em dist\
  .\build\gerar-instaladores.ps1 -Destino C:\x
#>
[CmdletBinding()]
param(
    [string]$Destino
)
$ErrorActionPreference = 'Stop'

$raiz = Split-Path $PSScriptRoot -Parent
if (-not $Destino) { $Destino = Join-Path $raiz 'dist' }
$Destino = [IO.Path]::GetFullPath($Destino)
$bat = Join-Path $raiz 'instalar-hexadesk.bat'
$csc = Join-Path $env:SystemRoot 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$fonteExe = Join-Path $PSScriptRoot 'instalador-exe'
$ico = Join-Path $raiz 'marca\icone.ico'
foreach ($f in $bat, $csc, $ico, (Join-Path $fonteExe 'lancador.cs'), (Join-Path $fonteExe 'app.manifest')) {
    if (-not (Test-Path -LiteralPath $f)) { throw "Nao encontrado: $f" }
}

$original = [IO.File]::ReadAllBytes($bat)
$texto = [Text.Encoding]::ASCII.GetString($original)
if ($texto -ne [Text.Encoding]::UTF8.GetString($original)) { throw 'O .bat precisa ser ASCII puro.' }

# Seguranca: nunca embutir a copia interna (senha fixa) num instalador distribuido.
if ($texto -notmatch "(?m)^    SenhaPadrao  = ''\r$") { throw 'SenhaPadrao precisa estar vazia no .bat principal.' }

function Trocar([string]$t, [string]$de, [string]$para) {
    $n = ([regex]::Matches($t, [regex]::Escape($de))).Count
    if ($n -ne 1) { throw "Trecho esperado 1 vez no .bat, encontrado $n vezes: $de" }
    return $t.Replace($de, $para)
}

New-Item -ItemType Directory -Path $Destino -Force | Out-Null
$temp = Join-Path ([IO.Path]::GetTempPath()) ('hexadesk-instaladores-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $temp | Out-Null
try {
    foreach ($perfil in 'cliente', 'suporte') {
        $t = Trocar $texto "`r`n    Perfil       = ''`r`n" "`r`n    Perfil       = '$perfil'`r`n"
        $t = Trocar $t "`r`n    Silencioso   = `$false`r`n" "`r`n    Silencioso   = `$true`r`n"
        $t = Trocar $t 'HexaDesk - instalador / atualizador / reparo  (Hexainfo)' "HexaDesk - instalador $perfil (silencioso)  (Hexainfo)"

        $e = $null; $k = $null
        [void][Management.Automation.Language.Parser]::ParseInput($t, [ref]$k, [ref]$e)
        if ($e.Count) { throw "Erro de sintaxe no .bat gerado ($perfil): $($e[0].Message)" }

        $batPerfil = Join-Path $temp "instalar-hexadesk-$perfil.bat"
        [IO.File]::WriteAllBytes($batPerfil, [Text.Encoding]::ASCII.GetBytes($t))

        $saidaExe = Join-Path $Destino "instalar-hexadesk-$perfil.exe"
        & $csc /nologo /target:exe /platform:anycpu /optimize+ "/out:$saidaExe" "/win32icon:$ico" `
            "/win32manifest:$(Join-Path $fonteExe 'app.manifest')" "/resource:$batPerfil,instalador.bat" `
            (Join-Path $fonteExe 'lancador.cs')
        if ($LASTEXITCODE -ne 0) { throw "csc falhou (codigo $LASTEXITCODE)" }
        '{0}  {1}' -f (Get-FileHash -LiteralPath $saidaExe).Hash.ToLower(), (Split-Path $saidaExe -Leaf)
    }
} finally {
    Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue
}
