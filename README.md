# HexaDesk: RustDesk com marca própria, instalação isolada e atualização automática

O HexaDesk é o cliente RustDesk compilado com o nome **HexaDesk**, ícone próprio e o servidor da empresa já embutido e travado. O endereço e a chave do servidor ficam só nos GitHub Secrets, nunca no repositório.
Os instaladores `instalar-hexadesk-cliente.exe` e `instalar-hexadesk-suporte.exe` (na release) instalam sem perguntas; o script `instalar-hexadesk.bat` instala, atualiza, repara ou desinstala o HexaDesk e é o que mantém as máquinas atualizadas. Nada disso toca em outro RustDesk que exista na máquina.

---

## 1. Por que é preciso compilar (e não só renomear)

No código oficial do RustDesk (1.5.x), o nome `"RustDesk"` é uma constante do binário (`libs/hbb_common/src/config.rs`, `APP_NAME`).
**Tudo** que identifica a instalação vem desse nome:

| Item | RustDesk existente | HexaDesk (nosso build) |
|---|---|---|
| Pasta | `C:\Program Files\RustDesk` | `C:\Program Files\HexaDesk` |
| Executável | `rustdesk.exe` | `HexaDesk.exe` |
| Serviço do Windows | `RustDesk` | `HexaDesk` |
| Registro (Programas instalados) | `...\Uninstall\RustDesk` | `...\Uninstall\HexaDesk` |
| Configuração / ID | `%AppData%\RustDesk` | `%AppData%\HexaDesk` |
| Canal IPC | `\\.\pipe\RustDesk\...` | `\\.\pipe\HexaDesk\...` |
| Firewall | `RustDesk Service` | `HexaDesk Service` |
| Protocolo de link | `rustdesk://` | `hexadesk://` |

Renomear o `.exe` oficial **não** muda nada disso: os dois programas brigariam pelo mesmo serviço, pasta e configuração.
Trocar o nome em tempo de execução só é possível com o gerador de cliente do RustDesk **Pro** (pago, arquivo assinado pela RustDesk).
Por isso o caminho é um build próprio, **automatizado** para acompanhar cada versão oficial.

Bônus do build próprio: quando o nome não é "RustDesk", o próprio código desliga a busca e a instalação de atualizações do RustDesk oficial (`is_custom_client()`).
Assim o HexaDesk nunca se "atualiza" para o RustDesk comum. Quem atualiza é só o nosso script.

---

## 2. Conteúdo desta pasta

```
hexadesk/                             <- raiz do repositório GitHub "hexadesk"
├── instalar-hexadesk.bat             <- script principal (manutenção/atualização; base dos instaladores)
├── marca/
│   ├── icone.ico                     <- ícone (multi-tamanho, com 256x256). Troque pelo definitivo.
│   ├── icone.png  (opcional)         <- 512x512+, melhora a nitidez dos PNGs gerados
│   ├── logo.png   (opcional)         <- logo da tela inicial (exibido em até 300x60; pode ser 600x120)
│   └── logo_light.png / logo_dark.png (opcionais) <- versões para tema claro / escuro
├── build/
│   ├── hexadesk.config.json          <- nome, empresa, repositório (servidor e chave: secrets)
│   ├── aplicar-marca.ps1             <- aplica a marca no fonte oficial do RustDesk
│   ├── hexadesk-build.yml            <- workflow de build (copiado para o branch de build)
│   ├── gerar-instaladores.ps1        <- gera os instaladores silenciosos de Cliente e Suporte (.exe)
│   ├── instalador-exe/               <- lançador C# que transforma um .bat em .exe (pede administrador)
│   └── gerar-variante.ps1            <- gera uma cópia com outro nome (ex.: ZuperDesk, para testes)
├── .github/workflows/
│   └── hexadesk-sync.yml             <- verifica diariamente se saiu RustDesk novo
└── testes/
    ├── verificar-isolamento.ps1      <- prova que o RustDesk existente não foi alterado
    └── teste-completo.ps1            <- retrato antes + instalação + conferência, numa janela de admin
```

---

## 3. Como as atualizações funcionam

```mermaid
flowchart LR
    A[RustDesk oficial<br/>publica 1.5.5] -->|todo dia 06:00| B[hexadesk-sync.yml<br/>aplica a marca]
    B -->|push build/1.5.5.1| C[hexadesk-build.yml<br/>compila Windows]
    C --> D[Release hexadesk-1.5.5-r1<br/>HexaDesk-1.5.5.1-x86_64.exe<br/>instalar-hexadesk-cliente.exe<br/>instalar-hexadesk-suporte.exe<br/>hexadesk.json]
    D -->|tarefa diária SYSTEM| E[Máquinas com HexaDesk<br/>baixam, conferem SHA256<br/>e atualizam]
```

- **Versão HexaDesk** = `versão do RustDesk` + `.revisão`, por exemplo `1.5.4.1`. Para republicar a mesma base (novo ícone, ajuste do script), rode o sync com `revisao = 2`, o que gera `1.5.4.2`.
- **Manifesto** `hexadesk.json`, publicado na release "latest". É a única coisa que o instalador consulta:
  ```json
  { "nome": "HexaDesk", "versao": "1.5.4.1", "versao_rustdesk": "1.5.4",
    "url": ".../HexaDesk-1.5.4.1-x86_64.exe", "sha256": "...",
    "script_url": "https://raw.githubusercontent.com/<dono>/hexadesk/<commit>/instalar-hexadesk.bat",
    "script_sha256": "..." }
  ```
- **Nas máquinas**, a tarefa `\HexaDesk\Atualizar` roda como SYSTEM no boot (+10 min) e uma vez por dia (12:00, com até 2 h de atraso aleatório para não sobrecarregar a rede). Ela executa a cópia do script em `C:\ProgramData\HexaDesk\` com `/auto`.
- **O próprio script também se atualiza**: o `script_url` aponta para o `instalar-hexadesk.bat` do repositório fixado no commit da publicação (endereço imutável; o `.bat` não vai para a release). Se mudar, a cópia em ProgramData é trocada (após conferir o SHA256).
- **Para saber se há versão nova**:
  - a aba *Releases* do repositório;
  - `instalar-hexadesk.bat /status` em qualquer máquina;
  - opcional: ligue o *Watch → Custom → Releases* no GitHub para receber um e-mail a cada release.

---

## 4. Configuração única (uma vez só)

1. **Criar o repositório** no GitHub (ex.: `seu-usuario/hexadesk`), **público**, com o conteúdo desta pasta na raiz.
   - Público porque as máquinas baixam sem login, e porque a licença AGPL-3.0 do RustDesk exige disponibilizar o fonte modificado.
   - O endereço e a chave do servidor **não** ficam no repositório (passo 3). Atenção: eles continuam dentro do executável publicado, como em qualquer cliente RustDesk; quem tiver o programa consegue extraí-los. Esconder do repositório evita a exposição fácil, não substitui proteção no servidor.
   - Na criação, em *Choose a license*, escolha **GNU Affero General Public License v3.0**. Isso cria o `LICENSE` citado na seção 9.
2. Em `build/hexadesk.config.json` e em `instalar-hexadesk.bat` (linha `ManifestoUrl`), troque `COLOQUE_O_DONO` pelo dono do repositório.
3. **Token para o sync**: crie um *fine-grained token* só deste repositório com `Contents: Read and write` + `Workflows: Read and write`, e cadastre-o como secret **`HEXA_PAT`** (*Settings → Secrets and variables → Actions*).
   O token padrão do GitHub Actions não pode enviar arquivos de workflow nem disparar outro workflow. Anote a validade do token e renove antes de vencer.
   No mesmo lugar, cadastre também:
   - **`HX_SERVIDOR`**: endereço do servidor RustDesk (ex.: `servidor.suaempresa.com.br`);
   - **`HX_CHAVE`**: chave pública do servidor (conteúdo do `id_ed25519.pub` do hbbs).
   O build para com erro se algum deles estiver vazio. Para trocar de servidor ou de chave, altere os secrets e rode o sync com uma revisão nova: a atualização automática leva o novo valor às máquinas.
4. Troque `marca/icone.ico` pelo ícone definitivo (o atual veio de `Referencias/`). Se quiser, adicione `marca/icone.png` e `marca/logo.png`.
5. Em *Actions → HexaDesk - sincronizar com RustDesk → Run workflow*, faça a primeira execução. O build leva de 40 a 70 min. No fim, a release aparece em *Releases*.
6. Deixe `SenhaPadrao` **vazia** no arquivo publicado, que gera uma senha aleatória por máquina. Para senha fixa, veja "Senha fixa do suporte" na seção 7.

> Build local (sem CI), se precisar: clone `rustdesk/rustdesk` na tag desejada com `--recurse-submodules`, rode `build\aplicar-marca.ps1 -Origem <pasta> -SemWorkflows`, defina as variáveis de ambiente `HX_SERVIDOR` e `HX_CHAVE` e siga o guia oficial de build Windows.

---

## 5. Uso do instalador

Basta dar duplo clique em `instalar-hexadesk.bat` e aceitar o UAC. Logo no início ele faz duas perguntas.

**1. "Este computador e de Cliente ou Suporte? [C/S]"**
- **Cliente** (padrão na primeira instalação): modo compacto. Só recebe conexões, abre uma janela pequena com ID e senha, e as configurações ficam só com Geral, Conta, Impressora e Sobre. Não serve para acessar outros computadores.
- **Suporte**: o programa completo, para os técnicos.
- Numa reinstalação, ENTER mantém o perfil atual. A tarefa automática nunca muda o perfil.

**2. "Deseja aplicar uma senha?"** (só no perfil Suporte) Digite uma senha (6 caracteres ou mais, sem espaços) ou deixe em branco para gerar uma aleatória na primeira instalação (ou manter a atual, se já instalado). A janela mostra o ID e a senha no final.

Configuração de senha de cada perfil (reaplicada em toda execução, inclusive pela tarefa diária):

| Perfil | Aceitar sessões | Senha |
|---|---|---|
| Cliente | por senha e por clique (`approve-mode=password-click`) | só a de uso único (`verification-method=use-temporary-password`), que aparece na janela compacta |
| Suporte | padrão | só a permanente (`verification-method=use-permanent-password`) |

| Comando | O que faz |
|---|---|
| *(sem parâmetro)* | Instala, atualiza ou repara. Abre o HexaDesk no final. |
| `/status` | Versão instalada x publicada, serviço, tarefa e caminho do log. |
| `/simular` | Mostra cada passo que faria, sem alterar nada. |
| `/desinstalar` | Remove só o HexaDesk, a tarefa e `ProgramData\HexaDesk`. Mantém o ID em `%AppData%\HexaDesk`. |
| `/auto` | Silencioso. É o modo usado pela tarefa agendada. |
| `/manifesto <url ou arquivo>` | Usa outro manifesto (testes ou versão homologada). |
| `/cliente` ou `/suporte` | Define o perfil sem perguntar (para implantação em massa). Também dá para fixar em `Perfil` no início do `.bat`. |
| `/silencioso` | Não pergunta nada e fecha sozinho no fim (sem perfil = mantém o atual ou Cliente). Em erro, a janela espera até 30 s. |

### Instaladores de Cliente e de Suporte (silenciosos)

Para entregar a quem não deve responder perguntas (ex.: chamado pelo sistema em Delphi), há dois instaladores prontos, em `.exe`:

| Arquivo | Perfil | Senha |
|---|---|---|
| `instalar-hexadesk-cliente.exe` | Cliente (compacto) | de uso único |
| `instalar-hexadesk-suporte.exe` | Suporte (completo) | permanente aleatória, não exibida |

- Cada `.exe` embute uma cópia do `.bat` principal com `Perfil` e `Silencioso` fixos e pede administrador (UAC) ao abrir. Essa cópia existe só durante a geração e durante a execução (pasta temporária, apagada no fim).
- Abrem, instalam (ou atualizam/reparam), abrem o HexaDesk e fecham. Código de saída: `0` = ok, `2` = outra instalação em andamento, outro = erro (ver o log).
- **Na release vão só os dois `.exe`**, gerados pelo job `instaladores` do build a partir do mesmo commit do script de manutenção. Nenhum `.bat` de cliente/suporte é gerado ou publicado.
- Localmente: `.\build\gerar-instaladores.ps1` (gera só os dois `.exe` em `dist\`, que não vai para o git se estiver em `.git/info/exclude`).
- Depois de instalada, a máquina segue a cópia publicada do script em ProgramData, como qualquer outra.

O que ele faz, em ordem:
1. Confere se é Windows 64 bits e impede duas execuções ao mesmo tempo.
2. Lê o manifesto e valida o nome, a versão e o SHA256.
3. Se não instalado, se a versão for diferente ou se faltar o serviço:
   - baixa para uma pasta temporária e confere o SHA256 (se não bater, para sem instalar);
   - para **só os processos que rodam de `C:\Program Files\HexaDesk\`** (nunca por nome de imagem, então o `rustdesk.exe` do outro programa nunca é encerrado);
   - executa `--silent-install printer=0`.
4. Grava o perfil no registro, em `HKLM\SOFTWARE\HexaDesk`, valor `Perfil` (reinicia só o HexaDesk se mudou), garante o serviço `HexaDesk` automático e rodando, e reaplica as `Opcoes` do perfil (configuração de senha). Servidor e chave já vêm travados no programa.
5. Só no Suporte, define a senha permanente: a digitada no início, se houver; senão, uma aleatória **apenas na primeira instalação**. A tarefa automática nunca pergunta nem troca a senha.
6. Atualiza a cópia do script em ProgramData, registra a tarefa e grava `estado.json`.
7. Apaga a pasta temporária e mostra o ID.

**Sobras**: só ficam `C:\Program Files\HexaDesk`, que é o programa, e `C:\ProgramData\HexaDesk` com `estado.json`, a cópia do script e `instalador.log` (no máximo cerca de 1 MB, rotativo). A pasta `ProgramData\HexaDesk` fica restrita a SYSTEM e Administradores, porque a tarefa roda esse script como SYSTEM.

---

## 6. Teste e validação (antes de distribuir)

Use uma **VM Windows 10/11 64 bits** com snapshot e com um **RustDesk comum já instalado e configurado**, para provar o isolamento.

Os scripts de teste precisam de **PowerShell como Administrador**: menu Iniciar → "PowerShell" → *Executar como administrador*. O terminal integrado de editores como o VS Code normalmente não é elevado. Atalho para os cenários 2 a 4 de uma vez, que grava `testes\resultado.txt` sem a senha:

```powershell
powershell -ExecutionPolicy Bypass -File .\testes\teste-completo.ps1
```

| # | Cenário | Como | Esperado |
|---|---|---|---|
| 1 | Simulação | `instalar-hexadesk.bat /simular` | Lista os passos e não altera nada |
| 2 | Foto do RustDesk | `testes\verificar-isolamento.ps1 -Antes` (PowerShell admin) | Salva `foto-antes.json` |
| 3 | Instalação nova | duplo clique no `.bat` | ID + senha na tela, HexaDesk abre e mostra "Pronto" |
| 4 | Isolamento | `verificar-isolamento.ps1 -Depois` | Tudo `OK`; RustDesk intacto e HexaDesk ok |
| 5 | Os dois juntos | conectar no RustDesk e no HexaDesk de outra máquina | Os dois funcionam, com IDs diferentes |
| 6 | Repetir instalação | rodar o `.bat` de novo | "já está na versão publicada", senha mantida |
| 7 | Atualização | publicar `revisao=2` e rodar `schtasks /run /tn "\HexaDesk\Atualizar"` | Log mostra a atualização, `/status` mostra a versão nova, senha e ID iguais |
| 8 | Sessão ativa | com alguém conectado, rodar a tarefa | "atualização adiada", a conexão não cai |
| 9 | SHA inválido | manifesto local com `sha256` errado + `/manifesto` | Para com erro e nada é instalado |
| 10 | Reparo | `sc stop HexaDesk` e `sc config HexaDesk start= disabled`, depois rodar o `.bat` | Serviço volta para automático e rodando |
| 11 | Desinstalação pelo Windows | desinstalar o HexaDesk em "Aplicativos" e rodar a tarefa | A tarefa se remove sozinha e **não** reinstala |
| 12 | `/desinstalar` | `instalar-hexadesk.bat /desinstalar` + `verificar-isolamento.ps1 -Depois` | HexaDesk removido, RustDesk intacto |
| 13 | Sem internet | desconectar e rodar | Erro claro e nada alterado |
| 14 | Perfil Cliente | instalar respondendo `C` | Janela pequena só com ID e senha; configurações só com Geral, Conta, Impressora e Sobre; sem campo para conectar em outro ID |
| 15 | Troca de perfil | rodar o `.bat` de novo respondendo `S` | Reinicia só o HexaDesk e abre a janela completa |
| 16 | Instalador Cliente | `instalar-hexadesk-cliente.exe` | Só o UAC, nenhuma pergunta; janela compacta com ID e senha de uso único; a janela do instalador fecha sozinha; código de saída 0 |
| 17 | Instalador Suporte | `instalar-hexadesk-suporte.exe` | Nenhuma pergunta; janela completa; Segurança → "Utilizar senha permanente"; fecha sozinho |

Log de cada execução: `C:\ProgramData\HexaDesk\instalador.log`.

---

## 7. Regras e decisões que faltavam no escopo (para evitar retrabalho)

Regras novas incorporadas:
1. **Isolamento por nome, nunca por imagem.** O script só para processos cujo caminho está em `Program Files\HexaDesk`. Os scripts antigos usavam `taskkill /im rustdesk.exe`, que derrubava qualquer RustDesk.
2. **Integridade.** Todo download é conferido por SHA256 antes de qualquer alteração, e só HTTPS é aceito.
3. **A atualização nunca troca senha nem ID.** A senha só muda quando alguém roda o `.bat` e digita uma nova; o ID fica na configuração do HexaDesk.
4. **Não derruba atendimento.** No modo automático, se houver conexão ativa, a atualização fica para a próxima verificação.
5. **Respeita a desinstalação pelo usuário.** Se o HexaDesk foi removido pelo Windows, a tarefa se apaga em vez de reinstalar.
6. **Impressora virtual desligada** (`printer=0`): o driver é compartilhado com o RustDesk. Pelo mesmo motivo, **não habilite o monitor virtual** no HexaDesk em máquinas que tenham RustDesk.
7. **Fonte da verdade única:** o manifesto da release "latest". Para voltar a uma versão anterior, basta marcar a release antiga como *latest*.
8. **Segurança da tarefa SYSTEM:** a pasta `ProgramData\HexaDesk` fica sem permissão de escrita para usuários comuns.
9. **Nome do executável.**
   - O instalador interno do RustDesk copia a pasta **sem renomear** o exe, mas atalhos, serviço e desinstalador apontam para `HexaDesk.exe`.
   - O oficial só funciona porque o Windows não diferencia `rustdesk.exe` de `RustDesk.exe`.
   - Por isso o `aplicar-marca.ps1` empacota o instalador já com `HexaDesk.exe`. O passo do MSI, que não usamos, continua com `rustdesk.exe`, do qual depende.
   - Esse problema foi encontrado no teste real do ZuperDesk.
10. **Processo auxiliar com nome próprio** (`RuntimeBroker_hexadesk.exe`). O RustDesk encerra esse processo **pelo nome** ao instalar ou desinstalar. Com o nome padrão, derrubaria o de outro RustDesk.
11. **Desinstalação sem resíduos.** O `/desinstalar` remove também o que o desinstalador oficial removeria, mesmo quando ele não pode rodar (exe ausente ou instalação interrompida): serviço da nossa pasta, registro, atalhos, `hexadesk://` e regra de firewall. Somente nomes exatos do HexaDesk.
12. **Independente do idioma do Windows.** Grupos e contas são verificados por SID ou papel interno (`S-1-5-32-544`, `WindowsBuiltInRole`), nunca pelo nome "Administrators", que no Windows em português é "Administradores".
13. **Serviço logo após instalar.** O instalador interno do RustDesk termina em segundo plano e recria o serviço. O script tenta configurar e iniciar o serviço por até 90 s antes de desistir (`Garantir-Servico`).
14. **Permissões de `ProgramData\HexaDesk`.** Regras com herança `(OI)(CI)` valem só para a pasta: aplicadas a um arquivo, deixam o arquivo sem permissão nenhuma, nem para administrador. O conteúdo herda da pasta (`icacls ... /reset`).
15. **PowerShell não diferencia maiúsculas em variáveis.** `$estado` e `$Estado` são a mesma variável. Nomes locais não podem repetir os caminhos globais do script.
16. **Perfil Cliente/Suporte em tempo de execução.** O modo compacto do RustDesk oficial depende de um `custom.txt` assinado pelo gerador pago deles. Aqui o mesmo efeito vem do código compilado, que lê o valor `Perfil` em `HKLM\SOFTWARE\HexaDesk`. Só administrador grava ali, então o usuário comum não troca o perfil. O perfil não fica na pasta do programa porque o instalador interno do RustDesk apaga a pasta inteira a cada instalação ou atualização. Um único build atende clientes e técnicos.
17. **Servidor fora do repositório.** Endereço e chave só existem nos secrets `HX_SERVIDOR` e `HX_CHAVE`, entram na compilação e ficam travados no programa (o usuário não troca nem por `--option`). Nem o fonte dos branches `build/*` nem o manifesto publicado os contêm.
18. **Só x64 no build.** O job ARM64 do workflow oficial quebra com versões novas do Flutter, e o `publicar` exige todos os jobs com sucesso. O `aplicar-marca.ps1` remove a entrada `aarch64` da matriz.

Decisões que são suas:
- **Senha padrão no script (decidido).** O arquivo publicado gera uma **senha aleatória por máquina**, exibida no final da instalação. O script antigo tinha a senha corporativa em texto puro no `.bat`: quem tivesse o arquivo acessava todas as máquinas.
- **Senha fixa do suporte.** Copie o `instalar-hexadesk.bat` para **`instalar-hexadesk-interno.bat`** e preencha `SenhaPadrao` só nessa cópia.
  - O `.gitignore` ignora `*-interno.bat`, então essa cópia nunca vai para o git.
  - Distribua a cópia só internamente.
  - A senha não fica salva na máquina. A cópia de manutenção em `ProgramData` é sempre a versão publicada, sem senha.
  - Atualizações nunca trocam a senha já definida.
  - Com `SenhaPadrao` preenchida, o script não pergunta a senha.
- **Assinatura de código.** O `.exe` não é assinado, então o SmartScreen e alguns antivírus podem alertar. Recomendado: assinar com o certificado A1 da empresa (como era feito no `Referencias/.../compilar.txt`) num passo extra do `hexadesk-build.yml`, usando um secret com o PFX.
- **Novo ID.** O HexaDesk gera um ID **diferente** do RustDesk da mesma máquina. Atualize os cadastros e o catálogo de endereços.
- **Clientes antigos (decidido: convivem).** Máquinas com o RustDesk instalado pelos scripts antigos continuam com ele e com a tarefa `Hexainfo\RustDesk Config`. O HexaDesk entra ao lado, com ID próprio. Uma eventual remoção do antigo é um projeto à parte.
- **Ícone e logos:**
  - O ícone foi redesenhado em vetor a partir do `Mini Logo.png` e fica nítido de 16 a 512 px.
  - Os logos vêm do `LogoHexa.png`, com `logo_light`/`logo_dark` ajustados para os temas.
  - Para trocar, substitua os arquivos em `marca/`; a prévia fica em `marca/previa.png`.
- **Plataformas.** Só Windows 10/11 **64 bits** (x86_64). O build ARM64 foi removido (regra 18).
- **Licença AGPL-3.0.** O repositório público com o fonte modificado atende à licença. Mantenha a menção "Powered by RustDesk" que o app exibe.

---

## 8. Problemas comuns

| Sintoma | Causa | Ação |
|---|---|---|
| `Configure ManifestoUrl` | `COLOQUE_O_DONO` não trocado | Seção 4, passo 2 |
| `SHA256 ... nao confere` | Download corrompido ou proxy alterando arquivos | Rodar de novo; liberar `github.com` e `*.githubusercontent.com` |
| `Instalacao nao encontrada` | Instalação travada ou antivírus | Ver o log; liberar `C:\Program Files\HexaDesk` no antivírus |
| "O Windows não pode encontrar ...\HexaDesk.exe" e a pasta tem `rustdesk.exe` | Build sem o passo de renomear o exe (regra 9) | Rodar `/desinstalar`, conferir o `aplicar-marca.ps1` e publicar nova revisão |
| Script de teste diz "Execute como Administrador" numa janela de admin | Versão antiga do script, que checava o nome do grupo em inglês | Usar a versão atual de `testes/` |
| Build termina sem release (`publicar` pulado) | Algum job do build falhou (ex.: ARM64, regra 18) | Abrir o job com erro; o `publicar` só roda com todos os jobs ok |
| Abre no modo Suporte mesmo respondendo `C` | Versão antiga do script gravava `perfil.txt`, apagado pelo instalador do RustDesk (regra 16) | Instalar uma release atual; conferir `HKLM\SOFTWARE\HexaDesk`, valor `Perfil` |
| Sync falha em "aplicar marca" | O RustDesk mudou um trecho que o script altera | O erro diz o arquivo e o trecho; ajustar `aplicar-marca.ps1` |
| Sync falha no push | `HEXA_PAT` ausente ou vencido | Renovar o token (seção 4, passo 3) |
| `Não é possível abrir o serviço HexaDesk` logo após instalar | Versão antiga do script: o serviço ainda estava sendo criado (regra 13) | Rodar o `.bat` de novo; a versão atual espera o serviço |
| `O acesso ao caminho 'C:\ProgramData\HexaDesk\...' foi negado` | Versão antiga do script deixava os arquivos sem permissão (regra 14) | Rodar o `.bat` atual: ele restaura as permissões |
| ID aparece vazio | Serviço ainda iniciando | Abrir o HexaDesk; o ID aparece na tela |

---

## 9. Licença

Este projeto é distribuído sob a **GNU Affero General Public License v3.0 (AGPL-3.0)**. O texto completo está no arquivo `LICENSE`.

O HexaDesk é baseado no **[RustDesk](https://github.com/rustdesk/rustdesk)**, também AGPL-3.0, com estas modificações:
- nome do aplicativo;
- ícones e logos;
- servidor e chave pública embutidos na compilação (lidos dos secrets `HX_SERVIDOR` e `HX_CHAVE`) e travados;
- perfil Cliente (modo somente entrada, com abas de configuração ocultas) ou Suporte, lido do registro (`HKLM\SOFTWARE\HexaDesk`, valor `Perfil`);
- informações do executável;
- workflows de build só para Windows.

Todas as alterações feitas no código do RustDesk estão no `build/aplicar-marca.ps1`. O código-fonte completo de cada versão publicada fica no branch `build/<versão>` deste repositório, como a AGPL exige.

Os créditos e a licença originais do RustDesk são mantidos no código, e o aplicativo continua exibindo "Powered by RustDesk". RustDesk é um projeto da Purslane Tech Pte. Ltd.; este projeto não tem vínculo com eles nem é endossado por eles.

### Nome e identidade visual

A AGPL cobre o **código**. O **nome "HexaDesk"** e os arquivos da pasta **`marca/`** (ícones e logos) **não** estão licenciados sob a AGPL: todos os direitos são reservados aos seus titulares.

Você pode estudar, modificar e redistribuir o código conforme a AGPL. Para publicar uma versão modificada, use **outro nome e outra identidade visual**. O `build/gerar-variante.ps1` faz isso automaticamente.
