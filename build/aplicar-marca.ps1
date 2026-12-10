<#
.SYNOPSIS
  Aplica a marca HexaDesk em uma copia do codigo-fonte oficial do RustDesk.

.DESCRIPTION
  Transforma o fonte do RustDesk (github.com/rustdesk/rustdesk, em uma tag de
  release) no cliente "HexaDesk":

    1. Nome do aplicativo (APP_NAME)  -> pasta, servico, registro, firewall,
       configuracao, atalhos e protocolo passam a usar "HexaDesk". E isso que
       permite o HexaDesk conviver com um RustDesk ja instalado sem conflito.
    2. Servidor e chave embutidos     -> lidos dos GitHub Secrets HX_SERVIDOR e
       HX_CHAVE so na compilacao (nunca ficam no fonte nem no repositorio) e
       travados: nao podem ser trocados no cliente. Perfil Cliente (modo
       compacto, so recebe conexoes) ou Suporte, conforme o valor Perfil que o
       instalador grava em HKLM\SOFTWARE\HexaDesk.
    3. Icone e logo                   -> arquivos da pasta ..\marca.
    4. Informacoes do executavel      -> ProductName/CompanyName/FileDescription.
    5. CI enxuto (opcional)           -> remove os workflows do RustDesk e deixa
       apenas o build Windows + o workflow hexadesk-build.yml.

  Cada substituicao exige que o texto original exista exatamente como esperado.
  Se o RustDesk mudar o codigo numa versao futura o script PARA com erro
  explicando o que nao encontrou - nunca gera um build pela metade.

.PARAMETER Origem
  Pasta raiz do fonte do RustDesk (com o submodulo libs/hbb_common).

.PARAMETER SemWorkflows
  Nao mexe em .github/workflows (use para build local).

.EXAMPLE
  .\aplicar-marca.ps1 -Origem C:\src\rustdesk
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Origem,
    [string]$Config = (Join-Path $PSScriptRoot 'hexadesk.config.json'),
    [string]$Marca = (Join-Path (Split-Path $PSScriptRoot -Parent) 'marca'),
    [switch]$SemWorkflows
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2

function Escrever-Passo([string]$t) { Write-Host "==> $t" -ForegroundColor Cyan }

function Ler-Texto([string]$caminho) {
    if (-not (Test-Path -LiteralPath $caminho)) { throw "Arquivo nao encontrado: $caminho" }
    return [IO.File]::ReadAllText($caminho, [Text.Encoding]::UTF8)
}
function Gravar-Texto([string]$caminho, [string]$texto) {
    [IO.File]::WriteAllText($caminho, $texto, (New-Object Text.UTF8Encoding($false)))
}

# Substitui um trecho literal que precisa existir EXATAMENTE uma vez.
function Substituir([string]$arquivo, [string]$antigo, [string]$novo) {
    $caminho = Join-Path $Origem $arquivo
    $texto = Ler-Texto $caminho
    $qtd = ([regex]::Matches($texto, [regex]::Escape($antigo))).Count
    if ($qtd -ne 1) {
        throw "[$arquivo] esperado 1 ocorrencia de:`n    $antigo`nencontrado: $qtd. O RustDesk mudou este trecho - revise aplicar-marca.ps1."
    }
    Gravar-Texto $caminho ($texto.Replace($antigo, $novo))
    Write-Host "    ok  $arquivo"
}

# Substitui por regex (uma ocorrencia obrigatoria).
function Substituir-Regex([string]$arquivo, [string]$padrao, [string]$novo) {
    $caminho = Join-Path $Origem $arquivo
    $texto = Ler-Texto $caminho
    $qtd = ([regex]::Matches($texto, $padrao)).Count
    if ($qtd -ne 1) {
        throw "[$arquivo] esperado 1 ocorrencia do padrao:`n    $padrao`nencontrado: $qtd. Revise aplicar-marca.ps1."
    }
    Gravar-Texto $caminho ([regex]::Replace($texto, $padrao, $novo))
    Write-Host "    ok  $arquivo"
}

# ---------------------------------------------------------------- validacoes
$Origem = (Resolve-Path -LiteralPath $Origem).Path
$cfg = Get-Content -LiteralPath $Config -Raw | ConvertFrom-Json
foreach ($campo in 'nome', 'empresa') {
    if (-not $cfg.$campo) { throw "Campo '$campo' vazio em $Config" }
}
if ($cfg.nome -notmatch '^[A-Za-z][A-Za-z0-9]{2,30}$') {
    throw "Nome '$($cfg.nome)' invalido: use apenas letras/numeros (vira nome de servico e de pasta)."
}
if ($cfg.nome -eq 'RustDesk') { throw 'O nome nao pode ser RustDesk (perderia o isolamento).' }
if (-not (Test-Path (Join-Path $Origem 'libs/hbb_common/src/config.rs'))) {
    throw "Submodulo libs/hbb_common ausente em $Origem (use git clone --recurse-submodules)."
}
$ico = Join-Path $Marca 'icone.ico'
if (-not (Test-Path -LiteralPath $ico)) { throw "Icone nao encontrado: $ico" }

$nome = $cfg.nome

# ---------------------------------------------------------------- 1..2 nucleo
Escrever-Passo "Nome do aplicativo: $nome"
Substituir 'libs/hbb_common/src/config.rs' `
    'pub static ref APP_NAME: RwLock<String> = RwLock::new("RustDesk".to_owned());' `
    "pub static ref APP_NAME: RwLock<String> = RwLock::new(`"$nome`".to_owned());"

# Servidor e chave NAO ficam no fonte nem no repositorio: o compilador le das
# variaveis HX_SERVIDOR e HX_CHAVE, que o build preenche com os GitHub Secrets
# de mesmo nome (o hexadesk-build.yml para se estiverem vazios).
Escrever-Passo 'Servidor e chave: lidos dos secrets HX_SERVIDOR / HX_CHAVE na compilacao'
Substituir-Regex 'libs/hbb_common/src/config.rs' `
    'pub const RENDEZVOUS_SERVERS: &\[&str\] = &\[[^\]]*\];' `
    'pub const RENDEZVOUS_SERVERS: &[&str] = &[match option_env!("HX_SERVIDOR") { Some(s) => s, None => "" }];'
Substituir-Regex 'libs/hbb_common/src/config.rs' `
    'pub const RS_PUB_KEY: &str = "[^"]*";' `
    'pub const RS_PUB_KEY: &str = match option_env!("HX_CHAVE") { Some(s) => s, None => "" };'

# Servidor travado + perfil Cliente/Suporte. Roda no inicio de todo processo
# (interface, servico e bandeja), no lugar do custom.txt assinado do RustDesk.
#  - Servidor, relay e chave entram como "override": nao podem ser trocados na
#    tela nem por --option.
#  - Valor Perfil em HKLM\SOFTWARE\<nome> (gravado pelo instalador; so administrador
#    altera, todo usuario le) com "cliente" = modo compacto: so recebe conexoes,
#    janela pequena com ID e senha e sem as abas de seguranca, rede e servidor.
#    Nao fica na pasta do programa porque o instalador interno do RustDesk apaga
#    a pasta inteira (rd /s /q) em toda instalacao e atualizacao.
Escrever-Passo 'Servidor travado e perfil Cliente/Suporte (registro)'
Substituir 'src/common.rs' 'pub fn load_custom_client() {' ("pub fn load_custom_client() {`n" + @'
    {
        let mut s = config::OVERWRITE_SETTINGS.write().unwrap();
        if !config::RENDEZVOUS_SERVERS[0].is_empty() {
            s.insert("custom-rendezvous-server".to_owned(), config::RENDEZVOUS_SERVERS[0].to_owned());
            s.insert("relay-server".to_owned(), config::RENDEZVOUS_SERVERS[0].to_owned());
        }
        if !config::RS_PUB_KEY.is_empty() {
            s.insert("key".to_owned(), config::RS_PUB_KEY.to_owned());
        }
    }
    #[cfg(windows)]
    let perfil: String = winreg::RegKey::predef(winreg::enums::HKEY_LOCAL_MACHINE)
        .open_subkey("SOFTWARE\\__NOME__")
        .and_then(|k| k.get_value::<String, _>("Perfil"))
        .unwrap_or_default();
    #[cfg(not(windows))]
    let perfil = String::new();
    if perfil.trim().eq_ignore_ascii_case("cliente") {
        config::HARD_SETTINGS
            .write()
            .unwrap()
            .insert("conn-type".to_owned(), "incoming".to_owned());
        let mut b = config::BUILTIN_SETTINGS.write().unwrap();
        for k in [
            "hide-security-settings",
            "hide-network-settings",
            "hide-server-settings",
            "hide-proxy-settings",
            "hide-websocket-settings",
            "hide-stop-service",
        ] {
            b.insert(k.to_owned(), "Y".to_owned());
        }
    }

'@.Replace("`r`n", "`n").Replace('__NOME__', $nome))

# Processo auxiliar do modo privacidade: o RustDesk encerra esse processo pelo
# NOME (taskkill /IM) ao instalar/desinstalar. Com nome proprio, nunca atinge
# o de outro RustDesk instalado na maquina.
Escrever-Passo 'Processo auxiliar com nome proprio'
$broker = "RuntimeBroker_$($nome.ToLower()).exe"
Substituir 'src/privacy_mode/win_topmost_window.rs' '"RuntimeBroker_rustdesk.exe"' "`"$broker`""
$pm = Join-Path $Origem 'libs/portable/src/main.rs'
$t = Ler-Texto $pm
$qtd = ([regex]::Matches($t, [regex]::Escape('"RuntimeBroker_rustdesk.exe"'))).Count
if ($qtd -ne 2) { throw "[libs/portable/src/main.rs] esperado 2 ocorrencias de RuntimeBroker_rustdesk.exe, encontrado $qtd. Revise aplicar-marca.ps1." }
Gravar-Texto $pm ($t.Replace('"RuntimeBroker_rustdesk.exe"', "`"$broker`""))
Write-Host '    ok  libs/portable/src/main.rs'

# ---------------------------------------------------------------- 3 icones
Escrever-Passo 'Icones e logo'
foreach ($destino in 'res/icon.ico', 'res/tray-icon.ico', 'flutter/windows/runner/resources/app_icon.ico') {
    Copy-Item -LiteralPath $ico -Destination (Join-Path $Origem $destino) -Force
    Write-Host "    ok  $destino"
}

# PNGs: usa marca/icone.png se existir; senao extrai do .ico.
Add-Type -AssemblyName System.Drawing
$png = Join-Path $Marca 'icone.png'
if (Test-Path -LiteralPath $png) {
    $base = [Drawing.Image]::FromFile($png)
} else {
    $icone = New-Object Drawing.Icon($ico, 256, 256)
    $base = $icone.ToBitmap()
}
function Salvar-Png([int]$lado, [string]$destino) {
    $bmp = New-Object Drawing.Bitmap($lado, $lado)
    $g = [Drawing.Graphics]::FromImage($bmp)
    $g.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $g.SmoothingMode = [Drawing.Drawing2D.SmoothingMode]::HighQuality
    $g.Clear([Drawing.Color]::Transparent)
    $g.DrawImage($base, 0, 0, $lado, $lado)
    $g.Dispose()
    $bmp.Save((Join-Path $Origem $destino), [Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()
    Write-Host "    ok  $destino ($lado px)"
}
Salvar-Png 32  'res/32x32.png'
Salvar-Png 64  'res/64x64.png'
Salvar-Png 128 'res/128x128.png'
Salvar-Png 256 'res/128x128@2x.png'
Salvar-Png 512 'res/icon.png'
Salvar-Png 512 'res/mac-icon.png'
# A tela do app carrega assets/icon.png antes do icon.svg do RustDesk.
Salvar-Png 256 'flutter/assets/icon.png'
$base.Dispose()

# Logo da tela inicial (opcional, exibido em ate 300x60). Sem ele a tela mostra so o icone.
# logo_light.png = tema claro, logo_dark.png = tema escuro, logo.png = padrao.
foreach ($l in 'logo.png', 'logo_light.png', 'logo_dark.png') {
    $logo = Join-Path $Marca $l
    if (Test-Path -LiteralPath $logo) {
        Copy-Item -LiteralPath $logo -Destination (Join-Path $Origem "flutter/assets/$l") -Force
        Write-Host "    ok  flutter/assets/$l"
    }
}

# ---------------------------------------------------------------- 4 versao do exe
Escrever-Passo 'Informacoes do executavel (Runner.rc)'
$rc = 'flutter/windows/runner/Runner.rc'
Substituir-Regex $rc 'VALUE "CompanyName", "[^"]*"'     "VALUE `"CompanyName`", `"$($cfg.empresa)`""
Substituir-Regex $rc 'VALUE "FileDescription", "[^"]*"' "VALUE `"FileDescription`", `"$nome`""
Substituir-Regex $rc 'VALUE "ProductName", "[^"]*"'     "VALUE `"ProductName`", `"$nome`""
Substituir-Regex $rc 'VALUE "OriginalFilename", "[^"]*"' "VALUE `"OriginalFilename`", `"$nome.exe`""


# ---------------------------------------------------------------- 5 CI
if (-not $SemWorkflows) {
    Escrever-Passo 'Workflows: somente build Windows'
    $wfDir = Join-Path $Origem '.github/workflows'
    $manter = @('flutter-build.yml', 'bridge.yml', 'third-party-RustDeskTempTopMostWindow.yml')
    Get-ChildItem -LiteralPath $wfDir -File | Where-Object { $manter -notcontains $_.Name } | ForEach-Object {
        Remove-Item -LiteralPath $_.FullName -Force
        Write-Host "    del $($_.Name)"
    }

    # Mantem so os jobs necessarios ao Windows dentro do flutter-build.yml.
    $jobsManter = @('validate-update-metadata-keys', 'generate-bridge', 'build-RustDeskTempTopMostWindow', 'build-for-windows-flutter')
    $fb = Join-Path $wfDir 'flutter-build.yml'
    $linhas = [IO.File]::ReadAllLines($fb, [Text.Encoding]::UTF8)
    $saida = New-Object Collections.Generic.List[string]
    $emJobs = $false; $copiar = $true; $vistos = @()
    foreach ($l in $linhas) {
        if ($l -match '^jobs:\s*$') { $emJobs = $true; $saida.Add($l); continue }
        if ($emJobs -and $l -match '^  ([A-Za-z0-9_-]+):\s*$') {
            $copiar = $jobsManter -contains $Matches[1]
            if ($copiar) { $vistos += $Matches[1] }
        }
        if ($emJobs -and $l -match '^\S') { $emJobs = $false; $copiar = $true }
        if ($copiar) { $saida.Add($l) }
    }
    $faltando = $jobsManter | Where-Object { $vistos -notcontains $_ }
    if ($faltando) { throw "flutter-build.yml nao tem os jobs: $($faltando -join ', '). Revise aplicar-marca.ps1." }
    $texto = ($saida -join "`n") + "`n"
    foreach ($m in [regex]::Matches($texto, '(?m)^    needs:\s*\[([^\]]*)\]')) {
        foreach ($dep in ($m.Groups[1].Value -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })) {
            if ($jobsManter -notcontains $dep) { throw "Job mantido depende de '$dep', que foi removido. Revise aplicar-marca.ps1." }
        }
    }
    Gravar-Texto $fb $texto
    Write-Host "    ok  flutter-build.yml (jobs: $($jobsManter -join ', '))"

    # Nome do executavel: o instalador interno do RustDesk copia a pasta sem renomear
    # o exe, mas atalhos, servico e desinstalador apontam para <APP_NAME>.exe (o oficial
    # so funciona porque o Windows nao diferencia rustdesk.exe de RustDesk.exe).
    # O build continua gerando rustdesk.exe (o passo do MSI depende disso); so o
    # instalador que publicamos e empacotado com o exe ja renomeado.
    $wfRel = '.github/workflows/flutter-build.yml'

    # Build ARM64 removido: nossos instaladores sao so x64, e o passo de ARM64 do
    # RustDesk quebra com o Flutter novo (update_dart_sdk.ps1 sumiu). Como o job
    # publicar exige todos os jobs com sucesso, uma falha no ARM64 travava a release.
    Substituir-Regex $wfRel '(?m)^          - \{\r?\n              target: aarch64-pc-windows-msvc,(?:\r?\n(?!          - |    steps:).*)*\r?\n' ''
    Substituir $wfRel 'python3 ./generate.py -f ../../rustdesk/ -o . -e ../../rustdesk/rustdesk.exe' ("mv ../../rustdesk/rustdesk.exe ../../rustdesk/$nome.exe`n" +
        "          python3 ./generate.py -f ../../rustdesk/ -o . -e ../../rustdesk/$nome.exe`n" +
        "          mv ../../rustdesk/$nome.exe ../../rustdesk/rustdesk.exe")

    # Servidor e chave so existem como GitHub Secrets: entram como variaveis de
    # ambiente da compilacao (option_env! no config.rs). O log mostra '***'.
    Substituir-Regex $wfRel '(?m)^env:(\r?\n)' 'env:$1  HX_SERVIDOR: $${{ secrets.HX_SERVIDOR }}$1  HX_CHAVE: $${{ secrets.HX_CHAVE }}$1'

    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'hexadesk-build.yml') -Destination (Join-Path $wfDir 'hexadesk-build.yml') -Force
    Write-Host '    ok  hexadesk-build.yml'
}

Write-Host ''
Write-Host "Marca $nome aplicada em $Origem" -ForegroundColor Green
