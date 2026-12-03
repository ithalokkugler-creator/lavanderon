// Teste mutável: somente em emuladores isolados, efêmeros e com seed fictícia.
const { randomUUID } = require('node:crypto');
const { createRequire } = require('node:module');
const requireFunctions = createRequire(require('node:path').join(__dirname, '../functions/package.json'));
const functions = 'http://127.0.0.1:5001/demo-lavanderon/southamerica-east1';
const auth = 'http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1';
const base = 'http://127.0.0.1:8080/v1/projects/demo-lavanderon/databases/(default)/documents/condominios/vision';
const json = { 'Content-Type': 'application/json' };
const key = () => randomUUID();
let dbLocal;
function exigir(ok, mensagem) { if (!ok) throw new Error(mensagem); }
// O SDK Admin é usado apenas nas fixtures temporais. Recusar qualquer destino
// fornecido pelo ambiente que não seja exatamente o emulador esperado.
function firestoreLocal() {
  for (const [nome, valor] of Object.entries({ GCLOUD_PROJECT: 'demo-lavanderon',
    FIRESTORE_EMULATOR_HOST: '127.0.0.1:8080', FIREBASE_AUTH_EMULATOR_HOST: '127.0.0.1:9099' })) {
    exigir(!process.env[nome] || process.env[nome] === valor, `${nome} incompatível com teste local.`);
    process.env[nome] = valor;
  }
  const { initializeApp } = requireFunctions('firebase-admin/app');
  const { getFirestore, Timestamp } = requireFunctions('firebase-admin/firestore');
  dbLocal = getFirestore(initializeApp({ projectId: 'demo-lavanderon' }, 'verificar-fase3'));
  return { condo: dbLocal.collection('condominios').doc('vision'), Timestamp };
}
async function request(url, options = {}) {
  let response;
  try { response = await fetch(url, { ...options, redirect: 'error', signal: AbortSignal.timeout(30000) }); }
  catch (e) { throw new Error(`Falha no emulador ${new URL(url).origin}: ${e.message}`); }
  return { status: response.status, body: await response.json().catch(() => ({})) };
}
async function call(name, data, token) {
  return request(`${functions}/${name}`, { method: 'POST',
    headers: { ...json, ...(token ? { Authorization: `Bearer ${token}` } : {}) },
    body: JSON.stringify({ data }) });
}
function resultado(r, label) {
  exigir(r.status === 200 && r.body.result != null, `${label}: HTTP ${r.status} ${JSON.stringify(r.body.error ?? {})}`);
  return r.body.result;
}
async function morador(apto, nome) {
  const token = resultado(await call('loginMorador', { apto, nome }), `Login ${nome}`).token;
  const r = await request(`${auth}/accounts:signInWithCustomToken?key=local-demo`, {
    method: 'POST', headers: json, body: JSON.stringify({ token, returnSecureToken: true }),
  });
  exigir(r.status === 200 && typeof r.body.idToken === 'string', `Auth ${nome}: HTTP ${r.status}`);
  return r.body.idToken;
}
async function documento(caminho, token) {
  return request(`${base}/${caminho}`, { headers: { Authorization: `Bearer ${token}` } });
}
async function reservasDoApto(token, aptoId) {
  const r = await request(`${base}:runQuery`, { method: 'POST',
    headers: { ...json, Authorization: `Bearer ${token}` },
    body: JSON.stringify({ structuredQuery: { from: [{ collectionId: 'reservas' }],
      where: { fieldFilter: { field: { fieldPath: 'aptoId' }, op: 'EQUAL', value: { stringValue: aptoId } } } } }) });
  exigir(r.status === 200 && Array.isArray(r.body), `Consulta de reservas: HTTP ${r.status}`);
  return r.body.filter(x => x.document).map(x => x.document.name).sort();
}
function adicionarDias(data, dias) {
  exigir(/^\d{4}-\d{2}-\d{2}$/.test(data), 'Data da sessão inválida.');
  const d = new Date(`${data}T12:00:00Z`); d.setUTCDate(d.getUTCDate() + dias);
  return d.toISOString().slice(0, 10);
}
function slot(agenda, maquina, hora) {
  return agenda.body.fields?.slots?.mapValue?.fields?.[`${maquina}_${String(hora).padStart(2, '0')}00`]?.mapValue?.fields;
}
async function main() {
  const [maria, carlos] = await Promise.all([morador('302', 'Maria'), morador('410', 'Carlos')]);
  const sessao = resultado(await call('sessaoAtual', {}, maria), 'Sessão');
  const data = adicionarDias(sessao.dataHoje, 1);
  const diaSeguinte = adicionarDias(data, 1);
  resultado(await call('criarReserva', { data: diaSeguinte, hora: 0, tipo: 'secadora', maquinaId: 'sec1', chaveIdempotencia: key() }, carlos), 'Reserva que provoca conflito');
  const reservasAntes = await reservasDoApto(maria, '302');
  const conflito = await call('criarReservaCombo', { data, hora: 23, lavadoraId: 'lav1', secadoraId: 'sec1', chaveIdempotencia: key() }, maria);
  exigir(conflito.status !== 200 && conflito.body.error?.details?.codigo === 'SLOT_OCUPADO', `Combo conflitante: ${JSON.stringify(conflito.body)}`);
  const agendaAposFalha = await documento(`agendas/${data}`, maria);
  exigir((agendaAposFalha.status === 404 || agendaAposFalha.status === 200) && !slot(agendaAposFalha, 'lav1', 23), 'Combo falhou mas deixou slot parcial na agenda.');
  exigir(JSON.stringify(await reservasDoApto(maria, '302')) === JSON.stringify(reservasAntes), 'Combo falhou mas deixou reserva parcial.');
  const dadosCombo = { data, hora: 23, lavadoraId: 'lav1', secadoraId: 'sec2', chaveIdempotencia: key() };
  const combo = resultado(await call('criarReservaCombo', dadosCombo, maria), 'Combo atravessando meia-noite');
  const repetido = resultado(await call('criarReservaCombo', dadosCombo, maria), 'Repetição do combo');
  exigir(JSON.stringify(combo) === JSON.stringify(repetido), 'Combo repetido retornou resultado diferente.');
  const agenda1 = await documento(`agendas/${data}`, maria);
  const agenda2 = await documento(`agendas/${diaSeguinte}`, maria);
  const lav = slot(agenda1, 'lav1', 23), sec = slot(agenda2, 'sec2', 0);
  exigir(lav?.reservaId?.stringValue && sec?.reservaId?.stringValue && lav.aptoId?.stringValue === '302' && sec.aptoId?.stringValue === '302', 'Combo não ocupou os dois dias esperados.');
  console.log('OK: combo atômico, idempotente e atravessando meia-noite.');

  const idLav = lav.reservaId.stringValue, idSec = sec.reservaId.stringValue;
  const trocaDados = { reservaId: idLav, maquinaId: 'lav2', chaveIdempotencia: key() };
  const troca = resultado(await call('trocarReserva', trocaDados, maria), 'Troca de máquina');
  const trocaRepetida = resultado(await call('trocarReserva', trocaDados, maria), 'Repetição da troca');
  exigir(troca.maquinaId === 'lav2' && JSON.stringify(troca) === JSON.stringify(trocaRepetida), 'Troca ou idempotência incorreta.');
  const agendaTrocada = await documento(`agendas/${data}`, maria);
  exigir(!slot(agendaTrocada, 'lav1', 23) && slot(agendaTrocada, 'lav2', 23)?.reservaId?.stringValue === idLav, 'Troca não atualizou a agenda.');
  const cancelamento = { reservaId: idLav, cancelarCombo: true, chaveIdempotencia: key() };
  const cancelado = resultado(await call('cancelarReserva', cancelamento, maria), 'Cancelamento do combo');
  exigir(JSON.stringify(cancelado) === JSON.stringify(resultado(await call('cancelarReserva', cancelamento, maria), 'Repetição do cancelamento')), 'Cancelamento não é idempotente.');
  const [aposCancelamento1, aposCancelamento2] = await Promise.all([documento(`agendas/${data}`, maria), documento(`agendas/${diaSeguinte}`, maria)]);
  exigir(!slot(aposCancelamento1, 'lav2', 23) && !slot(aposCancelamento2, 'sec2', 0), 'Cancelamento não liberou os dois slots.');
  const secCancelada = await documento(`reservas/${idSec}`, maria);
  exigir(secCancelada.status === 200 && secCancelada.body.fields?.status?.stringValue === 'cancelada', 'Segunda reserva do combo não foi cancelada.');
  console.log('OK: troca e cancelamento do combo.');

  const usoDados = { tipo: 'lavadora', maquinaId: 'lav3', duracaoMin: 30, chaveIdempotencia: key() };
  const uso = resultado(await call('usarAgora', usoDados, maria), 'Usar agora');
  exigir(typeof uso.reservaId === 'string' && uso.maquinaId === 'lav3', 'Retorno de usar agora inválido.');
  exigir(JSON.stringify(uso) === JSON.stringify(resultado(await call('usarAgora', usoDados, maria), 'Repetição de usar agora')), 'Usar agora não é idempotente.');
  const ajusteDados = { reservaId: uso.reservaId, deltaMin: 5, chaveIdempotencia: key() };
  const ajuste = resultado(await call('ajustarCronometro', ajusteDados, maria), 'Ajuste do cronômetro');
  exigir(ajuste.terminoCicloMs === uso.terminoCicloMs + 5 * 60000, 'Ajuste não acrescentou cinco minutos.');
  exigir(JSON.stringify(ajuste) === JSON.stringify(resultado(await call('ajustarCronometro', ajusteDados, maria), 'Repetição do ajuste')), 'Ajuste não é idempotente.');
  const segundoAjuste = resultado(await call('ajustarCronometro', { reservaId: uso.reservaId, deltaMin: -5, chaveIdempotencia: key() }, maria), 'Segundo ajuste do cronômetro');
  exigir(segundoAjuste.terminoCicloMs === uso.terminoCicloMs, 'Segundo ajuste não subtraiu cinco minutos.');
  const finalDados = { reservaId: uso.reservaId, chaveIdempotencia: key() };
  const finalizado = resultado(await call('finalizarUso', finalDados, maria), 'Finalização de uso');
  exigir(JSON.stringify(finalizado) === JSON.stringify(resultado(await call('finalizarUso', finalDados, maria), 'Repetição da finalização')), 'Finalização não é idempotente.');
  console.log('OK: uso imediato, ajuste e finalização.');

  const futura = resultado(await call('criarReserva', { data, hora: 14, tipo: 'lavadora', maquinaId: 'lav4', chaveIdempotencia: key() }, maria), 'Reserva para antecipação');
  const confirmarDados = { reservaId: futura.reservaId, duracaoMin: 30, chaveIdempotencia: key() };
  const confirmada = resultado(await call('confirmarUso', confirmarDados, maria), 'Antecipação');
  exigir(confirmada.reservaId === futura.reservaId && confirmada.inicioMs < futura.inicioMs && Number.isFinite(confirmada.terminoCicloMs), 'Reserva não foi antecipada.');
  exigir(JSON.stringify(confirmada) === JSON.stringify(resultado(await call('confirmarUso', confirmarDados, maria), 'Repetição da confirmação')), 'Confirmação não é idempotente.');
  const agendaAntecipada = await documento(`agendas/${data}`, maria);
  exigir(!slot(agendaAntecipada, 'lav4', 14), 'Antecipação não liberou slot antigo.');
  console.log('OK: confirmação antecipada.');

  const falta = resultado(await call('criarReserva', { data, hora: 15, tipo: 'lavadora', maquinaId: 'lav5', chaveIdempotencia: key() }, carlos), 'Reserva para não comparecimento');
  const { condo, Timestamp } = firestoreLocal();
  const passado = Timestamp.fromMillis(Date.now() - 60 * 60000);
  // Mova a fixture de falta para um slot passado consistente, inclusive na agenda.
  const inicioPassado = Math.floor((Date.now() - 2 * 3600000) / 3600000) * 3600000;
  const partes = Object.fromEntries(new Intl.DateTimeFormat('en-CA', { timeZone: 'America/Sao_Paulo', year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', hourCycle: 'h23' }).formatToParts(new Date(inicioPassado)).map(x => [x.type, x.value]));
  const diaPassado = `${partes.year}-${partes.month}-${partes.day}`, horaPassada = Number(partes.hour);
  const agendaFutura = condo.collection('agendas').doc(data), agendaPassada = condo.collection('agendas').doc(diaPassado);
  const batch = condo.firestore.batch();
  const { FieldValue, FieldPath } = requireFunctions('firebase-admin/firestore');
  batch.update(agendaFutura, new FieldPath('slots', 'lav5_1500'), FieldValue.delete());
  batch.set(agendaPassada, { data: diaPassado, slots: { [`lav5_${partes.hour}00`]: { reservaId: falta.reservaId, aptoId: '410', status: 'agendada' } } }, { merge: true });
  batch.update(condo.collection('reservas').doc(falta.reservaId), { data: diaPassado, hora: horaPassada, slots: [`${partes.hour}00`], inicio: Timestamp.fromMillis(inicioPassado), fim: Timestamp.fromMillis(inicioPassado + 3600000) });
  await batch.commit();
  await condo.collection('reservas').doc(confirmada.reservaId).update({ terminoCiclo: passado });
  await condo.collection('maquinas').doc('lav4').update({ 'estadoAtual.terminoCiclo': passado });
  const processadas = resultado(await call('processarCiclosLocal', {}, null), 'Processamento de ciclos');
  exigir(processadas.processadas >= 2, 'O processador não tratou as duas fixtures.');
  const [faltaApos, prontaApos, maquinaApos, agendaApos] = await Promise.all([
    condo.collection('reservas').doc(falta.reservaId).get(), condo.collection('reservas').doc(confirmada.reservaId).get(),
    condo.collection('maquinas').doc('lav4').get(), agendaPassada.get(),
  ]);
  exigir(faltaApos.data()?.status === 'nao_compareceu' && !agendaApos.data()?.slots?.[`lav5_${partes.hour}00`], 'Não comparecimento não liberou o slot.');
  exigir(prontaApos.data()?.roupaPronta === true && maquinaApos.data()?.estadoAtual?.situacao === 'aguardando_retirada' && maquinaApos.data()?.estadoAtual?.reservaId === confirmada.reservaId, 'Ciclo expirado não sinalizou roupa pronta.');
  resultado(await call('processarCiclosLocal', {}, null), 'Repetição do processamento de ciclos');
  const prontaRepetida = await condo.collection('reservas').doc(confirmada.reservaId).get();
  exigir(prontaApos.updateTime?.isEqual(prontaRepetida.updateTime), 'Processamento repetido regravou a reserva de roupa pronta.');
  resultado(await call('finalizarUso', { reservaId: confirmada.reservaId, chaveIdempotencia: key() }, maria), 'Retirada após roupa pronta');
  const maquinaLivre = await condo.collection('maquinas').doc('lav4').get();
  exigir(maquinaLivre.data()?.estadoAtual?.situacao === 'livre', 'Retirada não liberou a máquina.');
  console.log('OK: não comparecimento e roupa pronta processados no relógio do servidor.');
}
main().catch((error) => { console.error(`FALHOU: ${error.message}`); process.exitCode = 1; })
  .finally(async () => { if (dbLocal) await dbLocal.terminate(); });
