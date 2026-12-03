// Verificação restrita aos emuladores locais; requer Node.js 22.
const { randomUUID } = require('node:crypto');

const functions = 'http://127.0.0.1:5001/demo-lavanderon/southamerica-east1';
const auth = 'http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1';
const condo = 'http://127.0.0.1:8080/v1/projects/demo-lavanderon' +
  '/databases/(default)/documents/condominios/vision';
const maquinas = `${condo}/maquinas`;

async function request(url, options = {}) {
  let response;
  try {
    response = await fetch(url, {
      ...options,
      redirect: 'error',
      signal: AbortSignal.timeout(30000),
    });
  } catch (error) {
    const endpoint = new URL(url);
    const destino = `${options.method ?? 'GET'} ${endpoint.origin}${endpoint.pathname}`;
    if (error.name === 'TimeoutError') {
      throw new Error(`Tempo limite de 30 s esgotado em ${destino}.`);
    }
    if (error.cause?.code === 'ECONNREFUSED') {
      throw new Error(`Conexão recusada em ${destino}. Confira se o emulador está ativo.`);
    }
    throw new Error(`Falha de conexão em ${destino}. Confira o emulador.`);
  }
  const body = await response.json().catch(() => ({}));
  return { status: response.status, body };
}

function exigir(condition, message) {
  if (!condition) throw new Error(message);
}

function negado(response, descricao) {
  exigir(response.status === 403 && response.body.error?.status === 'PERMISSION_DENIED',
    `${descricao}: esperava PERMISSION_DENIED (403), recebeu HTTP ${response.status}.`);
}

async function main() {
  const antes = Date.now();
  const sessao = await request(`${functions}/iniciarSessaoLocal`, {
    method: 'POST', headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ data: {} }),
  });
  exigir(sessao.status === 200 && typeof sessao.body.result?.token === 'string',
    `Callable não retornou token (HTTP ${sessao.status}). Confira os emuladores e a seed.`);
  const agoraMs = sessao.body.result.agoraMs;
  exigir(Number.isFinite(agoraMs) && agoraMs >= antes - 60000 && agoraMs <= Date.now() + 60000,
    'Callable retornou agoraMs ausente ou fora de um intervalo plausível de 60 segundos.');

  const login = await request(`${auth}/accounts:signInWithCustomToken?key=local-demo`, {
    method: 'POST', headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ token: sessao.body.result.token, returnSecureToken: true }),
  });
  exigir(login.status === 200 && typeof login.body.idToken === 'string',
    `Troca de token no Auth falhou (HTTP ${login.status}).`);
  const headers = { Authorization: `Bearer ${login.body.idToken}` };

  const lista = await request(maquinas, { headers });
  exigir(lista.status === 200, `Leitura autenticada falhou (HTTP ${lista.status}).`);
  const docs = lista.body.documents ?? [];
  exigir(!lista.body.nextPageToken, 'A coleção possui mais documentos do que a página retornada.');
  const tipos = docs.map((doc) => doc.fields?.tipo?.stringValue);
  exigir(docs.length === 12 && tipos.filter((tipo) => tipo === 'lavadora').length === 6 &&
    tipos.filter((tipo) => tipo === 'secadora').length === 6,
  `Esperava 6 lavadoras e 6 secadoras; recebeu ${docs.length} máquinas.`);
  console.log('OK: sessão autenticada e 6 lavadoras + 6 secadoras.');

  negado(await request(maquinas), 'Leitura sem autenticação');
  console.log('OK: leitura sem autenticação negada.');

  negado(await request(`${condo}/moradores`, { headers }),
    'Leitura de moradores com sessão local');
  console.log('OK: leitura de moradores negada à sessão local.');

  // Excluir um ID aleatório inexistente exercita a regra de escrita sem criar dados.
  const tentativa = await request(`${maquinas}/verificacao-inexistente-${randomUUID()}`, {
    method: 'DELETE', headers,
  });
  negado(tentativa, 'Escrita de cliente');
  console.log('OK: escrita de cliente negada.');
}

main().catch((error) => {
  console.error(`FALHOU: ${error.message}`);
  process.exitCode = 1;
});
