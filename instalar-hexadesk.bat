<# :
@echo off
REM ======================================================================
REM  HexaDesk - instalador / atualizador / reparo  (Hexainfo)
REM
REM  Duplo clique = instala, atualiza ou repara o HexaDesk.
REM  Nunca altera, para ou remove outro RustDesk instalado na maquina.
REM
REM  Parametros (opcionais):
REM    /auto            modo silencioso (usado pela tarefa agendada)
REM    /status          mostra versao instalada x disponivel e sai
REM    /simular         mostra o que faria, sem alterar nada
REM    /cliente         perfil Cliente (modo compacto), sem perguntar
REM    /suporte         perfil Suporte (completo), sem perguntar
REM    /silencioso      nao pergunta nada, mostra so a barra de progresso e nao
REM                     pausa no fim (sem perfil = Cliente)
REM    /desinstalar     remove somente o HexaDesk e os arquivos dele
REM    /manifesto X     usa outro manifesto (URL ou arquivo) - para testes
REM
REM  Este arquivo e ao mesmo tempo .bat e PowerShell: a parte .bat so pede
REM  permissao de administrador e executa o restante com o PowerShell.
REM ======================================================================
setlocal
set "HX_SELF=%~f0"
set "HX_ARGS=%*"
net session >nul 2>&1
if errorlevel 1 (
    if /i "%~1"=="/auto" exit /b 3
    echo Solicitando permissao de administrador...
    if "%~1"=="" (
        "%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -Command "Start-Process -FilePath $env:HX_SELF -Verb RunAs"
    ) else (
        "%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -Command "Start-Process -FilePath $env:HX_SELF -ArgumentList $env:HX_ARGS -Verb RunAs"
    )
    exit /b
)
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -Command "iex ([IO.File]::ReadAllText($env:HX_SELF))"
set "HX_RC=%errorlevel%"
endlocal & exit /b %HX_RC%
#>

# ============================== CONFIGURACAO ==============================

$Cfg = @{
    # Nome do aplicativo. Tem que ser o MESMO usado no build (build\hexadesk.config.json).
    Nome         = 'HexaDesk'

    # Manifesto publicado a cada versao pelo CI (release "latest" do repositorio).
    ManifestoUrl = 'https://github.com/suportehexa/hexadesk/releases/latest/download/hexadesk.json'

    # Senha permanente (so no perfil Suporte) aplicada SOMENTE na primeira instalacao.
    # Vazio = gera uma senha aleatoria (exibida no final). Atualizacoes nunca trocam a senha.
    SenhaPadrao  = ''

    # Opcoes reaplicadas a cada execucao (instalacao, atualizacao e verificacao diaria),
    # conforme o perfil. Servidor e chave vem embutidos e travados no programa (secrets do build).
    #   cliente: aceita sessoes por senha e por clique; so senha de uso unico.
    #   suporte: so senha permanente.
    Opcoes       = @{
        cliente = [ordered]@{
            'approve-mode'        = 'password-click'
            'verification-method' = 'use-temporary-password'
        }
        suporte = [ordered]@{
            'verification-method' = 'use-permanent-password'
        }
    }

    # Perfil: '' = pergunta na instalacao; 'cliente' ou 'suporte' = fixo (sem perguntar).
    #   cliente = modo compacto: so recebe conexoes, janela com ID e senha.
    #   suporte = completo: acessa outros computadores.
    Perfil       = ''

    # $true = nao pergunta nada, mostra so a barra de progresso (o log completo
    # continua no arquivo) e nao pausa no fim (o mesmo que /silencioso).
    # Os instaladores de cliente e suporte (build\gerar-instaladores.ps1) vem com $true.
    Silencioso   = $false

    # Horario da verificacao diaria de atualizacao (com atraso aleatorio de ate 2h).
    HoraDiaria   = '12:00'
}

# ################ Nao e necessario editar abaixo desta linha ################

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
Set-StrictMode -Version 2

# ------------------------------------------------------------ parametros
$argv = @()
if ($env:HX_ARGS) { $argv = @([regex]::Matches($env:HX_ARGS, '"[^"]*"|\S+') | ForEach-Object { $_.Value.Trim('"') }) }
$Modo = 'instalar'; $Auto = $false; $Simular = $false
for ($i = 0; $i -lt $argv.Count; $i++) {
    switch ($argv[$i].ToLower()) {
        '/auto'        { $Auto = $true }
        '/status'      { $Modo = 'status' }
        '/simular'     { $Simular = $true }
        '/desinstalar' { $Modo = 'desinstalar' }
        '/cliente'     { $Cfg.Perfil = 'cliente' }
        '/suporte'     { $Cfg.Perfil = 'suporte' }
        '/silencioso'  { $Cfg.Silencioso = $true }
        '/manifesto'   { $i++; if ($i -lt $argv.Count) { $Cfg.ManifestoUrl = $argv[$i] } }
        default        { Write-Host "Parametro desconhecido: $($argv[$i])"; exit 1 }
    }
}

$Silencioso = [bool]$Cfg.Silencioso
$script:Pct = -1             # ultimo percentual mostrado na barra (modo silencioso)
$script:BarraAtiva = $false  # a linha da barra esta aberta no console

# ------------------------------------------------------------ caminhos
$Nome      = $Cfg.Nome
$PastaApp  = Join-Path $env:ProgramFiles $Nome
$Exe       = Join-Path $PastaApp "$Nome.exe"
$Dados     = Join-Path $env:ProgramData $Nome
$Estado    = Join-Path $Dados 'estado.json'
$CopiaBat  = Join-Path $Dados 'instalar-hexadesk.bat'
$Log       = Join-Path $Dados 'instalador.log'
$RegUninst = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\$Nome"
$RegApp    = "HKLM:\SOFTWARE\$Nome"
$Servico   = $Nome
$TarefaDir = "\$Nome\"
$Tarefa    = 'Atualizar'
$Temp      = Join-Path ([IO.Path]::GetTempPath()) ("$Nome-" + [guid]::NewGuid().ToString('N').Substring(0, 8))

# Trava de seguranca: tudo que este script altera precisa ser do HexaDesk.
if ($Nome -notmatch '^[A-Za-z][A-Za-z0-9]{2,30}$' -or $Nome -ieq 'RustDesk') {
    Write-Host "[ERRO] Nome '$Nome' invalido. Nunca use RustDesk aqui."; exit 1
}
function Confirmar-Nosso([string]$caminho) {
    if (-not $caminho -or $caminho -notmatch ('\\' + [regex]::Escape($Nome) + '(\\|$|-)')) {
        throw "Trava de seguranca: '$caminho' nao pertence ao $Nome."
    }
}

# ------------------------------------------------------------ log / saida
function Log([string]$msg, [string]$nivel = 'INFO') {
    $linha = '{0} [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $nivel, $msg
    if (-not $Auto -and (-not $Silencioso -or $nivel -eq 'ERRO')) {
        if ($script:BarraAtiva) { Write-Host ''; $script:BarraAtiva = $false }
        $cor = 'Gray'
        if ($nivel -eq 'ERRO') { $cor = 'Red' } elseif ($nivel -eq 'AVISO') { $cor = 'Yellow' } elseif ($nivel -eq 'OK') { $cor = 'Green' }
        Write-Host $msg -ForegroundColor $cor
    }
    if ($Simular) { return }
    try {
        if (-not (Test-Path -LiteralPath $Dados)) { return }
        if ((Test-Path -LiteralPath $Log) -and (Get-Item -LiteralPath $Log).Length -gt 512KB) {
            Move-Item -LiteralPath $Log -Destination "$Log.old" -Force
        }
        Add-Content -LiteralPath $Log -Value $linha -Encoding UTF8
    } catch {}
}

# Barra de progresso do modo silencioso: |||||||| 40%  (so avanca, nunca volta).
function Progresso([int]$pct) {
    if (-not $Silencioso -or $Auto -or $pct -le $script:Pct) { return }
    if ($pct -gt 100) { $pct = 100 }
    $script:Pct = $pct
    $script:BarraAtiva = $true
    $n = [int][Math]::Floor($pct / 2)
    Write-Host -NoNewline ("`r" + ('|' * $n) + "$pct%" + (' ' * (54 - $n)))
}

# Executa uma acao que altera a maquina (ou so descreve, em /simular).
function Acao([string]$descricao, [scriptblock]$bloco) {
    if ($Simular) { Log "[simular] $descricao" 'AVISO'; return $null }
    Log $descricao
    & $bloco
}

function Finalizar([int]$codigo) {
    if (Test-Path -LiteralPath $Temp) { Remove-Item -LiteralPath $Temp -Recurse -Force -ErrorAction SilentlyContinue }
    if ($script:Trava) { try { $script:Trava.ReleaseMutex() } catch {}; $script:Trava.Dispose() }
    if ($Modo -eq 'instalar' -and -not $Auto -and -not $Simular -and (Janela-Propria)) {
        if (-not $Silencioso) { Write-Host ''; try { Read-Host 'Pressione ENTER para fechar' | Out-Null } catch {} }
        elseif ($codigo -ne 0) { Aguardar-Tecla 30 }   # silencioso: so espera para mostrar o erro
    }
    exit $codigo
}

# $true quando o script abriu a propria janela (duplo clique ou pedido de
# administrador): so ai a instalacao pausa no fim, senao a janela fecharia antes
# de ler o resultado e a senha. Num cmd/PowerShell ja aberto ha mais processos
# ligados ao console e nao pausa. /status, /simular e /desinstalar nunca pausam.
function Janela-Propria {
    try {
        if (-not ('Hx.Console' -as [type])) {
            Add-Type -Namespace Hx -Name Console -MemberDefinition '[DllImport("kernel32.dll")] public static extern uint GetConsoleProcessList(uint[] lista, uint qtd);'
        }
        return ([Hx.Console]::GetConsoleProcessList((New-Object 'uint32[]' 16), 16) -le 2)
    } catch { return $true }
}

# Espera uma tecla por no maximo N segundos (nunca trava quem chamou o instalador).
function Aguardar-Tecla([int]$segundos) {
    Write-Host ''
    Write-Host "Esta janela fecha em $segundos segundos (ou pressione uma tecla)."
    try {
        for ($t = 0; $t -lt ($segundos * 10); $t++) {
            if ([Console]::KeyAvailable) { [void][Console]::ReadKey($true); return }
            Start-Sleep -Milliseconds 100
        }
    } catch { Start-Sleep -Seconds $segundos }
}

# ------------------------------------------------------------ utilitarios
function Hash-Arquivo([string]$caminho) {
    (Get-FileHash -LiteralPath $caminho -Algorithm SHA256).Hash.ToLower()
}

# pctIni/pctFim: faixa da barra de progresso durante o download (modo silencioso).
function Baixar([string]$origem, [string]$destino, [int]$pctIni = -1, [int]$pctFim = -1) {
    if ($origem -match '^https://' -and $pctIni -ge 0 -and $Silencioso -and -not $Auto) {
        $req = [Net.WebRequest]::Create($origem)
        $req.Timeout = 600000
        $resp = $req.GetResponse()
        try {
            $total = $resp.ContentLength
            $entrada = $resp.GetResponseStream()
            $saida = [IO.File]::Create($destino)
            try {
                $buf = New-Object byte[] 262144
                $lido = [long]0
                while (($qtd = $entrada.Read($buf, 0, $buf.Length)) -gt 0) {
                    $saida.Write($buf, 0, $qtd)
                    $lido += $qtd
                    if ($total -gt 0) { Progresso ($pctIni + [int][Math]::Floor(($pctFim - $pctIni) * $lido / $total)) }
                }
            } finally { $saida.Dispose(); $entrada.Dispose() }
        } finally { $resp.Close() }
    } elseif ($origem -match '^https://') {
        Invoke-WebRequest -Uri $origem -OutFile $destino -UseBasicParsing -TimeoutSec 600
    } elseif ($origem -match '^[a-z]+://') {
        throw "Somente HTTPS e permitido: $origem"
    } else {
        Copy-Item -LiteralPath $origem -Destination $destino -Force   # arquivo local (testes)
    }
}

function Ler-Manifesto {
    $src = $Cfg.ManifestoUrl
    if ($src -match 'COLOQUE_O_DONO') { throw 'Configure ManifestoUrl no inicio do script.' }
    if ($src -match '^https://') {
        $m = Invoke-RestMethod -Uri $src -UseBasicParsing -TimeoutSec 60 -Headers @{ 'Cache-Control' = 'no-cache' }
    } elseif ($src -match '^[a-z]+://') {
        throw "Somente HTTPS e permitido: $src"
    } else {
        $m = Get-Content -LiteralPath $src -Raw | ConvertFrom-Json
    }
    foreach ($c in 'nome', 'versao', 'url', 'sha256') {
        if (-not ($m.PSObject.Properties.Name -contains $c) -or -not $m.$c) { throw "Manifesto sem o campo '$c'." }
    }
    if ($m.nome -ne $Nome)                     { throw "Manifesto e do '$($m.nome)', esperado '$Nome'." }
    if ($m.sha256 -notmatch '^[0-9a-fA-F]{64}$') { throw 'Manifesto com sha256 invalido.' }
    return $m
}

function Ler-Estado {
    if (Test-Path -LiteralPath $Estado) {
        try { return Get-Content -LiteralPath $Estado -Raw | ConvertFrom-Json } catch {}
    }
    return $null
}

function Instalado { (Test-Path -LiteralPath $Exe) -and (Test-Path -LiteralPath $RegUninst) }
function Servico-Existe { [bool](Get-Service -Name $Servico -ErrorAction SilentlyContinue) }
# O instalador interno do RustDesk termina em segundo plano e recria o servico;
# logo apos a instalacao o servico pode ficar alguns segundos inacessivel.
function Garantir-Servico {
    $ultimo = $null
    for ($t = 0; $t -lt 30; $t++) {
        try {
            if (-not (Servico-Existe)) { throw "Servico $Servico nao existe." }
            Set-Service -Name $Servico -StartupType Automatic -ErrorAction Stop
            if ((Get-Service -Name $Servico -ErrorAction Stop).Status -ne 'Running') {
                Start-Service -Name $Servico -ErrorAction Stop; Start-Sleep -Seconds 5
            }
            if ((Get-Service -Name $Servico -ErrorAction Stop).Status -eq 'Running') { return }
        } catch { $ultimo = $_.Exception.Message }
        Start-Sleep -Seconds 3
    }
    throw "Servico $Servico nao ficou ativo: $ultimo"
}

# Executa o HexaDesk.exe com argumentos e devolve a saida (com tempo limite).
function App([string[]]$argumentos, [int]$segundos = 60) {
    $out = Join-Path $Temp ([guid]::NewGuid().ToString('N') + '.txt')
    # Start-Process junta os argumentos sem aspas: protege os que tem espaco.
    $lista = @($argumentos | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } })
    $p = Start-Process -FilePath $Exe -ArgumentList $lista -PassThru -WindowStyle Hidden -RedirectStandardOutput $out
    if (-not $p.WaitForExit($segundos * 1000)) { try { $p.Kill() } catch {}; Log "Tempo esgotado: $Nome $($argumentos[0])" 'AVISO' }
    if (Test-Path -LiteralPath $out) { return (Get-Content -LiteralPath $out -Raw) }
    return ''
}

# Processos que rodam a partir da pasta do HexaDesk (NUNCA por nome de imagem).
function Processos-Nossos {
    $prefixo = $PastaApp.TrimEnd('\') + '\'
    @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object {
        $_.ExecutablePath -and $_.ExecutablePath.StartsWith($prefixo, [StringComparison]::OrdinalIgnoreCase)
    })
}

function Sessao-Ativa {
    # O HexaDesk abre "--cm" (gerenciador de conexao) enquanto alguem esta conectado.
    [bool](Processos-Nossos | Where-Object { $_.CommandLine -match '\s--cm(\s|$)' })
}

# Para o servico com novas tentativas: logo apos instalar ele pode ficar alguns
# segundos inacessivel, e o Stop-Service falha mesmo com SilentlyContinue.
function Parar-Servico {
    $ultimo = $null
    for ($t = 0; $t -lt 20; $t++) {
        try {
            if (-not (Servico-Existe)) { return }
            if ((Get-Service -Name $Servico -ErrorAction Stop).Status -eq 'Stopped') { return }
            Stop-Service -Name $Servico -Force -ErrorAction Stop
        } catch { $ultimo = $_.Exception.Message }
        Start-Sleep -Seconds 3
    }
    Log "Servico $Servico nao parou: $ultimo" 'AVISO'
}

function Parar-Nosso {
    Confirmar-Nosso $PastaApp
    Parar-Servico
    foreach ($p in Processos-Nossos) {
        try { Stop-Process -Id $p.ProcessId -Force -ErrorAction Stop } catch {}
    }
    Start-Sleep -Seconds 2
}

function Nova-Senha {
    $chars = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz23456789'.ToCharArray()
    $rng = New-Object Security.Cryptography.RNGCryptoServiceProvider
    $b = New-Object byte[] 12; $rng.GetBytes($b); $rng.Dispose()
    -join ($b | ForEach-Object { $chars[$_ % $chars.Length] })
}

function Nome-Perfil([string]$p) { if ($p -eq 'suporte') { 'Suporte (completo)' } else { 'Cliente (modo compacto)' } }

# Pergunta o perfil. ENTER = o atual (ou Cliente na primeira instalacao).
function Perguntar-Perfil([string]$atual) {
    $padrao = if ($atual) { $atual } else { 'cliente' }
    Write-Host ''
    Write-Host '  C = Cliente: modo compacto, so recebe acesso (janela com ID e senha).'
    Write-Host '  S = Suporte: completo, acessa outros computadores.'
    while ($true) {
        $r = ''
        try { $r = [string](Read-Host "Este computador e de Cliente ou Suporte? [C/S] (ENTER = $(Nome-Perfil $padrao))") } catch { return $padrao }
        switch -regex ($r.Trim().ToLower()) {
            '^$'              { return $padrao }
            '^(c|cliente)$'   { return 'cliente' }
            '^(s|suporte)$'   { return 'suporte' }
        }
        Write-Host 'Responda C (Cliente) ou S (Suporte).' -ForegroundColor Yellow
    }
}

# Grava o perfil (HKLM\SOFTWARE\HexaDesk, valor Perfil) lido pelo programa ao iniciar.
# Fica no registro porque o instalador interno do RustDesk apaga a pasta do
# programa inteira em toda instalacao. Devolve $true se mudou.
function Gravar-Perfil([string]$perfil) {
    $atual = ''
    try { $atual = [string](Get-ItemPropertyValue -LiteralPath $RegApp -Name 'Perfil' -ErrorAction Stop) } catch {}
    if ($atual -eq $perfil) { return $false }
    if (-not (Test-Path -LiteralPath $RegApp)) { New-Item -Path $RegApp -Force | Out-Null }
    Set-ItemProperty -LiteralPath $RegApp -Name 'Perfil' -Value $perfil -Type String
    return $true
}

# Pergunta a senha permanente. Vazio = aleatoria (1a vez) ou mantem a atual.
function Perguntar-Senha([bool]$jaDefinida) {
    $texto = if ($jaDefinida) { 'Deseja aplicar uma senha? (nao preencher mantem a senha atual)' }
             else { 'Deseja aplicar uma senha? (nao preencher vai gerar uma senha aleatoria)' }
    while ($true) {
        $s = ''
        try { $s = [string](Read-Host $texto) } catch { return $null }
        $s = $s.Trim()
        if (-not $s) { return $null }
        if ($s.Length -lt 6 -or $s -match '\s') { Write-Host 'A senha precisa ter 6 caracteres ou mais, sem espacos.' -ForegroundColor Yellow; continue }
        return $s
    }
}

function Obter-Id {
    for ($t = 0; $t -lt 6; $t++) {
        $id = (App @('--get-id') 20).Trim()
        if ($id -match '^\d{6,}$') { return $id }
        Start-Sleep -Seconds 5
    }
    return '(abra o HexaDesk para ver o ID)'
}

function Proteger-Pasta([string]$pasta) {
    # Somente SYSTEM e Administradores: a tarefa agendada roda o script desta pasta como SYSTEM.
    Confirmar-Nosso $pasta
    # Somente na pasta: (OI)(CI) aplicado a um ARQUIVO zera as permissoes dele (ninguem le).
    & icacls.exe $pasta /inheritance:r /grant:r '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' /Q | Out-Null
    # O conteudo passa a herdar da pasta (repara tambem arquivos sem permissao de versoes anteriores).
    & icacls.exe (Join-Path $pasta '*') /reset /T /C /Q | Out-Null
}

function Registrar-Tarefa {
    $acao = New-ScheduledTaskAction -Execute "$env:SystemRoot\System32\cmd.exe" -Argument "/c `"`"$CopiaBat`" /auto`""
    $boot = New-ScheduledTaskTrigger -AtStartup
    $boot.Delay = 'PT10M'
    $dia = New-ScheduledTaskTrigger -Daily -At $Cfg.HoraDiaria -RandomDelay (New-TimeSpan -Hours 2)
    $quem = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
    $conf = New-ScheduledTaskSettingsSet -StartWhenAvailable -RunOnlyIfNetworkAvailable -AllowStartIfOnBatteries `
        -DontStopIfGoingOnBatteries -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Minutes 30)
    Register-ScheduledTask -TaskPath $TarefaDir -TaskName $Tarefa -Action $acao -Trigger @($boot, $dia) `
        -Principal $quem -Settings $conf -Description "Mantem o $Nome atualizado (somente o $Nome)." -Force | Out-Null
}

function Remover-Tarefa {
    if (Get-ScheduledTask -TaskPath $TarefaDir -TaskName $Tarefa -ErrorAction SilentlyContinue) {
        Unregister-ScheduledTask -TaskPath $TarefaDir -TaskName $Tarefa -Confirm:$false
    }
    # remove a pasta \HexaDesk\ do Agendador se ficou vazia
    try {
        $svc = New-Object -ComObject Schedule.Service; $svc.Connect()
        $pasta = $svc.GetFolder($TarefaDir.TrimEnd('\'))
        if ($pasta.GetTasks(1).Count -eq 0 -and $pasta.GetFolders(0).Count -eq 0) { $svc.GetFolder('\').DeleteFolder($Nome, 0) }
    } catch {}
}

# Mantem em ProgramData a copia do script usada pela tarefa agendada.
# Preferencia: a versao publicada no manifesto (conferida por SHA256).
function Atualizar-Script($m) {
    $temScript = ($m.PSObject.Properties.Name -contains 'script_url') -and $m.script_url -and
                 ($m.PSObject.Properties.Name -contains 'script_sha256') -and ($m.script_sha256 -match '^[0-9a-fA-F]{64}$')
    $atual = ''
    if (Test-Path -LiteralPath $CopiaBat) { $atual = Hash-Arquivo $CopiaBat }
    if ($temScript) {
        if ($atual -eq $m.script_sha256.ToLower()) { return }
        Acao 'Atualizando o script de manutencao do HexaDesk' {
            $novo = Join-Path $Temp 'instalar-hexadesk.bat'
            Baixar $m.script_url $novo
            if ((Hash-Arquivo $novo) -ne $m.script_sha256.ToLower()) { throw 'SHA256 do script publicado nao confere.' }
            Copy-Item -LiteralPath $novo -Destination $CopiaBat -Force
        }
    } elseif ($Cfg.SenhaPadrao) {
        # Copia interna com senha fixa: nunca fica salva na maquina.
        Log 'Script com senha fixa: a copia de manutencao nao foi gravada (aguardando a versao publicada).' 'AVISO'
    } elseif ($env:HX_SELF -and ($env:HX_SELF -ne $CopiaBat) -and ($atual -ne (Hash-Arquivo $env:HX_SELF))) {
        Acao 'Copiando o script de manutencao para ProgramData' {
            Copy-Item -LiteralPath $env:HX_SELF -Destination $CopiaBat -Force
        }
    }
}

# ============================================================ STATUS
function Executar-Status {
    $e = Ler-Estado
    $vi = 'nao instalado'
    if (Instalado) { $vi = 'desconhecida'; if ($e) { $vi = $e.versao } }
    Write-Host "$Nome instalado : $vi"
    try { $m = Ler-Manifesto; Write-Host "$Nome disponivel: $($m.versao) (RustDesk $($m.versao_rustdesk))" }
    catch { Write-Host "Manifesto      : erro - $($_.Exception.Message)" }
    if ($e -and ($e.PSObject.Properties.Name -contains 'perfil')) { Write-Host "Perfil         : $(Nome-Perfil $e.perfil)" }
    if (Servico-Existe) { Write-Host "Servico        : $((Get-Service $Servico).Status)" } else { Write-Host 'Servico        : ausente' }
    $t = Get-ScheduledTask -TaskPath $TarefaDir -TaskName $Tarefa -ErrorAction SilentlyContinue
    if ($t) { Write-Host "Tarefa         : $TarefaDir$Tarefa ($($t.State))" } else { Write-Host 'Tarefa         : ausente' }
    Write-Host "Log            : $Log"
}

# ============================================================ DESINSTALAR
function Limpar-Restos {
    $svc = Get-CimInstance Win32_Service -Filter "Name='$Servico'" -ErrorAction SilentlyContinue
    if ($svc) {
        if ($svc.PathName -notlike "*$PastaApp\*") { Log "Servico $Servico aponta para fora de $PastaApp; nao removido." 'AVISO' }
        else { Parar-Servico; & sc.exe delete $Servico | Out-Null }
    }
    if (Test-Path -LiteralPath $RegUninst) { Remove-Item -LiteralPath $RegUninst -Recurse -Force -ErrorAction SilentlyContinue }
    if (Test-Path -LiteralPath $RegApp) { Remove-Item -LiteralPath $RegApp -Recurse -Force -ErrorAction SilentlyContinue }
    $menu = Join-Path $env:ProgramData "Microsoft\Windows\Start Menu\Programs"
    foreach ($c in (Join-Path $menu $Nome), (Join-Path $menu "Startup\$Nome Tray.lnk"), (Join-Path $env:PUBLIC "Desktop\$Nome.lnk")) {
        if (Test-Path -LiteralPath $c) { Remove-Item -LiteralPath $c -Recurse -Force -ErrorAction SilentlyContinue }
    }
    $ext = $Nome.ToLower()
    foreach ($k in "Registry::HKEY_CLASSES_ROOT\.$ext", "Registry::HKEY_CLASSES_ROOT\$ext") {
        if (Test-Path -LiteralPath $k) { Remove-Item -LiteralPath $k -Recurse -Force -ErrorAction SilentlyContinue }
    }
    & netsh.exe advfirewall firewall delete rule name="$Nome Service" | Out-Null
}

function Executar-Desinstalar {
    Confirmar-Nosso $PastaApp; Confirmar-Nosso $Dados
    if (Test-Path -LiteralPath $Exe) {
        Acao "Desinstalando o $Nome" {
            Parar-Nosso
            Start-Process -FilePath $Exe -ArgumentList '--uninstall' -WindowStyle Hidden | Out-Null
            for ($t = 0; $t -lt 60 -and (Test-Path -LiteralPath $RegUninst); $t++) { Start-Sleep -Seconds 2 }
        }
    }
    Acao 'Removendo tarefa agendada' { Remover-Tarefa }
    Acao 'Removendo arquivos restantes' {
        foreach ($p in $PastaApp, $Dados) {
            if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Recurse -Force -ErrorAction SilentlyContinue }
        }
    }
    # Mesmos itens que o desinstalador oficial remove, para quando ele nao rodou
    # (exe ausente ou instalacao interrompida). Somente nomes exatos do produto.
    Acao 'Removendo atalhos, registro e regras restantes' { Limpar-Restos }
    if (-not $Simular) {
        if ((Test-Path -LiteralPath $RegUninst) -or (Servico-Existe)) { Log "Desinstalacao incompleta: verifique 'Aplicativos instalados'." 'AVISO'; return 1 }
        Log "$Nome removido. Configuracao do usuario (ID) mantida em %AppData%\$Nome." 'OK'
    }
    return 0
}

# ============================================================ INSTALAR / ATUALIZAR
function Executar-Instalar {
    if (-not [Environment]::Is64BitOperatingSystem) { throw "O $Nome requer Windows 64 bits." }
    $jaInstalado = Instalado
    $estadoAnterior = Ler-Estado

    # Desinstalado pelo usuario (Painel de Controle) -> a tarefa se remove e nao reinstala.
    if ($Auto -and -not $jaInstalado -and -not (Test-Path -LiteralPath $Exe)) {
        Log "$Nome nao esta mais instalado: removendo a tarefa de atualizacao." 'AVISO'
        if (-not $Simular) { Remover-Tarefa; Remove-Item -LiteralPath $Dados -Recurse -Force -ErrorAction SilentlyContinue }
        return 0
    }

    Progresso 2
    Log "Consultando a versao publicada do $Nome..."
    $m = Ler-Manifesto
    Progresso 8
    $versaoInstalada = $null
    if ($jaInstalado -and $estadoAnterior) { $versaoInstalada = $estadoAnterior.versao }
    $precisa = (-not $jaInstalado) -or ($versaoInstalada -ne $m.versao) -or (-not (Servico-Existe))
    if ($jaInstalado) { Log "Instalado: $(if ($versaoInstalada) { $versaoInstalada } else { 'versao desconhecida' }) | Publicado: $($m.versao)" }
    else { Log "Nao instalado | Publicado: $($m.versao)" }

    # Perfil: parametro (/cliente, /suporte) ou Cfg.Perfil; senao pergunta.
    # A tarefa automatica mantem o atual (sem registro = Suporte, como antes).
    # Silencioso sem perfil: mantem o atual ou, na primeira vez, Cliente.
    $perfilAnterior = $null
    if ($estadoAnterior -and ($estadoAnterior.PSObject.Properties.Name -contains 'perfil')) { $perfilAnterior = [string]$estadoAnterior.perfil }
    $perfil = [string]$Cfg.Perfil
    if ($perfil -and $perfil -notin 'cliente', 'suporte') { throw "Perfil invalido: '$perfil' (use cliente ou suporte)." }
    if (-not $perfil) {
        if (-not $Auto -and -not $Simular -and -not $Silencioso) { $perfil = Perguntar-Perfil $perfilAnterior }
        elseif ($perfilAnterior) { $perfil = $perfilAnterior }
        elseif ($Silencioso) { $perfil = 'cliente' }
        else { $perfil = 'suporte' }
    }
    Log "Perfil: $(Nome-Perfil $perfil)"

    # Senha permanente (so Suporte): perguntada no inicio (antes do download).
    # Vazio = aleatoria na 1a vez, ou mantem a atual. A copia interna (SenhaPadrao)
    # e o modo silencioso nao perguntam. O Cliente usa so a senha de uso unico.
    $senhaDefinida = $false
    if ($estadoAnterior -and ($estadoAnterior.PSObject.Properties.Name -contains 'senha_definida')) { $senhaDefinida = [bool]$estadoAnterior.senha_definida }
    $senhaEscolhida = $null
    if (-not $Auto -and -not $Simular -and -not $Silencioso -and -not $Cfg.SenhaPadrao -and $perfil -eq 'suporte') { $senhaEscolhida = Perguntar-Senha $senhaDefinida }

    if (-not (Test-Path -LiteralPath $Dados)) { Acao "Criando $Dados" { New-Item -ItemType Directory -Path $Dados -Force | Out-Null } }
    if ((Test-Path -LiteralPath $Dados) -and -not $Simular) { Proteger-Pasta $Dados }

    if ($precisa) {
        if ($Auto -and $jaInstalado -and (Sessao-Ativa)) {
            Log 'Ha uma conexao remota ativa: atualizacao adiada para a proxima verificacao.' 'AVISO'
            return 0
        }
        $setup = Join-Path $Temp (Split-Path $m.url -Leaf)
        Acao "Baixando $Nome $($m.versao)" {
            Baixar $m.url $setup 10 60
            Progresso 60
            $h = Hash-Arquivo $setup
            if ($h -ne $m.sha256.ToLower()) { throw "SHA256 do instalador nao confere (esperado $($m.sha256), obtido $h). Nada foi instalado." }
            Log 'Arquivo verificado (SHA256 ok).' 'OK'
        }
        Acao "Instalando $Nome $($m.versao) (somente o $Nome e parado)" {
            if ($jaInstalado) { Parar-Nosso }
            # printer=0: nao instala a impressora virtual (driver compartilhado com o RustDesk).
            Progresso 62
            $p = Start-Process -FilePath $setup -ArgumentList '--silent-install', 'printer=0' -PassThru -WindowStyle Hidden
            [void]$p.WaitForExit(300000)
            Progresso 72
            for ($t = 0; $t -lt 90 -and -not ((Test-Path -LiteralPath $Exe) -and (Test-Path -LiteralPath $RegUninst)); $t++) { Start-Sleep -Seconds 2 }
            if (-not ((Test-Path -LiteralPath $Exe) -and (Test-Path -LiteralPath $RegUninst))) { throw "Instalacao nao encontrada em $PastaApp." }
            for ($t = 0; $t -lt 15 -and -not (Servico-Existe); $t++) { Start-Sleep -Seconds 2 }
            if (-not (Servico-Existe)) {
                Log 'Servico ausente apos instalar: instalando o servico.' 'AVISO'
                App @('--install-service') 120 | Out-Null
            }
        }
    } else {
        Log "$Nome ja esta na versao publicada." 'OK'
    }

    # ---- reparo / configuracao (toda execucao)
    Progresso 80
    if (-not $Simular) {
        # O programa le o perfil ao iniciar: se mudou, reinicia so o HexaDesk.
        if (Gravar-Perfil $perfil) {
            Log "Aplicando o perfil $(Nome-Perfil $perfil) (reiniciando o HexaDesk)"
            Parar-Nosso
        }
        Garantir-Servico
    }
    Progresso 85
    Acao 'Aplicando politicas da empresa' {
        $opcoes = $Cfg.Opcoes[$perfil]
        foreach ($k in $opcoes.Keys) { App @('--option', $k, [string]$opcoes[$k]) | Out-Null }
    }

    # Senha permanente (so Suporte): a digitada sempre vale; sem senha digitada,
    # so na primeira vez. A tarefa automatica (/auto) nunca troca a senha.
    $senhaNova = $senhaEscolhida
    if (-not $senhaNova -and -not $senhaDefinida -and -not $Auto -and $perfil -eq 'suporte') {
        $senhaNova = $Cfg.SenhaPadrao
        if (-not $senhaNova) { $senhaNova = Nova-Senha }
    }
    if ($senhaNova) {
        Acao 'Definindo a senha permanente' { App @('--password', $senhaNova) | Out-Null }
        $senhaDefinida = $true
    }

    Progresso 90
    Atualizar-Script $m
    Progresso 94
    Acao 'Registrando a tarefa de atualizacao automatica' { Registrar-Tarefa }
    Progresso 97

    if ($Simular) { Log 'Simulacao concluida: nada foi alterado.' 'OK'; return 0 }

    [ordered]@{
        nome = $Nome; versao = $m.versao; versao_rustdesk = $m.versao_rustdesk
        sha256 = $m.sha256.ToLower(); senha_definida = $senhaDefinida
        perfil = $perfil
        atualizado_em = (Get-Date).ToString('s')
    } | ConvertTo-Json | Set-Content -LiteralPath $Estado -Encoding UTF8

    $id = Obter-Id
    Log "$Nome $($m.versao) pronto. ID: $id" 'OK'
    Progresso 100
    if (-not $Auto -and -not $Silencioso) {
        Write-Host ''
        Write-Host '=======================================================' -ForegroundColor Green
        Write-Host "  $Nome instalado e configurado!"
        Write-Host "  Computador : $env:COMPUTERNAME"
        Write-Host "  Versao     : $($m.versao)"
        Write-Host "  Perfil     : $(Nome-Perfil $perfil)"
        Write-Host "  ID         : $id"
        if ($perfil -eq 'cliente') { Write-Host '  Senha      : de uso unico (aparece na janela do HexaDesk)' }
        elseif ($senhaNova) { Write-Host "  Senha      : $senhaNova" }
        else { Write-Host '  Senha      : (mantida - nao foi alterada)' }
        Write-Host '  Atualizacao: automatica (tarefa agendada diaria)'
        Write-Host '=======================================================' -ForegroundColor Green
        if ($senhaNova) { Write-Host '  Anote o ID e a senha e envie ao suporte.' -ForegroundColor Yellow }
    }
    if (-not $Auto) {
        # Abre o app como o usuario logado (nao elevado).
        Start-Process -FilePath "$env:SystemRoot\explorer.exe" -ArgumentList "`"$Exe`""
    }
    return 0
}

# ============================================================ PRINCIPAL
try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    [Net.WebRequest]::DefaultWebProxy.Credentials = [Net.CredentialCache]::DefaultCredentials
} catch {}

$script:Trava = New-Object Threading.Mutex($false, "Global\$Nome-Instalador")
try {
    if (-not $script:Trava.WaitOne(0)) { Log 'Outra execucao do instalador esta em andamento.' 'AVISO'; $script:Trava = $null; Finalizar 2 }
} catch [Threading.AbandonedMutexException] {}

New-Item -ItemType Directory -Path $Temp -Force | Out-Null
if (-not $Auto -and -not $Silencioso) {
    Write-Host "=== $Nome - instalador (Hexainfo) ===" -ForegroundColor Cyan
    if ($Simular) { Write-Host '(modo simulacao: nada sera alterado)' -ForegroundColor Yellow }
}
$codigo = 1
try {
    switch ($Modo) {
        'status'      { Executar-Status; $codigo = 0 }
        'desinstalar' { $codigo = Executar-Desinstalar }
        default       { $codigo = Executar-Instalar }
    }
    # funcoes PowerShell devolvem toda a saida: o codigo e o ultimo valor
    $codigo = [int]@($codigo)[-1]
} catch {
    Log "Falha: $($_.Exception.Message) (linha $($_.InvocationInfo.ScriptLineNumber): $($_.InvocationInfo.Line.Trim()))" 'ERRO'
    Log "Detalhes no log: $Log" 'ERRO'
    $codigo = 1
}
Finalizar $codigo
