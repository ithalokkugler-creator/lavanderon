# Lavanderon — Guia Técnico de Deploy e Operação Firebase (Piloto Web)

> **Propósito deste documento:** servir de contexto completo e auto-contido para outra IA ou desenvolvedor entender exatamente o que já foi provisionado, o que foi modificado no código, como o sistema funciona ponta a ponta, o que ainda falta para concluir a ativação em produção/piloto e como manter/evoluir o projeto sem quebrar nada.
>
> **Data de referência:** 2026-12-01  
> **Escopo atual:** Versão Web (área do **Síndico** + área dos **Moradores**) em modo **`piloto`**. O módulo de **Tablet** está implementado no código, mas ocultado na tela de login web por decisão do proprietário até uma etapa futura.

---

## 1. Resumo do Estado Atual

| Componente / Etapa | Status | Detalhes |
| --- | --- | --- |
| Projeto Firebase criado | **Concluído** | `lavanderon-vision-piloto` (Project Number `414216660903`) |
| App Web registrado | **Concluído** | `Lavanderon Web` (`1:414216660903:web:140b857d668207d76af882`) |
| Cloud Firestore `(default)` | **Concluído** | Criado em `southamerica-east1` (Standard) |
| `firestore.rules` e `firestore.indexes.json` | **Concluído** | Compilados e publicados no projeto |
| Firebase Auth (E-mail/Senha) | **Concluído** | Provedor `emailPassword` ativado via `firebase deploy --only auth` |
| Ocultar botão de Tablet na nuvem | **Concluído** | Editado `lib/local/app_local.dart` com flag `EXIBIR_TABLET` |
| Build Flutter Web (`AMBIENTE=piloto`) | **Concluído** | Gerado em `build/firebase-web` via `scripts/preparar-firebase.ps1` |
| Firebase Hosting publicado | **Concluído** | Live em `https://lavanderon-vision-piloto.web.app` |
| Arquivos locais de config e carga | **Concluído** | `config/firebase.piloto.local.json`, `config/vision.piloto.local.json`, `functions/.env.lavanderon-vision-piloto` (todos gitignored) |
| Plano Blaze (faturamento) | **Pendente (manual)** | Obrigatório para habilitar Artifact Registry, Cloud Functions v2 e Cloud Scheduler |
| Conta Auth do Síndico | **Pendente (manual)** | Criar `ithalokkugler@gmail.com` com senha no Firebase Auth Console |
| Permissão IAM `signBlob` (Custom Tokens) | **Pendente (manual)** | Dar papel `roles/iam.serviceAccountTokenCreator` para `414216660903-compute@developer.gserviceaccount.com` |
| Deploy das Cloud Functions (`southamerica-east1`) | **Pendente (após Blaze)** | Código TypeScript já compila (`npm run build` OK) |
| Carga inicial de dados (`importar-vision.cjs`) | **Pendente (após conta Auth + ADC)** | Arquivo `config/vision.piloto.local.json` já validado em dry-run |

> **Importante:** Enquanto as **Cloud Functions** não forem publicadas e a **carga inicial** não for aplicada, o site em `https://lavanderon-vision-piloto.web.app` abre normalmente a tela de login, mas o login de morador (`loginMorador`) e as operações do síndico ainda não responderão porque dependem das Functions e dos documentos iniciais no Firestore.

---

## 2. Identidade do Projeto Firebase

- **Project ID:** `lavanderon-vision-piloto`
- **Display Name:** `Lavanderon Vision Piloto`
- **Project Number:** `414216660903`
- **Região (Firestore e Cloud Functions):** `southamerica-east1` (São Paulo)
- **Hosting URL:** `https://lavanderon-vision-piloto.web.app` (também acessível em `https://lavanderon-vision-piloto.firebaseapp.com`)
- **Web App ID:** `1:414216660903:web:140b857d668207d76af882`
- **Auth Domain:** `lavanderon-vision-piloto.firebaseapp.com`
- **Messaging Sender ID:** `414216660903`
- **E-mail do Síndico (Administração):** `ithalokkugler@gmail.com`
- **Console do projeto:** `https://console.firebase.google.com/project/lavanderon-vision-piloto/overview`

---

## 3. Como o Sistema Funciona (Arquitetura)

### 3.1. Modos de execução (`AMBIENTE`)

O ponto de entrada é `lib/main.dart`, que lê a variável de compilação `--dart-define=AMBIENTE=...`:

- `demo` (padrão): roda `LavanderonApp` (`lib/app/` + `lib/ui/` + `lib/data/demo/`) totalmente em memória com relógio simulado (usado no GitHub Pages). **Não toca no Firebase.**
- `local`: roda `AppLocal` (`lib/local/app_local.dart`) apontando para os emuladores Firebase locais (`127.0.0.1:9099` Auth, `127.0.0.1:8080` Firestore, `127.0.0.1:5001` Functions) no projeto `demo-lavanderon`. Exige acesso via `localhost`/`127.0.0.1`.
- `piloto`: roda `AppLocal` na nuvem. **Exige HTTPS** (`Uri.base.scheme == 'https'`), exige que o apartamento tenha `piloto: true` no Firestore e exige **código de 6 dígitos** no login de morador.
- `producao`: roda `AppLocal` na nuvem com HTTPS e código de 6 dígitos, liberando todos os apartamentos com `existente != false` (independentemente de `piloto`).

A conexão Firebase do modo nuvem está em `lib/local/firebase_local.dart`:
- Lê `FIREBASE_PROJECT_ID`, `FIREBASE_APP_ID`, `FIREBASE_API_KEY`, `FIREBASE_AUTH_DOMAIN`, `FIREBASE_MESSAGING_SENDER_ID` e (opcionalmente) `FIREBASE_VAPID_KEY` via `String.fromEnvironment(...)`.
- Valida rigorosamente os formatos e recusa inicialização sem HTTPS ou com projeto `demo-*`.
- Usa `FirebaseFunctions.instanceFor(app: app, region: 'southamerica-east1')`.
- Define `Persistence.LOCAL` para sessões normais (morador/síndico) e `Persistence.NONE` para sessões voláteis de tablet.

### 3.2. Autenticação e Perfis

1. **Síndico (Administração):**
   - Entra na aba **Administração** com **E-mail e Senha** (`auth.signInWithEmailAndPassword`).
   - Precisa ter:
     - Conta ativa no Firebase Authentication (`ithalokkugler@gmail.com`).
     - Custom Claims no Auth: `{ role: 'sindico', condoId: 'vision' }`.
     - Documento no Firestore: `condominios/vision/administradores/{uid}` com `{ nome, nomeExibicao, ativo: true }`.
   - O script `functions/scripts/importar-vision.cjs` cria o documento e grava os Custom Claims automaticamente (desde que o usuário já exista no Firebase Auth).

2. **Morador:**
   - Entra na aba **Morador** informando **Apartamento**, **Primeiro nome** e (na nuvem) **Código de 6 dígitos**.
   - O app chama a Cloud Function callable `loginMorador` (`functions/src/sessao.ts`).
   - A Function valida:
     - Ambiente configurado (`LAVANDERON_AMBIENTE` e `LAVANDERON_PROJETO` em `functions/.env.<projeto>`).
     - Existência do apartamento e flag `piloto == true` (quando em modo `piloto`).
     - Verificação do código de 6 dígitos contra `pilotoCodigoHash` (hash `scrypt$<sal_hex_16B>$<derivacao_hex_64B>` via `timingSafeEqual` — nunca armazenado em texto claro).
     - Existência do morador ativo vinculado ao apartamento (`condominios/vision/moradores`).
   - Se válido, gera um **Custom Token** via `getAuth().createCustomToken(moradorId, { role: 'morador', condoId: 'vision', aptoId, ambiente })` — **por isso a conta de serviço das Functions precisa da permissão `iam.serviceAccounts.signBlob` (`roles/iam.serviceAccountTokenCreator`)**.
   - O app faz `auth.signInWithCustomToken(token)`.

3. **Tablet (desativado na UI web por enquanto):**
   - Fluxo completo preservado em `lib/local/tablet_local.dart` e `functions/src/tablet.ts`.
   - Na nuvem, o botão `"Parear tablet da lavanderia"` fica oculto na tela de login a menos que o build seja compilado com `--dart-define=EXIBIR_TABLET=true`.

### 3.3. Estrutura do Firestore e Segurança (`firestore.rules`)

Toda a árvore de dados fica sob `condominios/vision`:
- `condominios/vision` — metadados do condomínio (`nome`, `fusoHorario: 'America/Sao_Paulo'`, `andares: [1..6]`).
- `condominios/vision/config/regras` — limites e regras operacionais (`slotMin: 60`, `antecedenciaDias: 7`, `lavagensDia: 2`, `secagensDia: 2`, `futurasMax: 6`, `checkinAntesMin: 10`, `toleranciaMin: 15`, `prazoRetiradaMin: 10`, `avisoAntesMin: 5`, bloqueio noturno, realocação automática).
- `condominios/vision/config/ambiente` — `{ ambiente: 'piloto', projeto: 'lavanderon-vision-piloto' }`. Verificado nas `firestore.rules` para garantir isolamento entre ambientes.
- `condominios/vision/maquinas/{id}` — `lav1..lav6` (45 min) e `sec1..sec6` (60 min), com `status`, `estadoAtual` e `usoMes`.
- `condominios/vision/apartamentos/{numero}` — `numero`, `andar`, `acesso` (`ativo` | `suspenso`), `existente`, `piloto`, `pilotoCodigoHash`. **Leitura bloqueada ao cliente** (não há `allow read`).
- `condominios/vision/moradores/{id}` — cadastro dos moradores por apartamento. **Leitura bloqueada ao cliente.**
- `condominios/vision/administradores/{uid}` — cadastro dos síndicos ativos. **Leitura bloqueada ao cliente.**
- `condominios/vision/agendas/{id}` — disponibilidade por data/horário (sem nomes de moradores). Leitura para `member()`.
- `condominios/vision/reservas/{id}` — reservas. Morador só lê reservas do próprio `aptoId`; Síndico lê todas.
- `condominios/vision/fechamentos/{id}` e `retiradas/{id}` — leitura para `member()` e `tabletPareado()`.
- **Regra geral de escrita:** `allow write: if false` em tudo (fallback `match /{document=**} { allow read, write: if false; }`). **100% das escritas são feitas pelo backend nas Cloud Functions via Admin SDK.**

### 3.4. Cloud Functions (`functions/src/`, Node.js 22, região `southamerica-east1`)

Exportadas em `functions/src/index.ts`:
- `sessao.ts`: `loginMorador`, `sessaoAtual`
- `reserva.ts`: `criarReserva`
- `fase3.ts`: `criarReservaCombo`, `trocarReserva`, `cancelarReserva`, `usarAgora`, `confirmarUso`, `ajustarCronometro`, `finalizarUso`
- `ciclos.ts`: `processarCiclosLocal` (emulador) e `processarCiclosAgendado` (**Cloud Scheduler**, roda a cada minuto processando não comparecimentos, avisos e fim de ciclos)
- `operacao.ts`: `solicitarAcesso`, `painelOperacional`, `administrarOperacao`, `relatarOperacao`
- `conteudo.ts`: `conteudoLocal` (notícias, tutoriais, avisos, sugestões e votos)
- `tablet.ts`: `gerarCodigoTablet`, `parearTablet`, `gerenciarTablet`, `configurarTablet`, `sinalTablet`, `opcoesIdentificacaoTablet`, `identificarTablet`, `renovarSessaoTablet`, `encerrarSessaoTablet`
- `notificacoes.ts`: `registrarTokenPush`, `removerTokenPush`, `enviarAvisoPush`
- `index.ts`: `iniciarSessaoLocal` (bloqueada fora dos emuladores locais via `local()` em `comum.ts`)

**Validação rígida de ambiente no backend (`functions/src/comum.ts`):**
- Em produção/piloto, `ambiente()` exige `process.env.LAVANDERON_AMBIENTE` (`piloto` ou `producao`) e `process.env.LAVANDERON_PROJETO` batendo exatamente com o `projectId` do projeto Firebase em execução. Esses valores vêm do arquivo `functions/.env.lavanderon-vision-piloto`.

---

## 4. Todas as Modificações e Arquivos Criados Nesta Sessão

### 4.1. Arquivos versionados modificados

1. **`lib/local/app_local.dart` (linhas 330–343)**
   - **O que mudou:** o botão `"Parear tablet da lavanderia"` na tela `_Login` foi condicionado a:
     ```dart
     if (!ambienteNuvem ||
         const bool.fromEnvironment('EXIBIR_TABLET'))
       TextButton( ... 'Parear tablet da lavanderia' ... ),
     ```
   - **Motivo:** ocultar o pareamento de tablet na versão web em nuvem (`piloto`/`producao`) conforme solicitado, mantendo-o visível no ambiente `local` e reativável na nuvem com `--dart-define=EXIBIR_TABLET=true` sem perder nenhuma linha do módulo de tablet.

2. **`firebase.json` (linhas 2–8)**
   - **O que mudou:**
     - Adicionado `"location": "southamerica-east1"` dentro de `"firestore"`.
     - Adicionado bloco `"auth": { "providers": { "emailPassword": true } }`.
   - **Motivo:** permitir provisionamento automático do Firestore na mesma região das Functions (`southamerica-east1`) e ativação declarativa do login por E-mail/Senha via `firebase deploy --only auth,firestore`.

### 4.2. Arquivos locais criados (todos ignorados pelo `.gitignore`)

1. **`config/firebase.piloto.local.json`**
   - Contém `AMBIENTE: "piloto"` e os campos públicos do app Web `Lavanderon Web` (`FIREBASE_PROJECT_ID`, `FIREBASE_APP_ID`, `FIREBASE_API_KEY`, `FIREBASE_AUTH_DOMAIN`, `FIREBASE_MESSAGING_SENDER_ID`, `FIREBASE_VAPID_KEY: ""`).
   - Usado por `scripts/preparar-firebase.ps1` para `--dart-define-from-file` e para gerar `build/firebase-web/firebase-messaging-config.js`.

2. **`config/vision.piloto.local.json`**
   - Carga inicial validada em dry-run (`Carga validada: 12 máquinas, 4 apartamentos (3 no piloto), 1 administradores.`):
     - **Administrador:** `Síndico Vision` (`ithalokkugler@gmail.com`)
     - **Máquinas:** `lav1` a `lav6` (Lavadora 1–6, ciclo 45 min) e `sec1` a `sec6` (Secadora 1–6, ciclo 60 min)
     - **Apartamentos de teste/piloto:**
       - `105` — ativo, `piloto: true`, morador `Ana`, código `518294`
       - `302` — ativo, `piloto: true`, morador `Maria`, código `873194`
       - `410` — ativo, `piloto: true`, morador `Carlos`, código `642915`
       - `508` — `suspenso`, `piloto: false` (para testar perfil bloqueado)
     - **Regras:** `antecedenciaDias: 7`, `lavagensDia: 2`, `secagensDia: 2`, `futurasMax: 6` (demais padrões aplicados por `importar-vision.cjs`).

3. **`functions/.env.lavanderon-vision-piloto`**
   - Conteúdo:
     ```env
     LAVANDERON_AMBIENTE=piloto
     LAVANDERON_PROJETO=lavanderon-vision-piloto
     ```
   - Lido automaticamente pelo Firebase CLI durante o deploy das Cloud Functions para injetar as variáveis de ambiente exigidas por `functions/src/comum.ts`.

---

## 5. Passos Pendentes para Concluir a Ativação (Checklist Exato)

### Passo A — 4 ações manuais no Console (dono da conta Google)

1. **Ativar plano Blaze:**  
   `https://console.firebase.google.com/project/lavanderon-vision-piloto/usage/details`  
   *(Recomendado: configurar alerta de orçamento, ex.: US$ 5/mês).*
2. **Criar conta Auth do Síndico:**  
   `https://console.firebase.google.com/project/lavanderon-vision-piloto/authentication/users`  
   → Adicionar usuário `ithalokkugler@gmail.com` com senha escolhida.
3. **Permissão IAM para Custom Tokens (`loginMorador`):**  
   `https://console.cloud.google.com/iam-admin/iam?project=lavanderon-vision-piloto`  
   → Editar `414216660903-compute@developer.gserviceaccount.com` e adicionar o papel **Criador de tokens da conta de serviço** (`roles/iam.serviceAccountTokenCreator`).
4. **Credencial temporária (ADC) para rodar a carga inicial:**  
   `https://console.firebase.google.com/project/lavanderon-vision-piloto/settings/serviceaccounts/adminsdk`  
   → **Gerar nova chave privada** (salva um `.json` local). **Apagar o arquivo assim que o Passo C concluir.**

### Passo B — Publicar as Cloud Functions

Na pasta `c:\Users\Ithalo\Desktop\Lavanderia\lavanderon` (PowerShell):

```powershell
npx -y firebase-tools@latest deploy --only functions --project lavanderon-vision-piloto --non-interactive
```

Isso publica todas as Cloud Functions v2 (incluindo o job agendado `processarCiclosAgendado` no Cloud Scheduler) na região `southamerica-east1` com as variáveis de `functions/.env.lavanderon-vision-piloto`.

### Passo C — Aplicar a carga inicial no Firestore e Claims do Síndico

Apontando `GOOGLE_APPLICATION_CREDENTIALS` para o `.json` baixado no Passo A.4:

```powershell
$env:GOOGLE_APPLICATION_CREDENTIALS = 'C:\caminho\para\lavanderon-vision-piloto-firebase-adminsdk-xxxx.json'
node functions/scripts/importar-vision.cjs --arquivo config/vision.piloto.local.json --projeto lavanderon-vision-piloto --ambiente piloto --aplicar --confirmar-projeto lavanderon-vision-piloto
Remove-Item Env:\GOOGLE_APPLICATION_CREDENTIALS
# Em seguida, apagar o arquivo JSON temporário do disco!
```

> O script é **idempotente**: preserva reservas existentes e estado operacional das máquinas, atualiza cadastros presentes no JSON e grava apenas o hash `scrypt` dos códigos de 6 dígitos.

### Passo D — Verificação Ponta a Ponta

1. Acessar `https://lavanderon-vision-piloto.web.app`.
2. Confirmar que o botão **"Parear tablet da lavanderia"** não aparece na tela de login.
3. **Testar Síndico:** alternar para **Administração**, entrar com `ithalokkugler@gmail.com` + senha cadastrada. Verificar painel operacional, lista das 12 máquinas, apartamentos e pedidos de acesso.
4. **Testar Morador (piloto):** em aba anônima, entrar em **Morador** com `302` / `Maria` / `873194` (ou `105` / `Ana` / `518294`). Criar uma reserva, confirmar que aparece na agenda e cancelar/testar.
5. **Testar concorrência:** com dois moradores diferentes (`302` e `105`), tentar reservar o mesmo horário/máquina simultaneamente e confirmar que apenas uma reserva é criada.

---

## 6. Guia de Manutenção e Evolução para Outras IAs

### 6.1. Como recompilar e republicar após alterar código Flutter ou Functions

- **Apenas Flutter Web (Hosting):**
  ```powershell
  cd c:\Users\Ithalo\Desktop\Lavanderia\lavanderon
  .\scripts\preparar-firebase.ps1 -Configuracao config\firebase.piloto.local.json
  npx -y firebase-tools@latest deploy --only hosting --project lavanderon-vision-piloto --non-interactive
  ```
- **Apenas Cloud Functions:**
  ```powershell
  npx -y firebase-tools@latest deploy --only functions --project lavanderon-vision-piloto --non-interactive
  ```
- **Tudo de uma vez (regras, índices, Functions e Hosting):**
  ```powershell
  .\scripts\preparar-firebase.ps1 -Configuracao config\firebase.piloto.local.json
  npx -y firebase-tools@latest deploy --only firestore,functions,hosting --project lavanderon-vision-piloto --non-interactive
  ```
  *(Nota: o parâmetro `-Publicar` de `preparar-firebase.ps1` chama `firebase` direto por padrão; como `firebase` não está instalado globalmente nesta máquina, use os dois comandos acima ou passe `-FirebaseCli` apontando para um wrapper/instalação global).*

### 6.2. Como gerenciar moradores, apartamentos e códigos

- **Pelo painel do Síndico:** `Administração → Operação → Moradores` permite aprovar pedidos de acesso ("Pedir acesso") e gerenciar cadastros diretamente na interface web.
- **Em lote (arquivo JSON):** edite `config/vision.piloto.local.json` e rode novamente `importar-vision.cjs` (dry-run primeiro sem `--aplicar`, depois com `--aplicar --confirmar-projeto lavanderon-vision-piloto`). O script só aceita apartamentos no formato `/^[1-6](?:0[1-9]|1[0-9]|20)$/` (andares 1 a 6, finais 01 a 20).

### 6.3. Como habilitar notificações Web Push (FCM)

1. No Firebase Console → **Configurações do projeto → Cloud Messaging → Certificados Push da Web**, gere/copie o **Par de chaves (VAPID pública)**.
2. Preencha `"FIREBASE_VAPID_KEY": "<chave_publica>"` em `config/firebase.piloto.local.json`.
3. Recompile (`preparar-firebase.ps1`) e republique o Hosting. Os arquivos `web/firebase-messaging-sw.js` e `web/push-bridge.js` já existem no projeto e o script gera `build/firebase-web/firebase-messaging-config.js` automaticamente.

### 6.4. Como reativar o módulo de Tablet no futuro

- O backend (`functions/src/tablet.ts`), as regras (`firestore.rules`) e a interface (`lib/local/tablet_local.dart`) estão **100% intactos**.
- Para exibir novamente o botão `"Parear tablet da lavanderia"` na tela de login web:
  - Remova a condição `if (!ambienteNuvem || const bool.fromEnvironment('EXIBIR_TABLET'))` em `lib/local/app_local.dart` (linha 330), **ou**
  - Adicione `"EXIBIR_TABLET": true` no JSON passado em `--dart-define-from-file` e recompile.

### 6.5. Como promover de `piloto` para `producao` no futuro

1. Idealmente, crie um novo projeto Firebase de produção (conforme `docs/PILOTO.md`), ou altere `AMBIENTE` para `"producao"` em:
   - `config/firebase.<destino>.local.json`
   - `functions/.env.<projeto>` (`LAVANDERON_AMBIENTE=producao`)
   - Carga via `importar-vision.cjs --ambiente producao` (atualiza `condominios/vision/config/ambiente` no Firestore e exige código de 6 dígitos para todos os apartamentos existentes).
2. Recompile o Flutter Web e republique `firestore,functions,hosting`.

---

## 7. Peculiaridades e Armadilhas Conhecidas Desta Máquina (Windows)

1. **`firebase` não está no PATH global:** usar sempre `npx -y firebase-tools@latest ...` (versão instalada em cache: `15.37.0`).
2. **Quirk do Node.js v24.19.0 no Windows:** alguns comandos da `firebase-tools` (ex.: `apps:sdkconfig`, `login`) imprimem `Assertion failed: !(handle->flags & UV_HANDLE_CLOSING), file src\win\async.c, line 94` e saem com código 1 **mesmo após concluírem com sucesso** (o JSON/resultado já foi impresso antes do encerramento do processo). Sempre verifique a saída real antes de assumir erro.
3. **`gcloud` não está instalado:** por isso `importar-vision.cjs` precisa de `GOOGLE_APPLICATION_CREDENTIALS` apontando para uma chave JSON temporária de conta de serviço (ou instalar o Google Cloud SDK e rodar `gcloud auth application-default login`).
4. **Tempo de build do Flutter Web:** `preparar-firebase.ps1` usa `--optimization-level=4` (`dart2js -O4`), que leva cerca de **4 a 5 minutos** nesta máquina. Para builds de validação rápida, é possível passar `-NivelOtimizacao 2` ao script.
5. **Segurança e Git:** nunca commitar `config/*.local.json`, `functions/.env.*` nem chaves JSON de Service Account. O `.gitignore` já protege os dois primeiros padrões.
6. **Referências complementares no repositório:**
   - `README.md` — visão geral, demo em memória e emuladores locais
   - `docs/ARQUITETURA.md` — regras de negócio e mapeamento completo
   - `docs/PILOTO.md` — checklist de aceite do piloto com moradores
   - `lib/data/firebase/README.md` — detalhes da camada Firebase
