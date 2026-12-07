// Confere as regras do Firestore da plataforma multicondomínio (Fase 0.9).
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

function token(uid, provedor = 'anonymous') {
  const b64 = (o) => Buffer.from(JSON.stringify(o)).toString('base64url');
  const agora = Math.floor(Date.now() / 1000);
  return `${b64({ alg: 'none', typ: 'JWT' })}.${b64({
    iss: `https://securetoken.google.com/${projeto}`,
    aud: projeto, sub: uid, user_id: uid, auth_time: agora, iat: agora, exp: agora + 3600,
    firebase: { sign_in_provider: provedor, identities: {} },
  })}.`;
}

function valor(v) {
  if (v === null) return { nullValue: null };
  if (typeof v === 'boolean') return { booleanValue: v };
  if (Number.isInteger(v)) return { integerValue: String(v) };
  if (typeof v === 'number') return { doubleValue: v };
  if (typeof v === 'string') return { stringValue: v };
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
function criar(caminho, dados, { agoraEm } = {}) {
  return {
    update: { name: `${raiz}/${caminho}`, fields: campos(dados) },
    currentDocument: { exists: false },
    ...(agoraEm ? { updateTransforms: [{ fieldPath: agoraEm, setToServerValue: 'REQUEST_TIME' }] } : {}),
  };
}
function atualizar(caminho, dados) {
  return {
    update: { name: `${raiz}/${caminho}`, fields: campos(dados) },
    updateMask: { fieldPaths: Object.keys(dados) },
    currentDocument: { exists: true },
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

const sindico = ['agenda.ver', 'reservas.gerenciar', 'maquinas.operar', 'ocorrencias.resolver',
  'conduta.avisar', 'apartamentos.suspender', 'moradores.gerenciar', 'comunicados.publicar',
  'lavanderia.abrirFechar', 'regras.editar', 'estatisticas.ver'];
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
    criar('nuvem/b', { epoca: 'eb', ancora: 1, seq: 1, fusoMinutos: -180 }),
    acao('b', 'eb', 1, 'inicializar', 'dono'),
  ]);
  if (r.status !== 200) throw new Error(`Cenário não montado: ${JSON.stringify(r.json)}`);
}

async function main() {
  await montar();
  let seqA = 0;
  const proxima = (quem, tipo, { autor = quem, epoca = 'ea', pular = 0 } = {}) => {
    const n = seqA + 1 + pular;
    return commit(quem, [atualizar('nuvem/a', { seq: n }), acao('a', epoca, n, tipo, autor)]);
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
  await nega('síndica troca a chave de A (Fase 0: só o dono)', gravar('sind', 'condominios/a/privado/acesso', { chave: 'nova' }));

  console.log('\nEquipe e plataforma');
  await nega('síndica se dá permissão nova', gravar('sind', 'condominios/a/membros/zel', { ativo: true, papel: 'sindico', nome: 'Zé', permissoes: sindico }));
  await nega('zelador cria membro', gravar('zel', 'condominios/a/membros/novo', { ativo: true, papel: 'sindico', nome: 'X', permissoes: sindico }));
  await permite('dono cadastra membro', gravar('dono', 'condominios/a/membros/novo', { ativo: true, papel: 'conselho', nome: 'Conselho', permissoes: ['agenda.ver'] }));
  await permite('membro lê o próprio cadastro', ler('zel', 'condominios/a/membros/zel'));
  await nega('aparelho lê os admins da plataforma', ler('cel1', 'plataforma/geral/admins/dono'));
  await permite('cada um lê o próprio cadastro de admin', ler('dono', 'plataforma/geral/admins/dono'));
  await permite('logado lê plataforma/geral', ler('cel1', 'plataforma/geral'));
  await nega('aparelho se faz admin', gravar('cel1', 'plataforma/geral/admins/cel1', { papel: 'dono', ativo: true }));
  await nega('sem login lê plataforma/geral', ler(null, 'plataforma/geral'));

  console.log('\nFotos da fila');
  const foto = (quem, n) => gravar(quem, `nuvem/a/epocas/ea/fotos/${id9(n)}`, { seq: n, hash: 'x', partes: 1 });
  await nega('aparelho grava foto', foto('cel1', 5));
  await permite('síndica grava foto', foto('sind', 5));
  await nega('síndica altera foto já gravada', foto('sind', 5));
  await permite('aparelho lê fotos', listar('cel1', 'nuvem/a/epocas/ea/fotos'));
  await permite('síndica grava parte da foto', gravar('sind', `nuvem/a/epocas/ea/fotos/${id9(6)}/partes/1`, { dados: 'x' }));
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
