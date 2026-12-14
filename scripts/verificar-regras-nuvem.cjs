// Confere as regras do Firestore da plataforma multicondomínio (Fases 0.9 e 1).
// Roda SOMENTE no emulador (projeto demo-ciclocerto, sem nada real):
//
//   npx -y firebase-tools@latest emulators:exec --only firestore \
//     --project demo-ciclocerto "node scripts/verificar-regras-nuvem.cjs"
//
// Os logins são tokens sem assinatura (o emulador aceita); "owner" pula as
// regras para montar o cenário. Requer Node.js 18+.

const projeto = process.env.GCLOUD_PROJECT || 'demo-ciclocerto';
const host = process.env.FIRESTORE_EMULATOR_HOST || '127.0.0.1:8080';
if (!projeto.startsWith('demo-')) {
  throw new Error(`Recusado: "${projeto}" não é um projeto de emulador (demo-*).`);
}
const base = `http://${host}/v1/projects/${projeto}/databases/(default)/documents`;
const raiz = `projects/${projeto}/databases/(default)/documents`;

// ---------------------------------------------------------------- Auxiliares

// quem: 'uid' (anônimo) ou { uid, email } (login com e-mail e senha).
function token(quem) {
  const { uid, email } = typeof quem === 'string' ? { uid: quem } : quem;
  const b64 = (o) => Buffer.from(JSON.stringify(o)).toString('base64url');
  const agora = Math.floor(Date.now() / 1000);
  return `${b64({ alg: 'none', typ: 'JWT' })}.${b64({
    iss: `https://securetoken.google.com/${projeto}`,
    aud: projeto, sub: uid, user_id: uid, auth_time: agora, iat: agora, exp: agora + 3600,
    ...(email ? { email, email_verified: false } : {}),
    firebase: { sign_in_provider: email ? 'password' : 'anonymous', identities: {} },
  })}.`;
}

function valor(v) {
  if (v === null) return { nullValue: null };
  if (typeof v === 'boolean') return { booleanValue: v };
  if (Number.isInteger(v)) return { integerValue: String(v) };
  if (typeof v === 'number') return { doubleValue: v };
  if (typeof v === 'string') return { stringValue: v };
  if (v instanceof Date) return { timestampValue: v.toISOString() };
  if (Array.isArray(v)) return { arrayValue: { values: v.map(valor) } };
  return { mapValue: { fields: campos(v) } };
}
function campos(o) {
  return Object.fromEntries(Object.entries(o).map(([k, v]) => [k, valor(v)]));
}

async function http(metodo, url, quem, corpo) {
  const r = await fetch(url, {
    method: metodo,
    headers: {
      'Content-Type': 'application/json',
      ...(quem ? { Authorization: `Bearer ${quem === 'owner' ? 'owner' : token(quem)}` } : {}),
    },
    body: corpo ? JSON.stringify(corpo) : undefined,
  });
  const json = await r.json().catch(() => ({}));
  return { status: r.status, json };
}

const ler = (quem, caminho) => http('GET', `${base}/${caminho}`, quem);
const listar = (quem, caminho) => http('GET', `${base}/${caminho}?pageSize=50`, quem);
const gravar = (quem, caminho, dados) =>
  http('PATCH', `${base}/${caminho}`, quem, { fields: campos(dados) });

/// Escritas atômicas (como o batch/transação do app).
function commit(quem, escritas) {
  return http('POST', `${base}:commit`, quem, { writes: escritas });
}
const agoraEm = (campos) =>
  campos.length ? { updateTransforms: campos.map((fieldPath) => ({ fieldPath, setToServerValue: 'REQUEST_TIME' })) } : {};
const lista = (x) => (x ? (Array.isArray(x) ? x : [x]) : []);
function criar(caminho, dados, { agoraEm: hora } = {}) {
  return {
    update: { name: `${raiz}/${caminho}`, fields: campos(dados) },
    currentDocument: { exists: false },
    ...agoraEm(lista(hora)),
  };
}
// Grava o documento inteiro (como o set() do app), exista ou não.
function definir(caminho, dados, { agoraEm: hora } = {}) {
  return { update: { name: `${raiz}/${caminho}`, fields: campos(dados) }, ...agoraEm(lista(hora)) };
}
function atualizar(caminho, dados, { agoraEm: hora } = {}) {
  const horas = lista(hora);
  return {
    update: { name: `${raiz}/${caminho}`, fields: campos(dados) },
    updateMask: { fieldPaths: [...Object.keys(dados), ...horas] },
    currentDocument: { exists: true },
    ...agoraEm(horas),
  };
}

const id9 = (n) => String(n).padStart(9, '0');
const acao = (c, epoca, seq, tipo, autor, extra = {}) =>
  criar(`nuvem/${c}/epocas/${epoca}/acoes/${id9(seq)}`,
    { seq, tipo, dados: {}, cliente: 'teste', autor, ...extra }, { agoraEm: 't' });

let ok = 0;
const falhas = [];
async function espera(descricao, promessa, permitido) {
  const r = await promessa;
  const passou = permitido ? r.status === 200 : r.status === 403;
  if (passou) {
    ok++;
    console.log(`  ok  ${permitido ? 'permite' : 'nega   '}  ${descricao}`);
  } else {
    falhas.push(descricao);
    const msg = r.json?.error?.message?.split('\n')[0] ?? '';
    console.log(`  XX  ${permitido ? 'devia permitir' : 'devia negar'}: ${descricao} (HTTP ${r.status}) ${msg}`);
  }
}
const permite = (d, p) => espera(d, p, true);
const nega = (d, p) => espera(d, p, false);

// ------------------------------------------------------------------ Cenário

// Pacotes iguais aos de lib/domain/models/permissoes.dart.
const sindico = ['agenda.ver', 'reservas.gerenciar', 'maquinas.operar', 'ocorrencias.resolver',
  'conduta.avisar', 'apartamentos.suspender', 'moradores.gerenciar', 'comunicados.publicar',
  'lavanderia.abrirFechar', 'regras.editar', 'estatisticas.ver', 'equipe.gerenciar',
  'tablets.gerenciar', 'dados.exportar'];
const todas = [...sindico, 'estrutura.editar'];
const zelador = ['agenda.ver', 'maquinas.operar', 'ocorrencias.resolver'];

async function montar() {
  await http('DELETE', `http://${host}/emulator/v1/projects/${projeto}/databases/(default)/documents`);
  const r = await commit('owner', [
    criar('plataforma/geral', { versaoMinima: '1.0.0' }),
    criar('plataforma/geral/admins/dono', { papel: 'dono', ativo: true, nome: 'Dono' }),
    criar('plataforma/geral/admins/suporteB', { papel: 'suporte', ativo: true, nome: 'Suporte', condominios: ['b'] }),
    criar('condominios/a', { nome: 'Residencial A' }),
    criar('condominios/b', { nome: 'Residencial B' }),
    criar('condominios/a/privado/acesso', { chave: 'chave-a' }),
    criar('condominios/b/privado/acesso', { chave: 'chave-b' }),
    criar('condominios/a/membros/sind', { ativo: true, papel: 'sindico', nome: 'Síndica', permissoes: sindico }),
    criar('condominios/a/membros/zel', { ativo: true, papel: 'zelador', nome: 'Zé', permissoes: zelador }),
    criar('condominios/a/membros/ex', { ativo: false, papel: 'sindico', nome: 'Ex', permissoes: sindico }),
    criar('condominios/a/membros/chefe', { ativo: true, papel: 'sindico', nome: 'Chefe', permissoes: todas }),
    criar('condominios/a/convites/cancelado-xxxxxxxxxxxxxxxx', { email: 'novo@ex.com', nome: 'Novo', papel: 'zelador',
      permissoes: zelador, criadoEm: new Date(), criadoPor: 'Dono', criadoPorUid: 'dono', cancelado: true, condominio: 'A' }),
    criar('condominios/a/convites/vencido-xxxxxxxxxxxxxxxxx', { email: 'novo@ex.com', nome: 'Novo', papel: 'zelador',
      permissoes: zelador, criadoEm: new Date(Date.now() - 8 * 86400000), criadoPor: 'Dono', criadoPorUid: 'dono',
      cancelado: false, condominio: 'A' }),
    criar('nuvem/b', { epoca: 'eb', ancora: 1, seq: 1, fusoMinutos: -180 }),
    acao('b', 'eb', 1, 'inicializar', 'dono'),
  ]);
  if (r.status !== 200) throw new Error(`Cenário não montado: ${JSON.stringify(r.json)}`);
}

async function main() {
  await montar();
  let seqA = 0;
  const proxima = (quem, tipo, { autor = quem, epoca = 'ea', pular = 0, extra = {} } = {}) => {
    const n = seqA + 1 + pular;
    return commit(quem, [atualizar('nuvem/a', { seq: n }), acao('a', epoca, n, tipo, autor, extra)]);
  };

  console.log('\nCriar o condomínio A');
  await nega('síndico cria nuvem/a', commit('sind', [
    criar('nuvem/a', { epoca: 'ea', ancora: 1, seq: 1, fusoMinutos: -180 }),
    acao('a', 'ea', 1, 'inicializar', 'sind')]));
  await nega('dono cria nuvem/a sem a ação nº 1', commit('dono', [
    criar('nuvem/a', { epoca: 'ea', ancora: 1, seq: 1, fusoMinutos: -180 })]));
  await permite('dono cria nuvem/a + ação nº 1 (inicializar)', commit('dono', [
    criar('nuvem/a', { epoca: 'ea', ancora: 1, seq: 1, fusoMinutos: -180 }),
    acao('a', 'ea', 1, 'inicializar', 'dono')]));
  seqA = 1;

  console.log('\nAparelho (morador/tablet) entra com a chave');
  await nega('aparelho sem sessão lê nuvem/a', ler('cel1', 'nuvem/a'));
  await nega('sessão com chave errada', gravar('cel1', 'condominios/a/sessoes/cel1', { tipo: 'aparelho', chave: 'chute' }));
  await nega('sessão em nome de outro aparelho', gravar('cel1', 'condominios/a/sessoes/cel2', { tipo: 'aparelho', chave: 'chave-a' }));
  await permite('sessão com a chave certa', gravar('cel1', 'condominios/a/sessoes/cel1', { tipo: 'aparelho', chave: 'chave-a' }));
  await permite('aparelho lê nuvem/a', ler('cel1', 'nuvem/a'));
  await permite('aparelho lê a fila de A', listar('cel1', 'nuvem/a/epocas/ea/acoes'));
  await permite('aparelho lê o cadastro de A', ler('cel1', 'condominios/a'));

  console.log('\nIsolamento: um aparelho de A não vê B');
  await nega('aparelho de A lê nuvem/b', ler('cel1', 'nuvem/b'));
  await nega('aparelho de A lê a fila de B', listar('cel1', 'nuvem/b/epocas/eb/acoes'));
  await nega('aparelho de A lê o cadastro de B', ler('cel1', 'condominios/b'));
  await nega('aparelho de A grava na fila de B', commit('cel1', [
    atualizar('nuvem/b', { seq: 2 }), acao('b', 'eb', 2, 'reservar', 'cel1')]));
  await nega('aparelho lê a chave de A', ler('cel1', 'condominios/a/privado/acesso'));
  await nega('aparelho lê a equipe de A', listar('cel1', 'condominios/a/membros'));

  console.log('\nAções de morador');
  await permite('aparelho reserva (ação nº 2)', proxima('cel1', 'reservar')); seqA = 2;
  await nega('aparelho assina como outra pessoa', proxima('cel1', 'reservar', { autor: 'sind' }));
  await nega('aparelho pula um número da fila', proxima('cel1', 'reservar', { pular: 1 }));
  await nega('aparelho grava fora da época atual', proxima('cel1', 'reservar', { epoca: 'velha' }));
  await nega('aparelho mexe só no contador', commit('cel1', [atualizar('nuvem/a', { seq: 3 })]));
  await nega('aparelho troca o fuso', commit('cel1', [atualizar('nuvem/a', { seq: 3, fusoMinutos: 0 }), acao('a', 'ea', 3, 'reservar', 'cel1')]));
  await nega('aparelho manda "inicializar" no meio da fila', proxima('cel1', 'inicializar'));

  console.log('\nPermissões da equipe');
  await nega('aparelho muda as regras (atualizarConfig)', proxima('cel1', 'atualizarConfig'));
  await nega('aparelho cadastra morador', proxima('cel1', 'cadastrarMorador'));
  await nega('zelador muda as regras (atualizarConfig)', proxima('zel', 'atualizarConfig'));
  await nega('zelador publica comunicado', proxima('zel', 'publicarNoticia'));
  await permite('zelador bloqueia máquina', proxima('zel', 'bloquearMaquina')); seqA = 3;
  await permite('síndica muda as regras', proxima('sind', 'atualizarConfig')); seqA = 4;
  await permite('síndica cadastra morador', proxima('sind', 'cadastrarMorador')); seqA = 5;
  await nega('síndica desligada (ativo=false) muda as regras', proxima('ex', 'atualizarConfig'));
  await permite('dono da plataforma muda as regras', proxima('dono', 'atualizarConfig')); seqA = 6;
  await nega('suporte de B mexe em A', proxima('suporteB', 'atualizarConfig'));
  await permite('suporte de B lê B', ler('suporteB', 'nuvem/b'));
  await nega('síndica de A lê nuvem/b', ler('sind', 'nuvem/b'));
  await permite('síndica lê a chave de A (para divulgar)', ler('sind', 'condominios/a/privado/acesso'));
  await nega('síndica troca a chave de A (só a plataforma)', gravar('sind', 'condominios/a/privado/acesso', { chave: 'nova' }));
  await permite('suporte de B troca a chave de B', gravar('suporteB', 'condominios/b/privado/acesso', { chave: 'chave-b2' }));
  await nega('suporte de B troca a chave de A', gravar('suporteB', 'condominios/a/privado/acesso', { chave: 'nova' }));

  console.log('\nEquipe pelo síndico (equipe.gerenciar)');
  const mudar = (quem, uid, dados) => commit(quem, [atualizar(`condominios/a/membros/${uid}`,
    { ...dados, atualizadoPor: typeof quem === 'string' ? quem : quem.uid }, { agoraEm: 'atualizadoEm' })]);
  await permite('síndica muda as permissões do zelador (dentro das dela)', mudar('sind', 'zel', { permissoes: [...zelador, 'reservas.gerenciar'] }));
  await nega('síndica dá ao zelador o que ela não tem', mudar('sind', 'zel', { permissoes: [...zelador, 'estrutura.editar'] }));
  await nega('síndica muda as próprias permissões', mudar('sind', 'sind', { permissoes: todas }));
  await nega('síndica mexe em quem tem mais do que ela', mudar('sind', 'chefe', { ativo: false }));
  await nega('síndica troca o nome de alguém', mudar('sind', 'zel', { nome: 'Outro' }));
  await nega('zelador desliga a síndica', mudar('zel', 'sind', { ativo: false }));
  await nega('síndica cadastra membro direto (sem convite)', gravar('sind', 'condominios/a/membros/novo', { ativo: true, papel: 'zelador', nome: 'X', permissoes: zelador }));
  await permite('dono cadastra membro', gravar('dono', 'condominios/a/membros/novo', { ativo: true, papel: 'conselho', nome: 'Conselho', permissoes: ['agenda.ver'] }));
  await permite('membro lê o próprio cadastro', ler('zel', 'condominios/a/membros/zel'));

  console.log('\nConvites');
  const T = 'convitezeladoraxxxxxxxx1';
  const convite = (quem, token, extra = {}) => commit(quem, [criar(`condominios/a/convites/${token}`, {
    email: 'nova@ex.com', nome: 'Nova', papel: 'zelador', permissoes: zelador,
    criadoPor: 'Síndica', criadoPorUid: typeof quem === 'string' ? quem : quem.uid, cancelado: false,
    condominio: 'Residencial A', ...extra }, { agoraEm: 'criadoEm' })]);
  await nega('zelador convida', convite('zel', 'convitezeladorxxxxxxxxxx'));
  await nega('síndica convida dando o que não tem', convite('sind', 'convitedemaisxxxxxxxxxxx', { permissoes: todas }));
  await nega('convite com token curto', convite('sind', 'curto'));
  await nega('convite com e-mail em maiúsculas', convite('sind', 'convitemaiusculasxxxxxxx', { email: 'Nova@ex.com' }));
  await nega('convite assinado por outra pessoa', convite('sind', 'conviteoutroxxxxxxxxxxxx', { criadoPorUid: 'dono' }));
  await permite('síndica convida a zeladora', convite('sind', T));
  await nega('aparelho lista os convites', listar('cel1', 'condominios/a/convites'));
  await permite('síndica lista os convites', listar('sind', 'condominios/a/convites'));
  await permite('quem tem o link lê o convite (anônimo)', ler('anon1', `condominios/a/convites/${T}`));
  await nega('sem login lê o convite', ler(null, `condominios/a/convites/${T}`));

  const nova = { uid: 'novaUid', email: 'nova@ex.com' };
  const uidDe = (q) => (typeof q === 'string' ? q : q.uid);
  const aceitar = (quem, token, { membro = {}, marcar = true, auditoria = true, uid = uidDe(quem) } = {}) => commit(quem, [
    definir(`condominios/a/membros/${uid}`, { nome: 'Nova', email: 'nova@ex.com', papel: 'zelador', permissoes: zelador,
      ativo: true, convite: token, ...membro }, { agoraEm: 'desde' }),
    ...(marcar ? [atualizar(`condominios/a/convites/${token}`, { usadoPor: uidDe(quem) }, { agoraEm: 'usadoEm' })] : []),
    ...(auditoria ? [criar(`plataforma/geral/auditoria/ac-${token}`, { autor: 'Nova', autorUid: uidDe(quem),
      acao: 'equipe.aceitar', detalhe: 'Nova aceitou o convite', condoId: 'a' }, { agoraEm: 'quando' })] : []),
  ]);
  await nega('outro e-mail aceita o convite', aceitar({ uid: 'intruso', email: 'intruso@ex.com' }, T));
  await nega('aceita sem login de e-mail (anônimo)', aceitar('anon1', T, { uid: 'anon1' }));
  await nega('aceita com permissões a mais', aceitar(nova, T, { membro: { permissoes: sindico } }));
  await nega('aceita como síndico', aceitar(nova, T, { membro: { papel: 'sindico' } }));
  await nega('aceita sem marcar o convite como usado', aceitar(nova, T, { marcar: false }));
  await nega('aceita criando o cadastro de outra pessoa', aceitar(nova, T, { uid: 'outro' }));
  await nega('aceita convite cancelado', aceitar({ uid: 'n2', email: 'novo@ex.com' }, 'cancelado-xxxxxxxxxxxxxxxx'));
  await nega('aceita convite vencido', aceitar({ uid: 'n2', email: 'novo@ex.com' }, 'vencido-xxxxxxxxxxxxxxxxx'));
  await permite('a convidada aceita (cadastro + convite + registro)', aceitar(nova, T));
  await nega('o mesmo convite não vale de novo', aceitar(nova, T, { auditoria: false }));
  await permite('a nova zeladora bloqueia máquina', proxima(nova, 'bloquearMaquina', { autor: nova.uid })); seqA = 7;
  await nega('a nova zeladora muda as regras', proxima(nova, 'atualizarConfig', { autor: nova.uid }));
  const T2 = 'convitecancelarxxxxxxxxx';
  await permite('síndica convida de novo', convite('sind', T2));
  await nega('zelador cancela convite', commit('zel', [atualizar(`condominios/a/convites/${T2}`, { cancelado: true })]));
  await nega('síndica "cancela" mudando outro campo', commit('sind', [atualizar(`condominios/a/convites/${T2}`, { cancelado: true, papel: 'sindico' })]));
  await permite('síndica cancela o convite', commit('sind', [atualizar(`condominios/a/convites/${T2}`, { cancelado: true })]));

  console.log('\nPlataforma');
  await nega('aparelho lê os admins da plataforma', ler('cel1', 'plataforma/geral/admins/dono'));
  await permite('cada um lê o próprio cadastro de admin', ler('dono', 'plataforma/geral/admins/dono'));
  await permite('logado lê plataforma/geral', ler('cel1', 'plataforma/geral'));
  await nega('aparelho se faz admin', gravar('cel1', 'plataforma/geral/admins/cel1', { papel: 'dono', ativo: true }));
  await nega('sem login lê plataforma/geral', ler(null, 'plataforma/geral'));
  await permite('dono lista todos os condomínios', listar('dono', 'condominios'));
  await nega('suporte com lista de condomínios lista todos', listar('suporteB', 'condominios'));
  await permite('suporte de B lê o cadastro de B', ler('suporteB', 'condominios/b'));
  await nega('síndica lista os condomínios', listar('sind', 'condominios'));
  await permite('suporte de B lê a equipe de B', listar('suporteB', 'condominios/b/membros'));
  await permite('suporte de B convida em B', commit('suporteB', [criar('condominios/b/convites/convitedesuportexxxxxxx', {
    email: 'sb@ex.com', nome: 'Síndico B', papel: 'sindico', permissoes: sindico, criadoPor: 'Suporte',
    criadoPorUid: 'suporteB', cancelado: false, condominio: 'Residencial B' }, { agoraEm: 'criadoEm' })]));
  await nega('suporte de B convida em A', commit('suporteB', [criar('condominios/a/convites/convitedesuportexxxxxxx', {
    email: 'sb@ex.com', nome: 'X', papel: 'sindico', permissoes: sindico, criadoPor: 'Suporte',
    criadoPorUid: 'suporteB', cancelado: false, condominio: 'A' }, { agoraEm: 'criadoEm' })]));
  await nega('suporte desliga um condomínio (só o dono)', commit('suporteB', [atualizar('condominios/b', { ativo: false })]));
  await permite('suporte muda o nome do condomínio', commit('suporteB', [atualizar('condominios/b', { nome: 'Residencial Bê' })]));

  console.log('\nAuditoria, tarefas e modelos');
  const registro = (quem, id, condoId) => commit(quem, [criar(`plataforma/geral/auditoria/${id}`, {
    autor: 'X', autorUid: typeof quem === 'string' ? quem : quem.uid, acao: 'teste', detalhe: 'teste',
    ...(condoId ? { condoId } : {}) }, { agoraEm: 'quando' })]);
  await permite('dono registra na auditoria', registro('dono', 'r1'));
  await permite('síndica registra algo do condomínio dela', registro('sind', 'r2', 'a'));
  await nega('síndica registra algo de outro condomínio', registro('sind', 'r3', 'b'));
  await nega('aparelho registra na auditoria', registro('cel1', 'r4', 'a'));
  await nega('registro assinado por outro', commit('sind', [criar('plataforma/geral/auditoria/r5', {
    autor: 'X', autorUid: 'dono', acao: 'x', detalhe: 'x', condoId: 'a' }, { agoraEm: 'quando' })]));
  await nega('dono altera um registro', gravar('dono', 'plataforma/geral/auditoria/r1', { autor: 'outro' }));
  await nega('síndica lê a auditoria', listar('sind', 'plataforma/geral/auditoria'));
  await permite('suporte lê a auditoria', listar('suporteB', 'plataforma/geral/auditoria'));
  await permite('dono grava tarefa em massa', gravar('dono', 'plataforma/geral/tarefas/t1', { andamento: 'concluida' }));
  await nega('suporte grava tarefa em massa', gravar('suporteB', 'plataforma/geral/tarefas/t2', { andamento: 'concluida' }));
  await nega('síndica lê os modelos', listar('sind', 'plataforma/geral/modelos'));

  console.log('\nAções novas (versão 1.1)');
  // [ação, quem pode, quem não pode]. "chefe" tem estrutura.editar; a síndica
  // comum não. Todas são negadas a um aparelho de morador.
  for (const [tipo, quemPode, quemNao] of [
    ['responderSugestao', 'sind', 'zel'],
    ['programarFechamento', 'sind', 'zel'],
    ['cancelarFechamento', 'sind', 'zel'],
    ['darBaixaRoupa', 'zel', 'ex'],
    ['adicionarMaquina', 'chefe', 'sind'],
    ['renomearMaquina', 'chefe', 'sind'],
    ['desativarMaquina', 'chefe', 'sind'],
    ['reativarMaquina', 'chefe', 'sind'],
  ]) {
    await nega(`aparelho: ${tipo}`, proxima('cel1', tipo));
    await nega(`${quemNao}: ${tipo}`, proxima(quemNao, tipo));
    await permite(`${quemPode}: ${tipo}`, proxima(quemPode, tipo)); seqA++;
  }
  await permite('dono da plataforma cadastra máquina', proxima('dono', 'adicionarMaquina')); seqA++;
  for (const tipo of ['marcarAvisosLidos', 'marcarNoticiaLida', 'responderAvisoConduta', 'votarSugestao']) {
    await permite(`aparelho: ${tipo}`, proxima('cel1', tipo)); seqA++;
  }
  await nega('aparelho sem sessão marca avisos', proxima('celB', 'marcarAvisosLidos'));
  await nega('aparelho manda ação que não existe', proxima('cel1', 'acaoInventada'));
  await nega('equipe manda ação que não existe', proxima('chefe', 'acaoInventada'));

  console.log('\nTentativas de abuso');
  const reserva = { quem: 'm302-1', inicio: 1, tipo: 'lavadora', maquinaId: null, origem: 'app', duracaoMin: 45, programa: 'Normal' };
  const com = (dados, extra = {}) => proxima('cel1', 'reservar', { extra: { dados: { ...reserva, ...dados }, ...extra } });
  await permite('aparelho: reserva completa', com({})); seqA++;
  await permite('tablet: reserva completa', com({ origem: 'tablet' })); seqA++;
  await permite('app 1.1: a versão das regras vai nos dados', com({ regras: 3 })); seqA++;
  await permite('app 1.0: comunicado lido sem dizer quem leu', proxima('cel1', 'marcarNoticiaLida', { extra: { dados: { id: 'n1' } } })); seqA++;
  await permite('app 1.0: resposta ao aviso sem dizer quem', proxima('cel1', 'responderAvisoConduta', { extra: { dados: { id: 'o1', texto: 'Foi sem querer.' } } })); seqA++;
  await nega('aparelho manda a versão das regras como texto', com({ regras: 'x' }));
  await nega('aparelho reserva "pelo síndico" (passaria pela suspensão)', com({ origem: 'sindico' }));
  await nega('aparelho manda campo que o app não usa', com({ lixo: 'x' }));
  await nega('aparelho manda campo extra no documento', com({}, { lixo: 'x' }));
  await nega('aparelho manda dados que não são um mapa', com({}, { dados: 'x' }));
  await nega('aparelho manda texto gigante', proxima('cel1', 'relatarProblemaLavanderia', { extra: {
    dados: { quem: 'm302-1', categoria: 'Luz', urgente: false, descricao: 'x'.repeat(20000) } } }));
  await nega('aparelho manda número no lugar de texto', proxima('cel1', 'criarSugestao', { extra: {
    dados: { quem: 'm302-1', titulo: 5, descricao: 'x', categoria: 'App' } } }));
  await nega('identificação do aparelho gigante', com({}, { cliente: 'x'.repeat(5000) }));
  await nega('número da ação como texto', commit('cel1', [atualizar('nuvem/a', { seq: seqA + 1 }),
    acao('a', 'ea', seqA + 1, 'reservar', 'cel1', { seq: String(seqA + 1) })]));
  const horaFalsa = (t) => commit('cel1', [atualizar('nuvem/a', { seq: seqA + 1 }), criar(`nuvem/a/epocas/ea/acoes/${id9(seqA + 1)}`,
    { seq: seqA + 1, tipo: 'reservar', dados: reserva, cliente: 'teste', autor: 'cel1', ...(t ? { t } : {}) })]);
  await nega('hora da ação no passado', horaFalsa(new Date(Date.now() - 3600000)));
  await nega('hora da ação no futuro', horaFalsa(new Date(Date.now() + 3600000)));
  await nega('ação sem hora', horaFalsa(null));
  const ultima = `nuvem/a/epocas/ea/acoes/${id9(seqA)}`;
  await nega('aparelho altera uma ação já gravada', gravar('cel1', ultima, { seq: seqA, tipo: 'cancelar' }));
  await nega('síndica altera uma ação já gravada', gravar('sind', ultima, { seq: seqA, tipo: 'cancelar' }));
  await nega('aparelho apaga uma ação', http('DELETE', `${base}/${ultima}`, 'cel1'));
  await nega('dono apaga uma ação', http('DELETE', `${base}/${ultima}`, 'dono'));
  await nega('aparelho apaga a fila', http('DELETE', `${base}/nuvem/a`, 'cel1'));
  await nega('aparelho volta o contador', commit('cel1', [atualizar('nuvem/a', { seq: 1 })]));
  await nega('duas ações com o mesmo número', commit('cel1', [atualizar('nuvem/a', { seq: seqA }), acao('a', 'ea', seqA, 'reservar', 'cel1')]));
  await nega('aparelho muda o cadastro do condomínio', gravar('cel1', 'condominios/a', { nome: 'Invadido' }));
  await nega('aparelho se faz da equipe', gravar('cel1', 'condominios/a/membros/cel1', { ativo: true, papel: 'sindico', nome: 'X', permissoes: todas }));
  await nega('síndica lê a sessão de um aparelho', ler('sind', 'condominios/a/sessoes/cel1'));
  await nega('zelador fecha a lavanderia', proxima('zel', 'fecharLavanderia'));

  console.log('\nFotos da fila');
  const foto = (quem, n) => gravar(quem, `nuvem/a/epocas/ea/fotos/${id9(n)}`, { seq: n, hash: 'x', partes: 1 });
  await nega('aparelho grava foto', foto('cel1', 5));
  await permite('síndica grava foto', foto('sind', 5));
  await nega('síndica altera foto já gravada', foto('sind', 5));
  // O app põe a versão das regras no id, para uma versão não travar a outra.
  const fotoV = (quem, regras) => gravar(quem, `nuvem/a/epocas/ea/fotos/${id9(5)}-r${regras}`, { seq: 5, hash: 'x', partes: 1, regras });
  await permite('síndica grava a foto da mesma ação com regras novas', fotoV('sind', 3));
  await nega('aparelho grava foto com versão das regras', fotoV('cel1', 4));
  await permite('aparelho lê fotos', listar('cel1', 'nuvem/a/epocas/ea/fotos'));
  await permite('síndica grava parte da foto', gravar('sind', `nuvem/a/epocas/ea/fotos/${id9(6)}/partes/1`, { dados: 'x' }));
  await nega('síndica grava foto de uma ação que ainda não existe', foto('sind', seqA + 100));
  await nega('foto com número diferente do nome', gravar('sind', `nuvem/a/epocas/ea/fotos/${id9(7)}`, { seq: 8, hash: 'x', partes: 1 }));
  await nega('aparelho de B... sem sessão lê fotos de A', listar('celB', 'nuvem/a/epocas/ea/fotos'));

  console.log('\nComeçar do zero (nova época)');
  await nega('síndica troca a época', commit('sind', [
    atualizar('nuvem/a', { epoca: 'ea2', seq: 1 }), acao('a', 'ea2', 1, 'inicializar', 'sind')]));
  await permite('dono troca a época', commit('dono', [
    atualizar('nuvem/a', { epoca: 'ea2', seq: 1 }), acao('a', 'ea2', 1, 'inicializar', 'dono')]));

  console.log('\nTrocar a chave desliga os aparelhos antigos');
  await permite('dono troca a chave de A', gravar('dono', 'condominios/a/privado/acesso', { chave: 'chave-a2' }));
  await nega('aparelho com a chave antiga lê nuvem/a', ler('cel1', 'nuvem/a'));
  await permite('aparelho renova a sessão com a chave nova', gravar('cel1', 'condominios/a/sessoes/cel1', { tipo: 'aparelho', chave: 'chave-a2' }));
  await permite('e volta a ler', ler('cel1', 'nuvem/a'));

  console.log(`\n${ok} conferências ok, ${falhas.length} falha(s).`);
  if (falhas.length) {
    console.log(falhas.map((f) => ` - ${f}`).join('\n'));
    process.exit(1);
  }
}

main().catch((e) => {
  console.error(e);
  process.exit(1);
});
