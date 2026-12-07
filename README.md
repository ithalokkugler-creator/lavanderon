# CicloCerto (antigo Lavanderon)

Demonstração do sistema de reserva da lavanderia do Condomínio Vision, feita
em Flutter Web e português do Brasil. Por padrão, a aplicação roda em memória
no navegador com dados fictícios. Há também uma fundação Firebase local para
experimentar login, agenda e reservas usando emuladores.

## O que a demo mostra

- Reserva de lavadoras e secadoras em horários de 1 hora, 24 horas por dia.
- Confirmação de uso, cronômetro e aviso de roupa pronta.
- "Usar agora", troca de máquina e "a máquina está ocupada".
- Problemas em máquinas e na lavanderia, com bloqueio e realocação de reservas.
- Roupa esquecida e roupa retirada.
- Perfis de morador, tablet e síndico.
- Relógio simulado: começa hoje às 18:40 e pode ser avançado para ver as
  regras acontecerem (não comparecimento, avisos, fim de bloqueios).

Usuários de teste (apartamento, nome): 302 Maria, 410 Carlos, 105 Ana e
508 Rafael (apartamento suspenso).

**Acesse:** https://ithalokkugler-creator.github.io/lavanderon/

## Como apresentar

- A aba **DEMO** na borda direita abre o painel de demonstração. Nele você avança o relógio (+5 min, +15 min, +1 h), troca entre Morador, Tablet e Síndico, entra direto como um morador de teste e restaura os dados.
- Em tela grande (projetor ou computador), o painel também mostra a tela **como celular** ou **como tablet**, dentro de uma moldura.
- O próprio painel traz um roteiro sugerido. Resumindo:
  1. Entre como Maria (302).
  2. Toque em "Começar agora" na reserva das 19:00: a Lavadora 4 está livre, então não precisa esperar, e o cronômetro liga.
  3. Avance +5 min, abra a Lavadora 3 e registre a retirada da roupa do 410 para o balcão.
  4. Passe para o Tablet.
  5. Termine na área do Síndico.
- Os dados ficam só na memória do navegador. Ao recarregar a página, tudo volta ao estado inicial (hoje, 18:40).

## Como rodar

```bash
flutter pub get
flutter run -d chrome
```

### Firebase local

Esta opção experimental usa somente os emuladores Firebase com o projeto
`demo-lavanderon`. O modo padrão acima continua usando a demo em memória.
São necessários Flutter com suporte web, Node.js 22 e Firebase CLI (`firebase`).
Para a Firebase CLI 15.x, use Java 21 ou superior para o Firestore Emulator.
Os comandos abaixo usam PowerShell e partem da raiz do projeto.

Se o Java não estiver disponível e o Android Studio estiver instalado no caminho
padrão, configure o Java dele nesta sessão do PowerShell antes dos emuladores:

```powershell
$env:JAVA_HOME = 'C:\Program Files\Android\Android Studio\jbr'
$env:Path = "$env:JAVA_HOME\bin;$env:Path"
java -version
```

Confirme que a versão exibida é 21 ou superior. Execute o Chrome na mesma
máquina dos emuladores, pois o modo local acessa `127.0.0.1` (loopback).

1. Instale e compile as Functions.

   ```powershell
   cd functions
   npm ci
   npm run build
   cd ..
   ```

2. Em um terminal, mantenha os emuladores em execução.

   ```powershell
   firebase emulators:start --project demo-lavanderon
   ```

3. Em outro terminal, popule os emuladores Firestore e Auth com dados fictícios.

   ```powershell
   cd functions
   $env:GCLOUD_PROJECT = 'demo-lavanderon'
   $env:FIRESTORE_EMULATOR_HOST = '127.0.0.1:8080'
   $env:FIREBASE_AUTH_EMULATOR_HOST = '127.0.0.1:9099'
   npm run seed
   cd ..
   ```

   A seed cria os documentos fictícios ausentes e preserva os existentes,
   inclusive valores alterados. No Auth, cria o síndico se ausente e completa
   seus claims; não redefine a senha de uma conta existente. Para restaurar o
   estado inicial, reinicie o armazenamento dos emuladores. Sem importação ou exportação, os dados são
   temporários.

4. Verifique a integração e execute o aplicativo.

   ```powershell
   node scripts/verificar-firebase-local.cjs
   flutter pub get
   flutter run -d chrome --dart-define=AMBIENTE=local
   ```

O teste da fundação `verificar-firebase-local.cjs` continua disponível. O teste
`verificar-fase2-local.cjs` autentica os moradores fictícios Maria (302), Carlos
(410) e Rafael (508, suspenso), além do síndico local
`sindico@vision.test` / `LavanderonLocal!2026`. Ele verifica a sessão, a
concorrência e a idempotência das reservas, a agenda sem nomes e as permissões
de leitura e escrita. Ambos usam somente `127.0.0.1`, projeto
`demo-lavanderon` e saem com código diferente de zero em caso de falha.

**Execute as verificações das fases 2 e 3 somente em emuladores isolados e efêmeros.**
Elas criam reservas fictícias e alteram a agenda: não as execute em uma sessão em
uso. Para um ambiente limpo, inicie os emuladores sem `--import` nem `--export`,
aplique a seed, execute o teste e encerre os emuladores; os dados temporários
serão descartados. Uma execução anterior pode afetar o resultado. No terminal
na raiz do projeto, execute:

```powershell
node scripts/verificar-fase2-local.cjs
node scripts/verificar-fase3-local.cjs
node scripts/verificar-fase4-local.cjs
```

A verificação da fase 3 exercita combos, troca e cancelamento, início e
finalização de uso, cronômetro e processamento de ciclos. Ela altera dados e
horários fictícios para verificar eventos temporais; não faz parte da abertura
normal do aplicativo. Como os testes alteram o mesmo ambiente, use uma sessão
limpa para cada verificação e aplique a seed novamente após reiniciar.

A verificação da fase 4 cobre pedidos de acesso, permissões, manutenção,
fechamentos, ocorrências, roupas retiradas, conteúdo e sessões do tablet.
Execute-a em emuladores limpos com a seed fictícia do Vision.

Para processar automaticamente não comparecimentos e ciclos encerrados durante
o uso local, mantenha o worker abaixo em outro terminal após iniciar e popular
os emuladores. Ele usa o relógio do servidor e altera dados do emulador; não o
execute junto à verificação da fase 3, que processa suas próprias fixtures.

```powershell
cd functions
$env:GCLOUD_PROJECT = 'demo-lavanderon'
$env:FIRESTORE_EMULATOR_HOST = '127.0.0.1:8080'
$env:FIREBASE_AUTH_EMULATOR_HOST = '127.0.0.1:9099'
node scripts/ciclos.cjs
```

Mantenha todo o fluxo local, sem credenciais ou dados reais. Reserve as portas
5001 (Functions), 9099 (Auth) e 8080 (Firestore) para os emuladores.

Com `AMBIENTE=local`, selecione Morador e entre com apartamento e primeiro nome
fictícios. O painel oferece reservas individuais ou em combo, uso imediato,
confirmação e antecipação, troca e cancelamento, ajuste de cronômetro e registro
de retirada. O perfil suspenso pode consultar, mas não reservar. Em
Administração, o síndico entra com o e-mail e senha locais acima. A demo padrão permanece em
memória e não exige emuladores.

### Operação local e tablet

- Na entrada de morador, use **Pedir acesso** para enviar um pedido. Em
  **Administração → Operação → Moradores**, aprove o pedido ou edite os
  cadastros. A seed inclui os 120 números de apartamento do Vision.
- Em **Operação**, a administração consulta as estatísticas, gerencia a
  disponibilidade das máquinas, revisa ocorrências e confirma o impacto
  antes de fechar a lavanderia. O morador registra problemas e retiradas
  em **Relatos e roupas retiradas**.
- Em **Comunicados e conteúdo**, a administração publica notícias e
  tutoriais, envia avisos e acompanha sugestões. O morador consulta seus
  avisos, acompanha notícias e vota nas sugestões em **Avisos e conteúdo**.
- Em **Gerenciar tablets**, gere um código de pareamento. Abra uma sessão
  separada do navegador, selecione **Parear tablet da lavanderia** e digite
  o código. O painel fica aberto para consulta. Toque em **Usar a lavanderia**
  para se identificar. A inatividade limpa o formulário de identificação
  ou encerra a sessão em andamento e devolve o aparelho ao painel público.

Testes e análise:

```bash
flutter test
flutter analyze
```

## Arquitetura (resumo)

```
lib/domain/   modelos, AppErro e o contrato LavanderonRepository
lib/data/demo implementação em memória, relógio simulado e dados do Vision
lib/app/      providers (Riverpod), rotas e app
lib/ui/       interface da demo (importa o contrato via lib/ui/dominio.dart)
  tema/       cores, tipografia e tema Material 3 da marca
  widgets/    componentes: logotipo, cartões de máquina, cronômetro, roupas retiradas
  fluxos/     fluxos usados no celular e no tablet: confirmar uso, máquina ocupada, relatos, roupa
  telas/      entrada, morador/, tablet/, sindico/
  demo/       painel de demonstração, moldura celular/tablet e alertas em destaque
lib/core/     formatos pt_BR e utilitários
```

As telas se adaptam à largura: abaixo de 720 px usam barra inferior (celular); acima disso, menu lateral (tablet e computador).

A interface da demo usa `LavanderonRepository`. O painel local consulta os
emuladores diretamente. Detalhes, cobertura das regras de negócio
e o mapeamento para Cloud Functions estão em
[`docs/ARQUITETURA.md`](docs/ARQUITETURA.md).

A plataforma multicondomínio (Fase 0: condomínio por link, login da equipe,
moradores, fotos da fila e regras por condomínio) está em
[`docs/PLATAFORMA.md`](docs/PLATAFORMA.md).

## Evolução da integração Firebase

A fase local cobre login, agenda, reservas, operação da lavanderia, conteúdo e
pareamento de tablets. O mapeamento para a integração futura está em
[`lib/data/firebase/README.md`](lib/data/firebase/README.md).

## Publicação

O [guia da fase 5](docs/PILOTO.md) descreve os projetos Firebase, a carga
privada dos dados, a publicação web e a verificação do piloto.

O workflow `.github/workflows/deploy.yml` compila `flutter build web --release`
com `--base-href /<nome-do-repositorio>/` e publica no GitHub Pages a cada push
na `main`. A estratégia de URL é a padrão (com `#`), pois o GitHub Pages não
reescreve rotas.
