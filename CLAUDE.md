# HexaDesk: contexto para o Claude

Projeto da Hexainfo: o cliente RustDesk compilado com nome, ícone e servidor próprios. A instalação é isolada e se atualiza sozinha.
O `README.md` é o manual completo para pessoas. Este arquivo resume o que um agente precisa para **instalar, configurar e manter** o projeto sem repetir erros já resolvidos.

Idioma: tudo em **português** (respostas, commits, textos do instalador). Nos scripts `.bat`/`.ps1`, as mensagens ficam **sem acentos** (são ASCII).

---

## 1. Regras invioláveis

1. **Nunca alterar, parar ou remover outro RustDesk** da máquina. Processos são identificados pelo **caminho** (`C:\Program Files\HexaDesk\`), nunca pelo nome da imagem. Serviço, registro, atalhos e firewall: só nomes exatos do HexaDesk.
2. **Servidor e chave nunca entram no repositório**, nem em histórico, branch `build/*`, manifesto, README ou neste arquivo. Eles existem só nos GitHub Secrets `HX_SERVIDOR` e `HX_CHAVE`.
3. **Nenhuma senha no git.**
   - `SenhaPadrao` fica **vazia** no `.bat` publicado, que gera uma senha aleatória por máquina.
   - O suporte usa uma cópia `instalar-hexadesk-interno.bat` com a senha fixa. O `.gitignore` já ignora `*-interno.bat`.
   - A pasta `Referencias/` do projeto original tem um `.bat` antigo com a **senha corporativa em texto puro**: nunca copie nem faça commit dela.
4. **Sem resíduos**: tudo o que é temporário é apagado. A desinstalação remove só o que é do HexaDesk.
5. **Commit e push só quando o usuário pedir.** Comandos que exigem administrador, o usuário roda no PowerShell dele e cola a saída.

---

## 2. Estrutura

```
instalar-hexadesk.bat        instala/atualiza/repara/desinstala (polyglot .bat + PowerShell)
build/hexadesk.config.json   nome, empresa, repositorio (sem servidor/chave)
build/aplicar-marca.ps1      aplica TODAS as mudancas no fonte oficial do RustDesk
build/hexadesk-build.yml     workflow de build (copiado para o branch build/<versao>)
build/gerar-variante.ps1     gera copia com outro nome (ex.: ZuperDesk, o piloto)
.github/workflows/hexadesk-sync.yml   verifica todo dia se saiu RustDesk novo
marca/                       icone.ico, icone.png, logo*.png (direitos reservados, fora da AGPL)
testes/verificar-isolamento.ps1  -Antes / -Depois: prova que o RustDesk ficou intacto
testes/teste-completo.ps1        retrato + instalacao + conferencia numa janela de admin
```

## 3. Como funciona (fluxo)

1. **Sync** (`hexadesk-sync.yml`, diário ou manual com `revisao`): clona o RustDesk oficial na versão pedida, roda `aplicar-marca.ps1` e envia o resultado para o branch `build/<rd>.<rev>`. Usa o secret `HEXA_PAT`.
2. **Build** (`hexadesk-build.yml`, disparado pelo push em `build/**`):
   - `preparar`: falha se `HX_SERVIDOR` ou `HX_CHAVE` estiver vazio.
   - `build`: workflow oficial enxugado; só o x64 conta. Leva de 40 a 70 min.
   - `publicar`: cria a release `hexadesk-<rd>-r<rev>` com três arquivos: `HexaDesk-<versao>-x86_64.exe`, `instalar-hexadesk.bat` e o manifesto `hexadesk.json` (versão, url, sha256, script_url e script_sha256; sem servidor nem chave).
3. **Máquinas**: a tarefa `\HexaDesk\Atualizar` (SYSTEM, no boot e diária) roda a cópia do `.bat` em `C:\ProgramData\HexaDesk\` com `/auto`. Ela lê o manifesto da release *latest*, confere o SHA256 e atualiza. O próprio `.bat` também se atualiza pelo manifesto.

**Consequência:** qualquer mudança no `.bat` ou no `aplicar-marca.ps1` só chega às máquinas depois de um **sync com revisão nova**.

### O que o `aplicar-marca.ps1` muda no RustDesk

- `APP_NAME` = HexaDesk, que muda pasta, exe, serviço, registro, AppData, pipe, firewall e `hexadesk://`.
- Ícones, logos e informações do executável.
- Nome próprio do processo auxiliar (`RuntimeBroker_hexadesk.exe`).
- `config.rs`: servidor e chave vêm de `option_env!("HX_SERVIDOR")` e `option_env!("HX_CHAVE")`, que o workflow injeta como env vars.
- `src/common.rs` (`load_custom_client`):
  - Servidor, relay e chave entram em `OVERWRITE_SETTINGS`, ficando travados.
  - O código lê `HKLM\SOFTWARE\HexaDesk`, valor `Perfil`. Com `cliente`, liga `conn-type=incoming` (HARD_SETTINGS) e `hide-security/network/server/proxy/websocket-settings` + `hide-stop-service` (BUILTIN_SETTINGS).
- Workflows: deixa só o build Windows, **remove o job ARM64** e renomeia o exe só em volta do `generate.py`, porque o passo do MSI precisa de `rustdesk.exe`.

Cada substituição exige exatamente uma ocorrência; se o RustDesk mudar o trecho, o script para com erro explicando o quê.

---

## 4. Instalar e configurar do zero (checklist)

1. **Repositório GitHub `hexadesk`, público.**
   - Público porque as máquinas baixam sem login e a AGPL exige o fonte.
   - Licença: AGPL-3.0, escolhida na criação do repositório.
   - Envie o conteúdo desta pasta na **raiz**. A pasta não pode estar dentro de outro repositório git.
2. Troque `COLOQUE_O_DONO` pelo dono do repositório em dois lugares: `build/hexadesk.config.json` e a linha `ManifestoUrl` do `instalar-hexadesk.bat`.
3. **Secrets** (*Settings → Secrets and variables → Actions*):
   - `HEXA_PAT`: token fine-grained **só deste repositório**, com `Contents: Read and write` e `Workflows: Read and write`. Anote a validade.
   - `HX_SERVIDOR`: endereço do servidor RustDesk (hbbs/hbbr).
   - `HX_CHAVE`: conteúdo do `id_ed25519.pub` do hbbs.

   Peça os valores ao usuário; nunca os escreva em arquivos.
4. Confirme os arquivos de `marca/`.
5. **Primeiro build**: *Actions → HexaDesk - sincronizar com RustDesk → Run workflow*. Depois acompanhe o build:
   ```bash
   curl -s "https://api.github.com/repos/<dono>/hexadesk/actions/runs?per_page=5"
   curl -s "https://api.github.com/repos/<dono>/hexadesk/actions/runs/<id>/jobs?per_page=50"
   ```
   A API pública não precisa de login, mas tem limite de 60 requisições por hora: consulte a cada 90-120 s.
6. **Confira a release**:
   - baixe o manifesto e o `.exe` numa pasta nova e vazia;
   - confira que o `sha256` e o `script_sha256` batem com os arquivos;
   - confira que o manifesto **não** tem servidor nem chave.
7. **Teste numa máquina** (o usuário roda como administrador):
   ```powershell
   & ".\instalar-hexadesk.bat" /desinstalar
   & ".\instalar-hexadesk.bat"            # responder C (cliente) ou S (suporte)
   & ".\testes\verificar-isolamento.ps1" -Depois
   ```
   No modo Cliente, deve abrir:
   - uma janela pequena só com ID e senha;
   - configurações só com Geral, Conta, Impressora e Sobre;
   - "Pronto" verde, que prova que servidor e chave vieram dos secrets.

   A "Senha de uso único" aparece como `-` de propósito: `verification-method=use-permanent-password`.

Para ver a lista completa de cenários de teste, consulte a seção 6 do README.

---

## 5. Como editar sem quebrar

- **`instalar-hexadesk.bat` é polyglot** (começa com `<# :`): precisa ficar **CRLF e ASCII puro**. O `.gitattributes` tem `*.bat -text`.
  - **Não use `sed -i` do git-bash**: ele remove os CR.
  - Edite com Python em bytes (`open(p,'rb')`, troca exata com `assert count == 1`, grava em `'wb'`) ou com a ferramenta Edit.
  - Em heredoc de Python, `\r\n` dentro de `b"..."` vira quebra de linha real. Para escrever barra invertida literal, use `chr(92)`.
- Depois de editar, valide a sintaxe:
  ```powershell
  $e=$null;$t=$null;[void][Management.Automation.Language.Parser]::ParseInput([IO.File]::ReadAllText('instalar-hexadesk.bat'),[ref]$t,[ref]$e);$e.Count
  ```
- **Teste o `aplicar-marca.ps1` num clone limpo**:
  ```bash
  git clone --depth 1 --branch <versao> --recurse-submodules https://github.com/rustdesk/rustdesk
  ```
  Para repetir o teste, rode `git checkout -- .` e `git clean -fdq` na raiz **e também em `libs/hbb_common`**, que é submódulo. Não há Rust local, então a compilação só é provada pelo build no GitHub.
- **Variantes**: `gerar-variante.ps1 -Nome X -Empresa X -Dono <dono> -Destino <pasta>` troca HexaDesk, hexadesk, Hexainfo e COLOQUE_O_DONO. Para comparar com outra cópia, normalize os nomes e faça diff. Entre `instalar-hexadesk.bat` e uma variante, só podem diferir 3 linhas: o cabeçalho com a empresa, `ManifestoUrl` e o título da janela.
- Comando no Bash contendo `$${{` é bloqueado pela checagem de segurança: use a ferramenta Edit.

---

## 6. Armadilhas já resolvidas (não reintroduzir)

| Problema | Causa | Solução no código |
|---|---|---|
| Perfil Cliente não aplicava | O instalador interno do RustDesk roda `rd /s /q` na pasta do programa **em segundo plano** e apagava o `perfil.txt` | O perfil fica no **registro** `HKLM\SOFTWARE\HexaDesk` (Perfil); a desinstalação remove a chave |
| "Não é possível abrir o serviço" logo após instalar | O mesmo instalador em segundo plano recria o serviço | `Garantir-Servico` e `Parar-Servico` tentam de novo (o `Stop-Service` ignora `SilentlyContinue` nesse erro) |
| `LiteralPath` nulo | PowerShell não diferencia maiúsculas: `$estado` sobrescrevia `$Estado` | Variáveis locais nunca repetem nomes globais (`$estadoAnterior`) |
| Acesso negado em `ProgramData\HexaDesk\*.bat` | `icacls (OI)(CI)` aplicado a **arquivo** deixa a ACL vazia | Restringir só a pasta e depois `icacls <pasta>\* /reset /T /C /Q` |
| Release não publicava | O job ARM64 do RustDesk quebra com o Flutter 3.44 (`update_dart_sdk.ps1`), e `publicar` exige todos os jobs com sucesso | `aplicar-marca.ps1` remove a entrada aarch64 da matriz |
| "Arquivo não encontrado HexaDesk.exe" | O instalador do RustDesk copia sem renomear o exe | O exe é renomeado em volta do `generate.py` no workflow |
| Pausa "ENTER para fechar" | Desnecessária no console | Só pausa ao **instalar** e quando o script abriu a própria janela (`GetConsoleProcessList` ≤ 2) |
| Grupo "Administrators" não existe no Windows em português | Nome localizado | Usar SID `S-1-5-32-544` / `WindowsBuiltInRole` |

---

## 7. Segurança (o que já foi decidido)

- Servidor e chave estão **dentro do executável** (qualquer pessoa consegue extrair), e o IP aparece no `netstat`. Repositório privado não esconderia nada a mais e quebraria o download anônimo das máquinas.
- O risco real é outra pessoa usar o servidor com o RustDesk oficial (consumo de banda). Não há risco de invasão: as conexões exigem ID e senha e são criptografadas.
- Decisão do usuário: **deixar como está**. Recomendações para quem cuida do servidor:
  - garantir que hbbs/hbbr **exigem a chave**;
  - ativar limite de banda e lista de bloqueio de IPs no hbbr;
  - monitorar o uso.

  Se houver abuso: RustDesk Server Pro, ou uma alteração no hbbs que aceite pedidos de conexão só dos IPs da empresa. Firewall por IP **não** serve, porque os clientes precisam alcançar o servidor de qualquer IP.
- Senha de instalação no `.bat`/`.exe` foi descartada: roda na máquina do usuário, então é burlável, e não impede o uso do servidor pelo RustDesk oficial.

## 8. Pendências e decisões em aberto

- Repositório oficial: falta criar, definir o dono e cadastrar os 3 secrets.
- Assinatura de código (certificado A1 da empresa num passo do build) para evitar alertas do SmartScreen.
- Migrar os clientes que ainda usam o `.bat` antigo com a senha em texto puro.
- Endurecimento do servidor (seção 7).

## 9. Piloto ZuperDesk

O ZuperDesk é uma variante gerada deste projeto, usada para validar tudo antes do HexaDesk: repositório `hexadesenv2/ZuperDesk`, cópia local em `C:\Users\Hexa\Documents\ZuperDesk`. Ele foi validado até a release `zuperdesk-1.5.5-r3`: build, instalação nos modos Cliente e Suporte, e perfil no registro.

Toda correção feita em um projeto deve ser feita no outro, mantendo os dois idênticos exceto pelos nomes.
