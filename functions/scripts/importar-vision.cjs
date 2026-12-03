const { parseArgs } = require('node:util');
const { readFileSync } = require('node:fs');
const { randomBytes, scryptSync, timingSafeEqual, createHash } = require('node:crypto');

const opcoes = {
  arquivo: { type: 'string' },
  projeto: { type: 'string' },
  ambiente: { type: 'string' },
  aplicar: { type: 'boolean' },
  'confirmar-projeto': { type: 'string' },
};
const aptoValido = /^[1-6](?:0[1-9]|1[0-9]|20)$/;
const idProjetoValido = /^[a-z][a-z0-9-]{4,28}[a-z0-9]$/;
const normalizar = s => s.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().trim().replace(/\s+/g, ' ');
const regrasPadrao = {
  slotMin: 60, antecedenciaDias: 7, lavagensDia: 2, secagensDia: 2, futurasMax: 6,
  checkinAntesMin: 10, toleranciaMin: 15, prazoRetiradaMin: 10, avisoAntesMin: 5,
  bloqueioNoturnoDe: '20:00', bloqueioNoturnoAte: '08:00', realocacaoAutomatica: true,
};
const faixaRegras = {
  slotMin: [60, 60],
  antecedenciaDias: [1, 14],
  lavagensDia: [1, 24],
  secagensDia: [1, 24],
  futurasMax: [1, 48],
  checkinAntesMin: [0, 59],
  toleranciaMin: [1, 59],
  prazoRetiradaMin: [1, 120],
  avisoAntesMin: [0, 60],
};

function exigir(condicao, mensagem) {
  if (!condicao) throw new Error(mensagem);
}

function texto(v, max) {
  return typeof v === 'string' && v.trim().length > 0 && v.trim().length <= max;
}

function unico(conjunto, v, mensagem) {
  exigir(!conjunto.has(v), mensagem);
  conjunto.add(v);
}

function dadosValidos(dados, ambiente) {
  exigir(dados && typeof dados === 'object' && !Array.isArray(dados), 'O arquivo de importação deve conter um objeto JSON.');
  const { apartamentos, maquinas, administradores, regras = {} } = dados;
  exigir(Array.isArray(maquinas) && maquinas.length > 0, 'Inclua as máquinas na planilha de carga.');
  exigir(Array.isArray(apartamentos) && apartamentos.length > 0, 'Inclua os apartamentos na planilha de carga.');
  exigir(Array.isArray(administradores) && administradores.length > 0, 'Inclua um administrador com conta Firebase.');
  const idsMaquinas = new Set(), ordens = new Set(), idsAptos = new Set(), emails = new Set();
  const maquinasValidadas = maquinas.map((m, i) => {
    const numero = i + 1;
    exigir(m && typeof m.id === 'string' && /^[a-z0-9-]{1,32}$/.test(m.id)
      && texto(m.nome, 80) && ['lavadora', 'secadora'].includes(m.tipo)
      && Number.isInteger(m.cicloMin) && m.cicloMin >= 1 && m.cicloMin <= 240,
    'Máquina ' + numero + ': informe ID, nome, tipo e ciclo em minutos.');
    const ordem = m.ordem ?? numero;
    exigir(Number.isInteger(ordem) && ordem > 0, 'Ordem inválida na máquina ' + numero + '.');
    unico(idsMaquinas, m.id, 'ID repetido na lista de máquinas.');
    unico(ordens, ordem, 'Ordem repetida na lista de máquinas.');
    return { id: m.id, nome: m.nome.trim(), tipo: m.tipo, cicloMin: m.cicloMin, ordem };
  });
  const aptosValidados = apartamentos.map((a, i) => {
    const numero = i + 1;
    exigir(a && typeof a.numero === 'string' && aptoValido.test(a.numero)
      && ['ativo', 'suspenso'].includes(a.acesso),
    'Apartamento na posição ' + numero + ': confira o número e a situação de acesso.');
    unico(idsAptos, a.numero, 'Número de apartamento repetido.');
    const existente = a.existente ?? true, piloto = a.piloto ?? false;
    exigir(typeof existente === 'boolean' && typeof piloto === 'boolean' && (!piloto || existente),
      'A participação no piloto deve indicar um apartamento existente.');
    if (a.codigo != null) {
      exigir(typeof a.codigo === 'string' && /^\d{6}$/.test(a.codigo), 'O código deve ter exatamente seis dígitos.');
    }
    if (existente && (piloto || ambiente === 'producao')) {
      exigir(typeof a.codigo === 'string' && /^\d{6}$/.test(a.codigo), 'Informe um código de seis dígitos para cada apartamento com acesso.');
    }
    const moradores = a.moradores ?? [];
    exigir(Array.isArray(moradores), 'A lista de moradores deve ser um array JSON.');
    const acessos = new Set();
    return { numero: a.numero, acesso: a.acesso, existente, piloto, codigo: a.codigo,
      moradores: moradores.map(m => {
        exigir(m && texto(m.nomeAcesso, 100) && (m.nomeExibicao == null || texto(m.nomeExibicao, 100))
          && (m.ativo == null || typeof m.ativo === 'boolean'), 'Confira os campos do cadastro de moradores.');
        const nomeNormalizado = normalizar(m.nomeAcesso);
        unico(acessos, nomeNormalizado, 'O nome de acesso deve ser único por apartamento.');
        return { nomeAcesso: m.nomeAcesso.trim(), nomeNormalizado, nomeExibicao: (m.nomeExibicao ?? m.nomeAcesso).trim(),
          ativo: m.ativo ?? true };
      }) };
  });
  exigir(ambiente !== 'piloto' || aptosValidados.some(a => a.piloto), 'Marque pelo menos um apartamento para o ambiente piloto.');
  const adminsValidados = administradores.map(a => {
    exigir(a && typeof a.email === 'string' && /^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(a.email.trim()) && texto(a.nome, 100),
      'Confira o nome e o e-mail dos administradores.');
    const email = a.email.trim().toLowerCase();
    unico(emails, email, 'E-mail de administrador repetido.');
    return { email, nome: a.nome.trim() };
  });
  exigir(regras && typeof regras === 'object' && !Array.isArray(regras), 'As regras devem ser um objeto JSON.');
  for (const [chave, valor] of Object.entries(regras)) {
    const faixa = faixaRegras[chave];
    if (faixa) {
      exigir(Number.isInteger(valor) && valor >= faixa[0] && valor <= faixa[1], 'Valor fora do intervalo para a regra ' + chave + '.');
    } else if (chave === 'realocacaoAutomatica') {
      exigir(typeof valor === 'boolean', 'Realocação automática deve ser true ou false.');
    } else if (['bloqueioNoturnoDe', 'bloqueioNoturnoAte'].includes(chave)) {
      exigir(typeof valor === 'string' && /^(?:[01]\d|2[0-3]):00$/.test(valor), 'Informe horários cheios no bloqueio noturno.');
    } else {
      throw new Error('Regra desconhecida: ' + chave);
    }
  }
  return { apartamentos: aptosValidados, maquinas: maquinasValidadas, administradores: adminsValidados, regras };
}

function hashDoCodigo(codigo, anterior) {
  if (typeof anterior === 'string' && /^scrypt\$[0-9a-f]{32}\$[0-9a-f]{128}$/.test(anterior)) {
    const [, sal, derivacao] = anterior.split('$');
    const atualizado = scryptSync(codigo, Buffer.from(sal, 'hex'), 64);
    if (timingSafeEqual(atualizado, Buffer.from(derivacao, 'hex'))) return anterior;
  }
  const sal = randomBytes(16);
  return ['scrypt', sal.toString('hex'), scryptSync(codigo, sal, 64).toString('hex')].join('$');
}

async function importar(dados, projeto, ambiente) {
  const { applicationDefault, initializeApp } = require('firebase-admin/app');
  const { FieldValue, getFirestore } = require('firebase-admin/firestore');
  const { getAuth } = require('firebase-admin/auth');
  const app = initializeApp({ credential: applicationDefault(), projectId: projeto });
  const auth = getAuth(app);
  const admins = [];
  for (const cadastro of dados.administradores) {
    const conta = await auth.getUserByEmail(cadastro.email);
    const claims = conta.customClaims ?? {};
    exigir(!conta.disabled && (!claims.role || claims.role === 'sindico')
      && (!claims.condoId || claims.condoId === 'vision'), 'Uma conta de administrador está desativada ou vinculada a outro perfil.');
    admins.push({ conta, claims, nome: cadastro.nome });
  }
  const db = getFirestore(app);
  const condo = db.collection('condominios').doc('vision');
  const regrasRef = condo.collection('config').doc('regras');
  const ambienteRef = condo.collection('config').doc('ambiente');
  const maquinas = dados.maquinas.map(({ id, ...campos }) => ({ ref: condo.collection('maquinas').doc(id), campos }));
  await db.runTransaction(async tx => {
    const [regras, ...existentes] = await tx.getAll(regrasRef, ...maquinas.map(m => m.ref));
    for (const [i, doc] of existentes.entries()) {
      exigir(!doc.exists || doc.data().tipo === maquinas[i].campos.tipo, 'Uma máquina já cadastrada tem outro tipo.');
    }
    tx.set(condo, { nome: 'Condomínio Vision', fusoHorario: 'America/Sao_Paulo', andares: [1, 2, 3, 4, 5, 6] }, { merge: true });
    tx.set(regrasRef, { ...regrasPadrao, ...regras.data(), ...dados.regras }, { merge: true });
    tx.set(ambienteRef, { ambiente, projeto }, { merge: true });
    for (const [i, m] of maquinas.entries()) {
      const basico = existentes[i].exists ? {} : { status: 'disponivel', estadoAtual: { situacao: 'livre' }, usoMes: 0 };
      tx.set(m.ref, { ...m.campos, ...basico }, { merge: true });
    }
  });
  for (const apto of dados.apartamentos) {
    const ref = condo.collection('apartamentos').doc(apto.numero);
    const pessoas = condo.collection('moradores');
    await db.runTransaction(async tx => {
      const [atual, moradores] = await Promise.all([tx.get(ref), tx.get(pessoas.where('aptoId', '==', apto.numero))]);
      const hash = apto.existente && apto.codigo ? hashDoCodigo(apto.codigo, atual.data()?.pilotoCodigoHash) : FieldValue.delete();
      tx.set(ref, { numero: apto.numero, andar: Number(apto.numero[0]), acesso: apto.acesso, existente: apto.existente,
        piloto: apto.piloto, pilotoCodigoHash: hash }, { merge: true });
      for (const pessoa of apto.moradores) {
        const mesmasPessoas = moradores.docs.filter(doc =>
          normalizar(String(doc.data().nomeAcesso ?? '')) === pessoa.nomeNormalizado);
        exigir(mesmasPessoas.length <= 1, 'Resolva um nome duplicado no cadastro atual antes de importar.');
        const id = createHash('sha256').update(apto.numero + '/' + pessoa.nomeNormalizado).digest('hex').slice(0, 24);
        tx.set(mesmasPessoas[0]?.ref ?? pessoas.doc('vision-' + id), { ...pessoa, aptoId: apto.numero }, { merge: true });
      }
    });
  }
  for (const { conta, claims, nome } of admins) {
    await condo.collection('administradores').doc(conta.uid).set({ nome, nomeExibicao: nome, ativo: true }, { merge: true });
    await auth.setCustomUserClaims(conta.uid, { ...claims, role: 'sindico', condoId: 'vision' });
  }
  await db.terminate();
}

async function main() {
  const { values: args } = parseArgs({ options: opcoes });
  exigir(args.arquivo && args.projeto && ['piloto', 'producao'].includes(args.ambiente),
    'Informe --arquivo, --projeto e --ambiente (piloto ou producao).');
  exigir(idProjetoValido.test(args.projeto) && !args.projeto.startsWith('demo-') && args.projeto !== 'seu-projeto-firebase',
    'Informe o ID de um projeto Firebase fora dos emuladores.');
  const dados = dadosValidos(JSON.parse(readFileSync(args.arquivo, 'utf8').replace(/^\uFEFF/, '')), args.ambiente);
  const quantidade = dados.apartamentos.filter(a => a.piloto).length;
  console.log('Carga validada: %d máquinas, %d apartamentos (%d no piloto), %d administradores.',
    dados.maquinas.length, dados.apartamentos.length, quantidade, dados.administradores.length);
  if (!args.aplicar) return;
  exigir(args['confirmar-projeto'] === args.projeto, 'Para gravar, repita o destino em --confirmar-projeto.');
  exigir(!process.env.FUNCTIONS_EMULATOR && !process.env.FIRESTORE_EMULATOR_HOST && !process.env.FIREBASE_AUTH_EMULATOR_HOST,
    'Remova a configuração de emuladores antes da importação na nuvem.');
  const destinos = [process.env.GCLOUD_PROJECT, process.env.GOOGLE_CLOUD_PROJECT].filter(Boolean);
  exigir(destinos.every(projeto => projeto === args.projeto), 'O projeto do terminal diverge do destino informado.');
  await importar(dados, args.projeto, args.ambiente);
  console.log('Carga aplicada em %s. Nenhum código de acesso foi gravado em texto.', args.projeto);
}

main().catch(e => {
  console.error(e.code ? 'A operação foi interrompida pelo Firebase (' + e.code + ').' : e.message);
  process.exitCode = 1;
});
