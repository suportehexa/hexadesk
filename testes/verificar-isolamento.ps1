<#
.SYNOPSIS
  Prova que o instalador do HexaDesk NAO alterou outra instalacao do RustDesk.

.DESCRIPTION
  Tira uma "foto" de tudo que pertence a um RustDesk ja instalado (servico,
  arquivos e hashes, registro, configuracao, tarefas, regras de firewall,
  processos) e compara antes x depois de rodar o instalar-hexadesk.bat.
  Ao final tambem confere o estado do HexaDesk.

  Uso (PowerShell como Administrador):
    .\verificar-isolamento.ps1 -Antes      # antes de instalar/atualizar o HexaDesk
    ..\instalar-hexadesk.bat               # instala / atualiza
    .\verificar-isolamento.ps1 -Depois     # compara e mostra o resultado

  Codigo de saida: 0 = RustDesk intacto e HexaDesk ok | 1 = diferenca encontrada.
#>
[CmdletBinding(DefaultParameterSetName = 'Antes')]
param(
    [Parameter(ParameterSetName = 'Antes')][switch]$Antes,
    [Parameter(ParameterSetName = 'Depois')][switch]$Depois,
    [string]$Outro = 'RustDesk',
    [string]$Nosso = 'HexaDesk',
    [string]$Arquivo
)
# PowerShell 5.1 com -File: $PSScriptRoot vem vazio no valor padrao do parametro.
if (-not $Arquivo) {
    $base = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
    $Arquivo = Join-Path $base 'foto-antes.json'
}
$ErrorActionPreference = 'Stop'

function Hashes([string]$pasta) {
    $r = [ordered]@{}
    if (Test-Path -LiteralPath $pasta) {
        Get-ChildItem -LiteralPath $pasta -Recurse -File -Force -ErrorAction SilentlyContinue |
            Where-Object { $_.Extension -notin '.log' } | Sort-Object FullName | ForEach-Object {
                try { $r[$_.FullName] = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash } catch { $r[$_.FullName] = 'sem-acesso' }
            }
    }
    $r
}

function Foto {
    $f = [ordered]@{}
    $svc = Get-CimInstance Win32_Service -Filter "Name='$Outro'" -ErrorAction SilentlyContinue
    $f.servico = if ($svc) { "$($svc.State)|$($svc.StartMode)|$($svc.PathName)" } else { 'ausente' }
    $f.programa = Hashes (Join-Path $env:ProgramFiles $Outro)
    $f.config_servico = Hashes "$env:windir\ServiceProfiles\LocalService\AppData\Roaming\$Outro\config"
    $usuarios = @{}
    Get-ChildItem 'C:\Users' -Directory -ErrorAction SilentlyContinue | ForEach-Object {
        $p = Join-Path $_.FullName "AppData\Roaming\$Outro\config"
        if (Test-Path -LiteralPath $p) { $usuarios[$_.Name] = Hashes $p }
    }
    $f.config_usuarios = $usuarios
    $reg = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\$Outro"
    $f.registro = if (Test-Path $reg) { (Get-ItemProperty $reg | Select-Object DisplayName, DisplayVersion, InstallLocation, UninstallString | ConvertTo-Json -Compress) } else { 'ausente' }
    $f.tarefas = @(Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object { ($_.TaskName + $_.TaskPath) -match $Outro } |
        ForEach-Object { "$($_.TaskPath)$($_.TaskName)|$($_.State)" } | Sort-Object)
    $f.firewall = @(Get-NetFirewallRule -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -like "$Outro*" } |
        ForEach-Object { "$($_.DisplayName)|$($_.Direction)|$($_.Enabled)" } | Sort-Object)
    $f.processos = @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue |
        Where-Object { $_.ExecutablePath -like "*\$Outro\*" } | ForEach-Object { $_.ExecutablePath } | Sort-Object -Unique)
    $f
}

if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host 'Execute como Administrador.' -ForegroundColor Red; exit 1
}

if ($PSCmdlet.ParameterSetName -eq 'Antes') {
    Foto | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $Arquivo -Encoding UTF8
    Write-Host "Foto do $Outro salva em $Arquivo. Agora rode o instalar-hexadesk.bat e depois: .\verificar-isolamento.ps1 -Depois" -ForegroundColor Cyan
    exit 0
}

if (-not (Test-Path -LiteralPath $Arquivo)) { Write-Host 'Rode primeiro com -Antes.' -ForegroundColor Red; exit 1 }
$a = Get-Content -LiteralPath $Arquivo -Raw | ConvertFrom-Json
$d = Foto | ConvertTo-Json -Depth 6 | ConvertFrom-Json
$falhas = 0

Write-Host "=== $Outro (nao pode mudar) ===" -ForegroundColor Cyan
foreach ($k in 'servico', 'programa', 'config_servico', 'config_usuarios', 'registro', 'tarefas', 'firewall', 'processos') {
    $ja = $a.$k | ConvertTo-Json -Depth 6 -Compress
    $jd = $d.$k | ConvertTo-Json -Depth 6 -Compress
    if ($ja -eq $jd) { Write-Host ("  OK      {0}" -f $k) -ForegroundColor Green }
    else {
        # Arquivos de configuracao podem mudar sozinhos se o RustDesk estiver rodando.
        $nivel = if ($k -like 'config*') { 'ATENCAO' } else { 'FALHA' }
        if ($nivel -eq 'FALHA') { $falhas++ }
        Write-Host ("  {0,-7} {1} mudou" -f $nivel, $k) -ForegroundColor $(if ($nivel -eq 'FALHA') { 'Red' } else { 'Yellow' })
        Write-Host "          antes : $ja"
        Write-Host "          depois: $jd"
    }
}
if ($d.processos.Count -lt $a.processos.Count) { Write-Host '  FALHA   processos do RustDesk foram encerrados' -ForegroundColor Red; $falhas++ }

Write-Host "=== $Nosso (tem que estar ok) ===" -ForegroundColor Cyan
$exe = Join-Path $env:ProgramFiles "$Nosso\$Nosso.exe"
$checks = [ordered]@{
    "executavel $exe"            = (Test-Path -LiteralPath $exe)
    "servico $Nosso rodando"     = ((Get-Service $Nosso -ErrorAction SilentlyContinue).Status -eq 'Running')
    "registro Uninstall\$Nosso"  = (Test-Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\$Nosso")
    "tarefa \$Nosso\Atualizar"    = [bool](Get-ScheduledTask -TaskPath "\$Nosso\" -TaskName 'Atualizar' -ErrorAction SilentlyContinue)
    'estado.json gravado'        = (Test-Path -LiteralPath "$env:ProgramData\$Nosso\estado.json")
    "perfil em SOFTWARE\$Nosso"    = [bool](Get-ItemProperty -LiteralPath "HKLM:\SOFTWARE\$Nosso" -Name Perfil -ErrorAction SilentlyContinue)
    'sobras em %TEMP%'           = -not (Get-ChildItem ([IO.Path]::GetTempPath()) -Filter "$Nosso-*" -Directory -ErrorAction SilentlyContinue)
}
foreach ($c in $checks.Keys) {
    if ($checks[$c]) { Write-Host "  OK      $c" -ForegroundColor Green } else { Write-Host "  FALHA   $c" -ForegroundColor Red; $falhas++ }
}

Write-Host ''
if ($falhas) { Write-Host "$falhas falha(s)." -ForegroundColor Red; exit 1 }
Write-Host "Tudo certo: $Outro intacto e $Nosso instalado." -ForegroundColor Green
exit 0
