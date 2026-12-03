// Executa somente nos emuladores, com a seed fictícia já aplicada.
const assert = require('node:assert/strict');
const { createRequire } = require('node:module');
const { join } = require('node:path');
const { scryptSync } = require('node:crypto');
const requireFunctions = createRequire(join(__dirname, '../functions/package.json'));
const { ambiente, aptoPermitido, codigoValido, local } = require('../functions/lib/comum');

const hosts = {
  GCLOUD_PROJECT: 'demo-lavanderon',
  FIREBASE_AUTH_EMULATOR_HOST: '127.0.0.1:9099',
  FIRESTORE_EMULATOR_HOST: '127.0.0.1:8080',
};

function conferirAmbiente() {
  const chaves = [
    'GCLOUD_PROJECT', 'GOOGLE_CLOUD_PROJECT', 'FUNCTIONS_EMULATOR', 'FIREBASE_CONFIG',
    'FIREBASE_AUTH_EMULATOR_HOST', 'FIRESTORE_EMULATOR_HOST',
    'LAVANDERON_AMBIENTE', 'LAVANDERON_PROJETO',
  ];
  const anteriores = chaves.map(chave => [chave, process.env[chave]]);
  try {
    for (const chave of chaves) delete process.env[chave];
    assert.throws(ambiente, /Configuração de ambiente inválida/);
    assert.throws(local, /emuladores locais/);
    process.env.LAVANDERON_AMBIENTE = 'piloto';
    process.env.LAVANDERON_PROJETO = 'lavanderon-teste-ficticio';
    assert.throws(ambiente, /Configuração de ambiente inválida/);
    process.env.FIREBASE_CONFIG = JSON.stringify({ projectId: 'lavanderon-teste-ficticio' });
    assert.equal(ambiente(), 'piloto');
    assert.equal(aptoPermitido({ existente: true, piloto: true }), true);
    assert.equal(aptoPermitido({ existente: true }), false);
    const sal = Buffer.alloc(16, 55);
    const hash = scryptSync('518294', sal, 64);
    const participante = { pilotoCodigoHash: ['scrypt', sal.toString('hex'), hash.toString('hex')].join('$') };
    assert.equal(codigoValido(participante, '518294'), true);
    assert.equal(codigoValido(participante, '111111'), false);
    assert.equal(codigoValido(participante, 518294), false);
    assert.equal(codigoValido({}, '518294'), false);
    process.env.LAVANDERON_AMBIENTE = 'producao';
    assert.equal(aptoPermitido({ existente: true }), true);
    assert.equal(aptoPermitido({ existente: false, piloto: true }), false);
    process.env.GCLOUD_PROJECT = 'outro-projeto-ficticio';
    assert.throws(ambiente, /Configuração de ambiente inválida/);
    delete process.env.GCLOUD_PROJECT;
    process.env.FIREBASE_AUTH_EMULATOR_HOST = hosts.FIREBASE_AUTH_EMULATOR_HOST;
    assert.throws(ambiente, /Configuração de ambiente inválida/);
    Object.assign(process.env, hosts, { FUNCTIONS_EMULATOR: 'true' });
    assert.equal(ambiente(), 'local');
    assert.equal(codigoValido({}, undefined), true);
    process.env.FIRESTORE_EMULATOR_HOST = 'arquivos.invalid:8080';
    assert.throws(ambiente, /emuladores locais/);
    console.log('OK: projeto confirmado pelo runtime, isolamento e código de acesso.');
  } finally {
    for (const [chave, valor] of anteriores) {
      if (valor === undefined) delete process.env[chave]; else process.env[chave] = valor;
    }
  }
}

async function requisitar(url, token, dados) {
  const resposta = await fetch(url, {
    method: dados === undefined ? 'GET' : 'POST',
    redirect: 'error',
    headers: { 'Content-Type': 'application/json', ...(token ? { Authorization: 'Bearer ' + token } : {}) },
    ...(dados === undefined ? {} : { body: JSON.stringify(dados) }),
    signal: AbortSignal.timeout(50000),
  });
  return { status: resposta.status, dados: await resposta.json() };
}

async function conferirRegras() {
  for (const [variavel, destino] of Object.entries(hosts)) {
    assert.ok(!process.env[variavel] || process.env[variavel] === destino, variavel + ' incompatível com o teste local.');
    process.env[variavel] = destino;
  }
  const { initializeApp, deleteApp } = requireFunctions('firebase-admin/app');
  const { getAuth } = requireFunctions('firebase-admin/auth');
  const { getFirestore, FieldValue } = requireFunctions('firebase-admin/firestore');
  const app = initializeApp({ projectId: hosts.GCLOUD_PROJECT }, 'validar-fase5');
  const db = getFirestore(app);
  const condo = db.collection('condominios').doc('vision');
  const marca = condo.collection('config').doc('ambiente');
  const apto = condo.collection('apartamentos').doc('302');
  const [anterior, aptoAnterior] = await Promise.all([marca.get(), apto.get()]);
  async function autenticar(ambiente) {
    const token = await getAuth(app).createCustomToken('m302-1', { role: 'morador', condoId: 'vision', aptoId: '302', andar: 3, ambiente });
    const res = await requisitar('http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1/accounts:signInWithCustomToken?key=local',
      null, { token, returnSecureToken: true });
    assert.equal(res.status, 200);
    return res.dados.idToken;
  }
  const base = 'http://127.0.0.1:8080/v1/projects/demo-lavanderon/databases/(default)/documents/condominios/vision/';
  const maquina = token => requisitar(base + 'maquinas/lav1', token);
  try {
    assert.ok(aptoAnterior.exists, 'Aplique a seed fictícia antes de executar a verificação.');
    const [tokenLocal, piloto, producao] = await Promise.all(['local', 'piloto', 'producao'].map(autenticar));
    await marca.delete();
    assert.equal((await maquina(tokenLocal)).status, 200);
    assert.equal((await maquina(piloto)).status, 403);
    await marca.set({ ambiente: 'piloto', projeto: 'lavanderon-teste-ficticio' });
    await apto.update({ piloto: true, pilotoCodigoHash: 'valor fictício não pode sair do cadastro privado' });
    assert.equal((await maquina(piloto)).status, 200);
    assert.equal((await maquina(producao)).status, 403);
    assert.equal((await requisitar(base + 'apartamentos/302', piloto)).status, 403);
    await apto.update({ piloto: false });
    assert.equal((await maquina(piloto)).status, 403);
    await marca.set({ ambiente: 'producao', projeto: 'lavanderon-teste-ficticio' });
    assert.equal((await maquina(producao)).status, 200);
    assert.equal((await maquina(piloto)).status, 403);
    const push = await requisitar('http://127.0.0.1:5001/demo-lavanderon/southamerica-east1/registrarTokenPush',
      tokenLocal, { data: { token: 'registro-ficticio-de-notificacao' } });
    assert.equal(push.status, 403);
    console.log('OK: regras negam sessões de outro ambiente, cadastro privado e push local.');
  } finally {
    if (anterior.exists) await marca.set(anterior.data()); else await marca.delete();
    if (aptoAnterior.exists) {
      const valores = aptoAnterior.data();
      await apto.update({ piloto: valores.piloto ?? FieldValue.delete(), pilotoCodigoHash: valores.pilotoCodigoHash ?? FieldValue.delete() });
    }
    await db.terminate();
    await deleteApp(app);
  }
}

conferirAmbiente();
conferirRegras().catch(e => { console.error(e); process.exitCode = 1; });
