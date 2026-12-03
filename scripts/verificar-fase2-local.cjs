// Teste mutável: execute apenas com emuladores efêmeros e seed fictícia.
// Endereços e projeto são fixos para impedir acesso acidental à nuvem.
const { randomUUID } = require('node:crypto');
const functions = 'http://127.0.0.1:5001/demo-lavanderon/southamerica-east1';
const auth = 'http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1';
const base = 'http://127.0.0.1:8080/v1/projects/demo-lavanderon/databases/(default)/documents';
const condo = `${base}/condominios/vision`;
const json = { 'Content-Type': 'application/json' };
function exigir(ok, message) { if (!ok) throw new Error(message); }
async function request(url, options = {}) {
  let response;
  try { response = await fetch(url, { ...options, redirect: 'error', signal: AbortSignal.timeout(30000) }); }
  catch (error) { throw new Error(`Falha ao conectar ao emulador ${new URL(url).origin}: ${error.message}`); }
  return { status: response.status, body: await response.json().catch(() => ({})) };
}
async function call(name, data, token) {
  return request(`${functions}/${name}`, {
    method: 'POST', headers: { ...json, ...(token ? { Authorization: `Bearer ${token}` } : {}) },
    body: JSON.stringify({ data }),
  });
}
function resultado(r, description) {
  exigir(r.status === 200 && r.body.result != null, `${description}: HTTP ${r.status} ${JSON.stringify(r.body.error ?? {})}`);
  return r.body.result;
}
async function morador(apto, nome) {
  const custom = resultado(await call('loginMorador', { apto, nome }), `Login ${nome}`).token;
  exigir(typeof custom === 'string', `Login ${nome}: token ausente.`);
  const r = await request(`${auth}/accounts:signInWithCustomToken?key=local-demo`, {
    method: 'POST', headers: json, body: JSON.stringify({ token: custom, returnSecureToken: true }),
  });
  exigir(r.status === 200 && typeof r.body.idToken === 'string', `Auth ${nome}: HTTP ${r.status}.`);
  return r.body.idToken;
}
async function sindico() {
  const r = await request(`${auth}/accounts:signInWithPassword?key=local-demo`, {
    method: 'POST', headers: json,
    body: JSON.stringify({ email: 'sindico@vision.test', password: 'LavanderonLocal!2026', returnSecureToken: true }),
  });
  exigir(r.status === 200 && typeof r.body.idToken === 'string', `Auth síndico: HTTP ${r.status}.`);
  return r.body.idToken;
}
const headers = (token) => ({ Authorization: `Bearer ${token}` });
function negado(r, label) {
  exigir(r.status === 403 && r.body.error?.status === 'PERMISSION_DENIED', `${label}: esperava 403 PERMISSION_DENIED, recebeu ${r.status}.`);
}
function dataSeguinte(data) {
  exigir(/^\d{4}-\d{2}-\d{2}$/.test(data), 'sessaoAtual.dataHoje inválida.');
  const d = new Date(`${data}T12:00:00Z`); d.setUTCDate(d.getUTCDate() + 1);
  return d.toISOString().slice(0, 10);
}
async function main() {
  const [maria, carlos, rafael, admin] = await Promise.all([
    morador('302', '  mArIa  '), morador('410', 'Carlos'), morador('508', 'Rafael'), sindico(),
  ]);
  const sessoes = await Promise.all([maria, carlos, rafael, admin].map(async (token) =>
    resultado(await call('sessaoAtual', {}, token), 'sessaoAtual')));
  for (const s of sessoes) {
    exigir(typeof s.papel === 'string' && typeof s.nome === 'string' && Number.isFinite(s.agoraMs) &&
      typeof s.dataHoje === 'string' && s.horaAtual != null && s.dataLimite != null && s.horaLimite != null,
    'sessaoAtual não retornou todos os campos esperados.');
  }
  exigir(sessoes[0].aptoId === '302' && sessoes[0].aptoAtivo === true &&
    sessoes[1].aptoId === '410' && sessoes[2].aptoId === '508' && sessoes[2].aptoAtivo === false &&
    sessoes[3].papel === 'sindico',
  'Dados de apartamento da sessão incorretos.');
  const data = dataSeguinte(sessoes[0].dataHoje);
  const dados = { data, hora: 12, tipo: 'lavadora', maquinaId: 'lav1' };
  const reqs = [maria, carlos].map((token) => ({ token, data: { ...dados, chaveIdempotencia: randomUUID() } }));
  const respostas = await Promise.all(reqs.map((r) => call('criarReserva', r.data, r.token)));
  const sucesso = respostas.findIndex((r) => r.status === 200);
  exigir(sucesso >= 0 && respostas.filter((r) => r.status === 200).length === 1,
    `Concorrência: esperava uma única confirmação: ${JSON.stringify(respostas)}.`);
  const falha = respostas[1 - sucesso];
  exigir(falha.body.error?.details?.codigo === 'SLOT_OCUPADO', `Concorrência: esperava SLOT_OCUPADO: ${JSON.stringify(falha.body)}.`);
  const reserva = resultado(respostas[sucesso], 'Reserva');
  exigir(typeof reserva.reservaId === 'string' && reserva.maquinaId === 'lav1', 'Retorno da reserva inválido.');
  const repetida = resultado(await call('criarReserva', reqs[sucesso].data, reqs[sucesso].token), 'Repetição idempotente');
  exigir(repetida.reservaId === reserva.reservaId, 'Repetição da chave criou outra reserva.');
  console.log('OK: somente uma reserva concorrente; repetição idempotente.');
  const agenda = await request(`${condo}/agendas/${data}`, { headers: headers(maria) });
  exigir(agenda.status === 200, `Leitura da agenda: HTTP ${agenda.status}.`);
  const slot = agenda.body.fields?.slots?.mapValue?.fields?.lav1_1200;
  const camposSlot = slot?.mapValue?.fields;
  exigir(camposSlot && Object.keys(camposSlot).sort().join(',') === 'aptoId,reservaId,status' &&
    camposSlot.aptoId?.stringValue === (sucesso === 0 ? '302' : '410') &&
    camposSlot.reservaId?.stringValue === reserva.reservaId && camposSlot.status?.stringValue === 'agendada',
  'Agenda não contém exatamente os campos públicos esperados para o slot.');
  exigir(!/Maria|Carlos|Rafael/i.test(JSON.stringify(agenda.body)), 'Agenda expõe nome de morador.');
  negado(await request(`${condo}/agendas/${data}`), 'Consulta anônima da agenda');
  const own = await request(`${condo}/reservas/${reserva.reservaId}`, { headers: headers(reqs[sucesso].token) });
  exigir(own.status === 200, `Leitura da própria reserva: HTTP ${own.status}.`);
  const aptoVencedor = sucesso === 0 ? '302' : '410';
  const consultaPropria = await request(`${condo}:runQuery`, {
    method: 'POST', headers: { ...json, ...headers(reqs[sucesso].token) },
    body: JSON.stringify({ structuredQuery: { from: [{ collectionId: 'reservas' }],
      where: { fieldFilter: { field: { fieldPath: 'aptoId' }, op: 'EQUAL', value: { stringValue: aptoVencedor } } } } }),
  });
  exigir(consultaPropria.status === 200 && Array.isArray(consultaPropria.body) &&
    consultaPropria.body.some((item) => item.document?.name?.endsWith(`/${reserva.reservaId}`)),
  `Consulta das próprias reservas falhou: HTTP ${consultaPropria.status}.`);
  negado(await request(`${condo}/reservas/${reserva.reservaId}`, { headers: headers(reqs[1 - sucesso].token) }), 'Leitura cruzada');
  negado(await request(`${condo}/reservas/verificacao-inexistente-${randomUUID()}`, { method: 'DELETE', headers: headers(reqs[sucesso].token) }), 'Escrita direta');
  const consultaRafael = await request(`${condo}/agendas/${data}`, { headers: headers(rafael) });
  exigir(consultaRafael.status === 200, `Consulta do suspenso: HTTP ${consultaRafael.status}.`);
  const bloqueada = await call('criarReserva', { ...dados, maquinaId: 'lav2', chaveIdempotencia: randomUUID() }, rafael);
  exigir(bloqueada.status !== 200 && bloqueada.body.error?.details?.codigo === 'APTO_SUSPENSO',
    `Reserva suspensa: esperava APTO_SUSPENSO, recebeu ${JSON.stringify(bloqueada.body)}.`);
  const consultaAdmin = await request(`${condo}/reservas/${reserva.reservaId}`, { headers: headers(admin) });
  exigir(consultaAdmin.status === 200, `Consulta do síndico: HTTP ${consultaAdmin.status}.`);
  console.log('OK: agenda sem nomes, privacidade, escrita negada, suspensão e consulta do síndico.');
}
main().catch((error) => { console.error(`FALHOU: ${error.message}`); process.exitCode = 1; });
