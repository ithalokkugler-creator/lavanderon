# Piloto web do Lavanderon

O ambiente **local** continua nos emuladores. O ambiente **piloto** exige que o
apartamento esteja na lista de participantes e que o morador informe seu código
de seis dígitos. O ambiente **producao** usa o mesmo código de acesso e permite
os apartamentos cadastrados fora da lista do piloto.

## Projetos Firebase

1. Crie um projeto para teste com dados fictícios e outro para o Vision. Use
   `AMBIENTE=piloto` nos dois durante a validação. Reserve `producao` para
   depois do aceite e da decisão de liberar os demais apartamentos.
2. Em cada projeto, cadastre um app Web, ative o login por e-mail e senha
   para a administração e crie o banco Firestore padrão. As Functions usam
   `southamerica-east1`.
3. Habilite o faturamento necessário para Cloud Functions e Cloud Scheduler.
   Configure os alertas de orçamento de cada projeto antes do piloto. Defina
   o valor mensal e os destinatários com a pessoa responsável pela conta.
   [Faturamento e alertas do Firebase](https://firebase.google.com/docs/projects/billing/budget-alerts) ·
   [Cloud Scheduler no Firebase](https://firebase.google.com/docs/functions/schedule-functions)
4. Na conta de serviço usada pelas Functions, confirme acesso de leitura e
   escrita ao Firestore, acesso administrativo ao Firebase Auth e permissão
   `iam.serviceAccounts.signBlob` para assinar tokens de login. Para o push,
   confirme a permissão de envio ao FCM.
   [Assinatura de tokens pelo Admin SDK](https://firebase.google.com/docs/auth/admin/create-custom-tokens) ·
   [Autorização do Firebase Cloud Messaging](https://firebase.google.com/docs/cloud-messaging/auth-server)

O [modelo web](../config/firebase.example.json) usa a configuração pública do
app Web registrada no Firebase. Crie um `.local.json` separado para cada
projeto e preencha os valores. Em cada app, copie também a chave **pública**
VAPID de Cloud Messaging para habilitar o botão de push. O navegador precisa de
HTTPS para o app pilotado. [Configuração de vários projetos](https://firebase.google.com/docs/projects/multiprojects) ·
[Push web do Firebase](https://firebase.google.com/docs/cloud-messaging/js/client)

## Carregar os dados

Use o [modelo de carga](../config/vision.example.json) para validar o ambiente
de testes. No arquivo do Vision, use os tempos medidos, os apartamentos
existentes, o acesso de cada apartamento e os moradores participantes. Crie
as contas da administração no Firebase Auth antes da carga. Cada administrador
define a própria senha. Use o e-mail da conta no arquivo.

O arquivo `config/vision.local.json` deve ficar fora do Git. Distribua o
código de cada apartamento diretamente aos seus moradores. O Firestore guarda
apenas a derivação do código e o sal, em um cadastro privado.

```powershell
# Valida os dados sem se conectar à nuvem.
node functions/scripts/importar-vision.cjs --arquivo config/vision.local.json --projeto ID_DO_PROJETO --ambiente piloto

# Aplica ao projeto indicado usando as credenciais da conta local.
node functions/scripts/importar-vision.cjs --arquivo config/vision.local.json --projeto ID_DO_PROJETO --ambiente piloto --aplicar --confirmar-projeto ID_DO_PROJETO
```

Para aplicar, a conta precisa de acesso ao Firestore e ao Firebase Auth no
projeto escolhido por meio de Application Default Credentials. A carga preserva
as reservas e o estado operacional das máquinas que já existem, atualiza os
cadastros presentes no arquivo e pode ser repetida para concluir uma carga
interrompida. [Credenciais padrão do Google Cloud](https://cloud.google.com/docs/authentication/application-default-credentials)

## Publicar e conferir

Execute na raiz do projeto com a Firebase CLI conectada.

```powershell
# Compila localmente para conferir a configuração e os arquivos do Hosting.
./scripts/preparar-firebase.ps1 -Configuracao config/firebase.homolog.local.json

# Publica regras, Functions e Hosting no destino explícito.
./scripts/preparar-firebase.ps1 -Configuracao config/firebase.homolog.local.json -Publicar -ConfirmarProjeto ID_DO_PROJETO
```

O comando compara a configuração local com a do app Web remoto e gera
`build/firebase-web` para o Hosting. As Functions recebem `.env.<projeto>`,
e o Cloud Scheduler passa a processar os ciclos a cada minuto. Use o projeto de
teste primeiro. Repita com o arquivo do Vision após o aceite.
[Publicação no Firebase Hosting](https://firebase.google.com/docs/hosting/quickstart)

## Aceite do piloto

- Apresentar a demonstração local ao síndico e confirmar com ele a lista de
  participantes e as regras antes de carregar os dados do Vision.
- Em dois navegadores, entrar como moradores diferentes, disputar o mesmo
  horário e observar que só uma reserva é criada na agenda compartilhada.
- Em Android e iPhone, aceitar e negar a permissão de notificação. Testar um
  aviso com o app em primeiro plano e em segundo plano e conferir a saída da
  conta se o aparelho for compartilhado. No iPhone, adicionar o site à Tela de
  Início para testar o push.
  [Notificações web no iOS](https://webkit.org/blog/13878/web-push-for-web-apps-on-ios-and-ipados/)
- Parear o tablet do Vision, identificar dois moradores em sequência e
  conferir que o retorno por inatividade limpa a tela e a sessão.
- Confirmar Wi-Fi, tomada, tempos dos programas e local para as roupas
  retiradas. Rodar por duas semanas com 5 a 10 apartamentos voluntários,
  incluindo um morador idoso e uma pessoa que usa apenas o tablet.
- Acompanhar comparecimento, disputas de horário, ocorrências e feedback
  sobre o tablet. Corrigir problemas no projeto de teste antes de abrir o
  acesso aos demais apartamentos.

Para conferir a separação entre ambientes antes de publicar, inicie os
emuladores, aplique a seed fictícia e rode
`node scripts/verificar-fase5-local.cjs` na raiz do projeto.
