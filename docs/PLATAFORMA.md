# Plataforma multicondomínio — Fase 0 ("preparar a casa")

Este documento resume o que a Fase 0 do plano
(`../PREPARACAO-PLATAFORMA-MULTICONDOMINIO.md`) mudou no app, como criar um
condomínio e como migrar o piloto do Vision. Tudo continua no plano gratuito
(Spark), sem Cloud Functions.

## O que mudou

| Item | Onde | Resumo |
|---|---|---|
| 0.1 Condomínio como parâmetro | `lib/app/app_nuvem.dart` | O app descobre o condomínio pelo link `/c/{codigo}?k={chave}`, pelo que o aparelho guardou ou pelo `CONDO_PADRAO` do build. Sem nada disso, pede código e chave. |
| 0.2 Definição no lugar do seed | `lib/domain/models/condominio.dart`, `lib/data/demo/seed_definicao.dart` | A ação nº 1 de cada fila é `inicializar`, com a definição inteira (nome, apartamentos, máquinas, regras, travas, recursos, comunicados, tutoriais). A demo continua com o Vision fictício. |
| 0.3 Apartamentos de qualquer formato | `Apartamento.bloco/rotulo/ordem`, `gerarApartamentos`, `apartamentosDeLista` | Blocos ("A-302"), casas, números que não existem. Login, tablet e grade do síndico usam a estrutura. |
| 0.4 Hora do condomínio | `RelogioNuvem(fusoMinutos)`, `inicioDoDia`, `dataComo` | O motor trabalha na hora de parede do condomínio (guardada como UTC), não na do aparelho. O fuso fica no documento `nuvem/{c}`. |
| 0.5 Marca por condomínio | `InfoCondominio`, `LogoCicloCerto(assinatura:)` | "Lavanderia do {nomeCurto}" e textos da entrada vêm do condomínio. |
| 0.6 Login de verdade da equipe | `lib/app/equipe.dart`, `lib/domain/models/permissoes.dart` | E-mail e senha (Firebase Auth). Papéis e permissões em `condominios/{c}/membros/{uid}`; o menu e as rotas do síndico seguem as permissões. |
| 0.7 Moradores de verdade | `lib/data/demo/regras_moradores.dart`, tela **Moradores** do síndico | Cadastrar, editar, remover, colar planilha, aprovar/recusar pedidos de acesso. |
| 0.8 Fila curta | `lib/data/demo/foto_estado.dart`, `NuvemLavanderonRepository` | Foto do estado a cada 100 ações (gzip, em partes de até 900 KB) e cache no aparelho: reabrir o app lê só o que falta. |
| 0.9 Regras por condomínio | `firestore.rules`, `scripts/verificar-regras-nuvem.cjs` | Aparelho só entra com a chave; cada ação de equipe exige a permissão certa; um condomínio não lê o outro. 58 conferências no emulador. |

Ficou para depois:

- **Arquivo mensal do histórico** (parte do 0.8): com fotos + cache a abertura
  já fica curta; arquivar ações antigas só vale quando a fila passar de
  dezenas de milhares de ações.
- **0.10 Projeto de testes**: criar um segundo projeto Firebase grátis
  (ex.: `ciclocerto-testes`) precisa ser feito por você no console.
- Delegar a equipe ao síndico (`equipe.gerenciar`) e trocar a chave pelo
  app: Fase 1. Na Fase 0 isso é feito pela ferramenta abaixo, como dono.

## Modelo de dados

```
plataforma/geral                      { versaoMinima }
plataforma/geral/admins/{uid}         { papel: dono|suporte, ativo, nome, condominios? }
condominios/{c}                       { nome, nomeCurto, ativo, criadoEm }
condominios/{c}/privado/acesso        { chave }            ← chave dos aparelhos
condominios/{c}/membros/{uid}         { nome, email, papel, permissoes[], ativo }
condominios/{c}/sessoes/{uid}         { tipo, chave, criadaEm }   ← cada aparelho
nuvem/{c}                             { epoca, ancora, seq, fusoMinutos }
nuvem/{c}/epocas/{e}/acoes/{000000001} { seq, t, tipo, dados, cliente, autor }
nuvem/{c}/epocas/{e}/fotos/{000000100} { v, regras, seq, t, hash, partes, dados } (+ partes/{i})
```

Trocar a chave desliga todos os aparelhos antigos (as regras comparam a
chave da sessão com a atual).

## Primeira vez: criar o dono da plataforma

Uma vez só, no console do Firebase do projeto:

1. **Authentication → Users → Add user**: seu e-mail e uma senha forte.
   Copie o **User UID**.
2. **Firestore → Start collection** `plataforma`, documento `geral`
   (campo `versaoMinima` = `"1.0.0"`), e dentro dele a subcoleção `admins`
   com o documento `{UID}`: `papel` = `"dono"`, `ativo` = `true`,
   `nome` = `"Seu nome"`.

## Ferramenta da plataforma

```powershell
dart run tool/plataforma.dart ajuda
```

Ela entra com o login do dono (variáveis `CICLOCERTO_EMAIL` e
`CICLOCERTO_SENHA`, ou pergunta) e grava pelas mesmas regras do app.

Criar um condomínio:

```powershell
dart run tool/plataforma.dart definicao --saida config/condominios/aurora.local.json --nome "Residencial Aurora" --curto Aurora --blocos A,B --andares 1-6 --finais 1-4 --lavadoras 4 --secadoras 4
```

```powershell
dart run tool/plataforma.dart criar --codigo aurora --definicao config/condominios/aurora.local.json
```

```powershell
dart run tool/plataforma.dart membro --codigo aurora --email sindica@email.com --nome "Lúcia" --papel sindico
```

A saída mostra a chave e o link para os moradores
(`https://<site>/c/aurora?k=<chave>`). Os arquivos `*.local.json` não vão
para o git (podem ter nomes de moradores).

Para testar tudo sem tocar no projeto real, use `--emulador` (projeto
`demo-ciclocerto`) dentro de `firebase emulators:exec --only auth,firestore`;
o comando `dono-emulador` cria o dono lá.

## Conferir as regras no emulador

```powershell
$env:JAVA_HOME = 'C:\Program Files\Android\Android Studio\jbr'; $env:Path = "$env:JAVA_HOME\bin;$env:Path"; npx -y firebase-tools@latest emulators:exec --only firestore --project demo-ciclocerto "node scripts/verificar-regras-nuvem.cjs"
```

## Migrar o piloto do Vision (quando for publicar)

A fila antiga do Vision não tem a ação `inicializar`, então o app novo
mostra "condomínio não inicializado" até a migração. Faça tudo de uma vez:

1. Criar o dono (seção acima).
2. Publicar as regras novas: `npx -y firebase-tools@latest deploy --only firestore:rules --project lavanderon-vision-piloto`.
3. Levar o Vision para a estrutura nova (a fila antiga fica guardada, fora de uso):
   - definição de verdade: `dart run tool/plataforma.dart vision --saida config/condominios/vision.local.json`
     (ou a demonstração fictícia: `definicao --exemplo vision --saida config/condominios/vision-demo.local.json`)
   - `dart run tool/plataforma.dart criar --codigo vision --definicao config/condominios/vision.local.json --migrar`
     (cria o cadastro, a chave e a época nova com a ação `inicializar`; anote a chave)
4. Cadastrar a síndica: `membro --codigo vision --papel sindico ...`.
5. Build com `CONDO_PADRAO=vision` (e, se quiser que ninguém precise digitar
   a chave, `CONDO_PADRAO_CHAVE`) em `config/firebase.nuvem.local.json`, e
   publicar o hosting.

Os passos 2 e 5 precisam ir juntos: o app novo com as regras velhas (ou o
contrário) não abre.

---

# Fase 1 — Área da Plataforma

Primeiro na demonstração (tudo em memória), depois na nuvem (Firestore,
plano gratuito), com as mesmas telas. **Nada disso foi publicado ainda.**

## O que já está pronto

| Item | Onde | Resumo |
|---|---|---|
| 1.1 Plataforma em memória | `lib/domain/plataforma_repository.dart`, `lib/domain/models/plataforma.dart`, `lib/data/demo/demo_plataforma_repository.dart` | Interface completa e a versão em memória com 3 condomínios de exemplo (Vision fictício, Residencial Aurora com blocos, Edifício Jardins suspenso). Cada um tem o seu motor de verdade. |
| 1.2 Telas e rotas | `lib/ui/telas/plataforma/`, rotas `/plataforma/...` | Painel, lista, **Novo condomínio** (assistente em 6 passos), ficha (resumo com link + QR, equipe, regras e faixas, situação, histórico), Ferramentas, Modelos, Auditoria e Configurações. Guarda: `membro.plataforma`. Na demo: aba Síndico → "Entrar como CicloCerto (plataforma)". |
| 1.3 Convites (demo) | `ConviteTela` (`/convite/{token}`), `PainelEquipe` | Convite vale 7 dias, uma vez, e o e-mail precisa bater. Na demo, o botão "abrir convite" simula a pessoa aceitando. |
| 1.4 Equipe do síndico | `lib/ui/telas/sindico/sindico_equipe.dart`, `problemaNaConcessao` | Tela Equipe (`equipe.gerenciar`): convidar, desligar, mudar permissões, sem dar o que não tem nem mexer em si mesmo. Zelador/conselho não veem o botão de fechar a lavanderia. |
| 1.5 Travas no motor | `RegrasAdmin.atualizarConfig`, `camposRegras` (`config.dart`) | O síndico só muda dentro da faixa (só nas regras que mudou); regra travada não muda. A plataforma passa por cima (só o limite técnico). Regras mudadas pelo síndico ficam em `personalizadas`. Configurações do síndico mostram a faixa e o cadeado. |
| 1.6 Tarefas em massa (demo) | Ferramentas | Regra, faixa ou comunicado em todos / só quem usa o padrão / escolhidos. Prévia, relatório e desfazer (não pisa em quem mudou depois). |
| 1.7 Suporte e auditoria (demo) | `entrarModoSuporte`, faixa roxa na área do síndico | "Abrir como síndico" registra na auditoria; mudanças de regra em modo suporte também. |
| Suspensão | `RegrasAdmin.suspender/reativar` | Fechamento com `plataforma: true`: cancela as reservas futuras, o síndico não reabre. |

Ações novas na fila (todas `plataforma.*`, que as regras já só deixam o
dono/suporte gravar): `plataforma.config`, `plataforma.travas`,
`plataforma.dados`, `plataforma.suspender`, `plataforma.reativar`.
`versaoRegras` subiu para 2: ao publicar, fotos e caches antigos são
descartados e os aparelhos reprocessam a fila (normal).

Na 1.1.0 `versaoRegras` subiu para 3. Mudança no resultado do motor fica atrás
de `EstadoDemo.vale`/`valeNaAcao` (`lib/data/demo/versao_regras.dart`): só vale
para ações gravadas por app novo, para não reescrever a história da fila.

Testes: `test/fase1_test.dart` e `test/plataforma_test.dart` (112 no total).

## Na nuvem

| Item | Onde | Resumo |
|---|---|---|
| Plataforma no Firestore | `lib/data/nuvem/firestore_plataforma_repository.dart` | Mesma interface da demo. Abre a fila (motor) de cada condomínio no aparelho do dono para os números do painel, as regras e as tarefas em massa. As contas comuns (resumo, prévia, executar/desfazer) ficam em `lib/data/demo/plataforma_comum.dart`, usadas pela demo e pela nuvem. |
| Ligação no app | `lib/app/app_nuvem.dart` | Quem entra com e-mail recebe a plataforma: dono/suporte vão para `/plataforma/painel`; o síndico ganha a tela Equipe do próprio condomínio. Aparelho de morador continua sem plataforma. |
| Convite | `_TelaConvite` em `app_nuvem.dart` | Link `/c/{codigo}/#/convite/{token}`: a pessoa vê o convite sem precisar da chave, cria a senha (ou entra, se já tem conta) **com o e-mail do convite** e vira membro. Depois o endereço volta a `/c/{codigo}/`. |
| Regras | `firestore.rules` | Convites (criar, cancelar, aceitar), equipe pelo síndico (`equipe.gerenciar`, sem dar o que não tem, sem mexer em si nem em quem tem mais), lista de condomínios para dono/suporte sem limite, chave trocada pela plataforma, auditoria (a equipe registra só no próprio condomínio). **1.8 feito**: saíram as regras antigas da era Functions. |
| Conferência das regras | `scripts/verificar-regras-nuvem.cjs` | 175 conferências no emulador. |

Gravado no Firestore:

    condominios/{c}/convites/{token}   {email, nome, papel, permissoes, criadoEm (hora do servidor),
                                        criadoPor, criadoPorUid, cancelado, condominio, usadoEm?, usadoPor?}
    condominios/{c}/membros/{uid}      + {desde, convite} quando veio de convite
    plataforma/geral/tarefas/{id}      {pedido, itens, andamento, criadaEm, autor, antes}
    plataforma/geral/modelos/{id}      {nome, descricao, config, travas, padrao}
    plataforma/geral/auditoria/{id}    {quando, autor, autorUid, acao, detalhe, condoId?}

O convite vence 7 dias depois de `criadoEm` (as regras conferem). Excluir um
condomínio, na nuvem, desliga: marca `excluido`, apaga a chave (nenhum
aparelho entra) e desliga a equipe; a fila fica guardada.

Limites conhecidos (plano gratuito, sem Functions):

- O e-mail de quem aceita não é verificado: quem tiver o link **e** criar
  conta com aquele e-mail entra. O link é secreto (24 letras) e vale 7 dias.
- Tarefas em massa rodam no aparelho do dono, condomínio por condomínio; se
  a página fechar no meio, vale o que já foi aplicado (gravado a cada
  condomínio). Depois de 15 minutos a tarefa aparece como concluída e o que
  foi aplicado pode ser desfeito. Um condomínio com erro não para os outros.
- Configurações globais: versão mínima, aviso para todos e contato do
  suporte são guardados, mas o app dos condomínios ainda não os usa.
- Suporte com lista de condomínios não executa tarefas em massa (só o dono).

## Testar a nuvem nos emuladores (sem tocar no projeto real)

    # 1) emuladores (Auth 9099 + Firestore 8080), projeto de teste
    npx -y firebase-tools@latest emulators:start --only firestore,auth --project demo-ciclocerto
    # 2) dono e condomínio de teste
    dart run tool/plataforma.dart vision --saida <pasta>/vision-teste.json
    dart run tool/plataforma.dart dono-emulador --emulador --email dono@teste.local --senha teste-dono-123
    # (com CICLOCERTO_EMAIL=dono@teste.local e CICLOCERTO_SENHA=teste-dono-123)
    dart run tool/plataforma.dart criar --emulador --codigo vision --definicao <pasta>/vision-teste.json --chave teste-vision
    # 3) app ligado aos emuladores, servido em http://localhost:8090
    flutter build web --release --base-href / --no-wasm-dry-run --dart-define-from-file=config/firebase.emulador.json --output build/emulador
    node .claude/servir-emulador.js

Abra `http://localhost:8090/c/vision?k=teste-vision`, entre com o dono de
teste e use a Área da Plataforma. `config/firebase.emulador.json` só tem
valores falsos (projeto `demo-…`), por isso pode ir para o Git.

## O que falta

Publicado em 07/12/2026 (regras e site). Versão 1.1.0 publicada em 14/12/2026
(regras primeiro, depois o site), com o código no Git.

1. Convidar o síndico de verdade do Vision pelo app e desligar o login
   fictício (`membro --desligar`).
2. Configurações globais de verdade: faixa do aviso geral, conferência da
   versão mínima e contato do suporte no app.
3. Alertas do painel que faltam (seção 5.2 da preparação): convite parado há
   7 dias, sem reservas há 7 dias, foto que não bateu.
4. Tarefa em massa à prova de repetição (`nuvem/{c}/aplicadas/{tarefaId}`).
5. Exportar os dados antes de excluir um condomínio; limpeza de ações
   antigas depois das fotos.
6. Fase 2 (Blaze, só com aprovação) e Fase 3 (cobrança, domínio, LGPD).
