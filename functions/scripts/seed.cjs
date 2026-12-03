// Requer FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 e GCLOUD_PROJECT=demo-lavanderon.
// Cria somente documentos ausentes; nunca substitui dados locais existentes.
const projectId = process.env.GCLOUD_PROJECT;
const host = process.env.FIRESTORE_EMULATOR_HOST;
const authHost = process.env.FIREBASE_AUTH_EMULATOR_HOST;
if (projectId !== 'demo-lavanderon' || !['127.0.0.1:8080', 'localhost:8080'].includes(host) || !['127.0.0.1:9099', 'localhost:9099'].includes(authHost)) {
  throw new Error('Seed recusado: use GCLOUD_PROJECT=demo-lavanderon FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 e FIREBASE_AUTH_EMULATOR_HOST=127.0.0.1:9099.');
}
const { initializeApp } = require('firebase-admin/app');
const { getFirestore } = require('firebase-admin/firestore');
const { getAuth } = require('firebase-admin/auth');
initializeApp({ projectId });
const db = getFirestore();
const condo = db.collection('condominios').doc('vision');
const docs = [];
const add = (ref, data) => docs.push({ ref, data });
add(condo, { nome: 'Condomínio Vision', fusoHorario: 'America/Sao_Paulo', andares: [1, 2, 3, 4, 5, 6] });
add(condo.collection('config').doc('regras'), {
  slotMin: 60, antecedenciaDias: 7, lavagensDia: 2, secagensDia: 2,
  futurasMax: 6, checkinAntesMin: 10, toleranciaMin: 15,
  prazoRetiradaMin: 10, avisoAntesMin: 5,
  bloqueioNoturnoDe: '20:00', bloqueioNoturnoAte: '08:00',
});
for (const [prefixo, tipo, cicloMin, deslocamento] of [
  ['lav', 'lavadora', 45, 0], ['sec', 'secadora', 60, 6],
]) {
  for (let i = 1; i <= 6; i++) {
    add(condo.collection('maquinas').doc(`${prefixo}${i}`), {
      nome: `${tipo === 'lavadora' ? 'Lavadora' : 'Secadora'} ${i}`,
      tipo, ordem: deslocamento + i, cicloMin, status: 'disponivel',
      estadoAtual: { situacao: 'livre' }, usoMes: 0,
    });
  }
}
const apartamentos = { '302': ['Maria', 'João'], '410': ['Carlos'], '105': ['Ana'],
  '205': ['Pedro'], '612': ['Beatriz'], '508': ['Rafael'], '101': ['Lúcia'] };
for (let andar = 1; andar <= 6; andar++) {
  for (let numero = 1; numero <= 20; numero++) {
    const id = String(andar * 100 + numero);
    add(condo.collection('apartamentos').doc(id), {
      numero: id, andar, acesso: id === '508' ? 'suspenso' : 'ativo',
    });
  }
}
for (const [id, nomes] of Object.entries(apartamentos)) {
  nomes.forEach((nome, i) => add(condo.collection('moradores').doc(`m${id}-${i + 1}`), {
    aptoId: id, nomeAcesso: nome,
    nomeNormalizado: nome.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().trim(),
    nomeExibicao: nome, ativo: true,
  }));
}
async function seed() {
  const auth = getAuth();
  const uid = 'sindico-vision';
  const email = 'sindico@vision.test';
  let admin;
  try { admin = await auth.getUser(uid); }
  catch (error) {
    if (error.code !== 'auth/user-not-found') throw error;
    try {
      const ocupante = await auth.getUserByEmail(email);
      throw new Error('Seed recusado: e-mail do síndico pertence a outro UID: ' + ocupante.uid);
    } catch (emailError) {
      if (emailError.code !== 'auth/user-not-found') throw emailError;
    }
    admin = await auth.createUser({uid, email, password:'LavanderonLocal!2026', displayName:'Síndico'});
  }
  if (admin.email !== email) throw new Error('Seed recusado: UID reservado pertence a outro e-mail.');
  const claims = admin.customClaims ?? {};
  if ((claims.role && claims.role !== 'sindico') || (claims.condoId && claims.condoId !== 'vision')) {
    throw new Error('Seed recusado: claims existentes do síndico conflitam com o bootstrap.');
  }
  if (claims.role !== 'sindico' || claims.condoId !== 'vision') {
    await auth.setCustomUserClaims(uid, {...claims, role:'sindico', condoId:'vision'});
  }
  add(condo.collection('administradores').doc(admin.uid), {nome:'Síndico', nomeExibicao:'Síndico', ativo:true});
  await db.runTransaction(async (transaction) => {
    const snapshots = await transaction.getAll(...docs.map(({ ref }) => ref));
    snapshots.forEach((snapshot, i) => {
      if (!snapshot.exists) transaction.create(docs[i].ref, docs[i].data);
    });
  });
  console.log('Seed Vision aplicado aos emuladores Firestore e Auth; dados existentes preservados.');
}
seed().catch((error) => { console.error(error); process.exitCode = 1; });
