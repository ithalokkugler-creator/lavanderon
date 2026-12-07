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
