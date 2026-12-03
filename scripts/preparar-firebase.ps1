[CmdletBinding()]
param(
  [Parameter(Mandatory)]
  [string]$Configuracao,
  [switch]$SomenteValidar,
  [switch]$Publicar,
  [string]$ConfirmarProjeto,
  [string]$FirebaseCli = 'firebase',
  [string]$Flutter = 'flutter',
  [ValidateRange(0, 4)]
  [int]$NivelOtimizacao = 4
)

$ErrorActionPreference = 'Stop'
$configPath = (Resolve-Path -LiteralPath $Configuracao).Path
$config = Get-Content -LiteralPath $configPath -Raw -Encoding utf8 | ConvertFrom-Json
$projeto = $config.FIREBASE_PROJECT_ID

if ($config.AMBIENTE -cnotin @('piloto', 'producao') -or $projeto -cnotmatch '^[a-z][a-z0-9-]{4,28}[a-z0-9]$' -or
    $projeto -eq 'seu-projeto-firebase' -or $projeto -clike 'demo-*') {
  throw 'Informe um ambiente piloto ou producao e o ID do projeto Firebase correspondente.'
}
if ($config.FIREBASE_API_KEY -cnotmatch '^AIza[0-9A-Za-z_-]{35}$' -or
    $config.FIREBASE_MESSAGING_SENDER_ID -cnotmatch '^[0-9]{6,20}$' -or
    $config.FIREBASE_APP_ID -cnotmatch "^1:$($config.FIREBASE_MESSAGING_SENDER_ID):web:[0-9a-f]+$" -or
    $config.FIREBASE_AUTH_DOMAIN -cne "$projeto.firebaseapp.com") {
  throw 'Copie os campos da configuração do app Web no mesmo projeto Firebase.'
}
if ($config.FIREBASE_VAPID_KEY -and $config.FIREBASE_VAPID_KEY -cnotmatch '^[a-zA-Z0-9_-]{86,88}=?$') {
  throw 'Use a chave pública de Web Push do projeto em FIREBASE_VAPID_KEY.'
}
if ($Publicar -and ($SomenteValidar -or $ConfirmarProjeto -cne $projeto)) {
  throw 'Para publicar, informe em -ConfirmarProjeto o ID idêntico ao da configuração.'
}

Write-Output "Configuração web validada para $projeto ($($config.AMBIENTE))."
if ($SomenteValidar) { return }

$raiz = Split-Path -Parent $PSScriptRoot
Push-Location -LiteralPath $raiz
try {
  if ($Publicar) {
    $app = & $FirebaseCli apps:sdkconfig WEB $config.FIREBASE_APP_ID --project $projeto --json --non-interactive
    if ($LASTEXITCODE -ne 0) { throw 'Não foi possível consultar o app Web neste projeto com a conta conectada.' }
    $sdk = ($app -join [Environment]::NewLine | ConvertFrom-Json).result.sdkConfig
    if (-not $sdk -or $sdk.projectId -cne $projeto -or $sdk.appId -cne $config.FIREBASE_APP_ID -or
        $sdk.authDomain -cne $config.FIREBASE_AUTH_DOMAIN -or
        $sdk.apiKey -cne $config.FIREBASE_API_KEY -or $sdk.messagingSenderId -cne $config.FIREBASE_MESSAGING_SENDER_ID) {
      throw 'A configuração local diverge do app Web cadastrado no projeto.'
    }
  }

  & $Flutter build web --release --no-wasm-dry-run "--optimization-level=$NivelOtimizacao" --base-href / "--dart-define-from-file=$configPath" --output build/firebase-web
  if ($LASTEXITCODE -ne 0) { throw 'A compilação web falhou.' }

  $webConfig = [ordered]@{
    apiKey = $config.FIREBASE_API_KEY
    authDomain = $config.FIREBASE_AUTH_DOMAIN
    projectId = $projeto
    messagingSenderId = $config.FIREBASE_MESSAGING_SENDER_ID
    appId = $config.FIREBASE_APP_ID
  }
  $publicConfig = 'self.firebaseConfig = ' + ($webConfig | ConvertTo-Json -Compress) + ';'
  Set-Content -LiteralPath 'build/firebase-web/firebase-messaging-config.js' -Value $publicConfig -Encoding utf8
  if ($config.FIREBASE_VAPID_KEY -and -not (Test-Path -LiteralPath 'build/firebase-web/firebase-messaging-sw.js')) {
    throw 'O build precisa incluir o service worker para o Web Push.'
  }
  Write-Output 'Versão web gerada em build/firebase-web.'
  if (-not $Publicar) { return }

  $functionsEnv = "functions/.env.$projeto"
  $ambienteLine = "LAVANDERON_AMBIENTE=$($config.AMBIENTE)"
  $projetoLine = "LAVANDERON_PROJETO=$projeto"
  if (Test-Path -LiteralPath $functionsEnv) {
    $existentes = Get-Content -LiteralPath $functionsEnv -Encoding utf8
    $ambienteExistente = @($existentes | Where-Object { $_ -cmatch '^\s*LAVANDERON_AMBIENTE\s*=' })
    $projetoExistente = @($existentes | Where-Object { $_ -cmatch '^\s*LAVANDERON_PROJETO\s*=' })
    if ($ambienteExistente.Count -ne 1 -or $projetoExistente.Count -ne 1 -or
        $ambienteExistente[0] -cne $ambienteLine -or $projetoExistente[0] -cne $projetoLine) {
      throw "Revise $functionsEnv para alinhar o ambiente e o projeto com a versão que será publicada."
    }
  } else {
    Set-Content -LiteralPath $functionsEnv -Value @($ambienteLine, $projetoLine) -Encoding ascii
  }
  & $FirebaseCli deploy --only firestore,functions,hosting --project $projeto --non-interactive
  if ($LASTEXITCODE -ne 0) { throw "Falha na publicação de $projeto. Confira no Firebase quais serviços chegaram a ser atualizados." }
} finally {
  Pop-Location
}
