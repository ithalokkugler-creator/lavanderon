// Execute com seed fictícia em emuladores limpos. O teste grava operações locais.
const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');

const functions = 'http://127.0.0.1:5001/demo-lavanderon/southamerica-east1';
const auth = 'http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1';
const documentos = 'http://127.0.0.1:8080/v1/projects/demo-lavanderon/databases/(default)/documents/condominios/vision';

async function requisitar(url, token, corpo) {
  const resposta = await fetch(url, {
    method: corpo === undefined ? 'GET' : 'POST',
    headers: { 'Content-Type': 'application/json', ...(token ? { Authorization: 'Bearer ' + token } : {}) },
    ...(corpo === undefined ? {} : { body: JSON.stringify(corpo) }),
    redirect: 'error',
    signal: AbortSignal.timeout(45000),
  });
  return { status: resposta.status, dados: await resposta.json() };
}

function chamar(nome, dados, token) {
  return requisitar(functions + '/' + nome, token, { data: dados });
}

function sucesso(resposta, descricao) {
  assert.equal(resposta.status, 200, descricao + ' ' + JSON.stringify(resposta.dados.error ?? {}));
  assert.ok(resposta.dados.result, descricao + ' sem resultado');
  return resposta.dados.result;
}

function recusada(resposta, descricao) {
  assert.ok([400, 401, 403].includes(resposta.status), descricao + ' ' + JSON.stringify(resposta));
}

async function autenticar(metodo, dados) {
  const r = await requisitar(auth + '/accounts:' + metodo + '?key=demo-local', null, { ...dados, returnSecureToken: true });
  assert.equal(r.status, 200, 'Falha na autenticação fictícia');
  return r.dados;
}

async function morador(apto, nome) {
  const login = sucesso(await chamar('loginMorador', { apto, nome }), 'Login do morador');
  return (await autenticar('signInWithCustomToken', login)).idToken;
}

async function main() {
  const admin = (await autenticar('signInWithPassword', { email: 'sindico@vision.test', password: 'LavanderonLocal!2026' })).idToken;
  const [maria, carlos] = await Promise.all([morador('302', 'Maria'), morador('410', 'Carlos')]);
  const executar = async (nome, dados, token) => sucesso(await chamar(nome, dados, token), nome);
  const gerenciar = (acao, dados = {}) => executar('administrarOperacao', { acao, ...dados }, admin);
  const relatar = (token, acao, dados = {}) => executar('relatarOperacao', { acao, ...dados }, token);
  const conteudo = (token, acao, dados = {}) => executar('conteudoLocal', { acao, ...dados }, token);
  const painel = () => executar('painelOperacional', {}, admin);
  const reservar = (token, dados) => executar('criarReserva', { ...dados, chaveIdempotencia: randomUUID() }, token);
  const doc = (caminho, token) => requisitar(documentos + '/' + caminho, token);

  recusada(await chamar('painelOperacional', {}, maria), 'Morador acessou o painel');
  recusada(await chamar('painelOperacional', {}), 'Anônimo acessou o painel');
  const inicial = await painel();
  assert.equal(inicial.apartamentos.length, 120);
  assert.equal(Object.keys(inicial.estatisticas.porDia).length, 30);

  const nome = 'Teste Fase Quatro ' + randomUUID().slice(0, 8);
  const pedido = await executar('solicitarAcesso', { aptoId: '120', nome, observacao: 'Teste local' });
  await executar('solicitarAcesso', { aptoId: '120', nome });
  assert.equal((await painel()).pedidos.filter(p => p.aptoId === '120' && p.nome === nome).length, 1);
  await gerenciar('aprovarPedido', { pedidoId: pedido.pedidoId });
  const novo = await morador('120', nome);
  assert.equal((await executar('sessaoAtual', {}, novo)).aptoId, '120');
  await gerenciar('alterarAcesso', { aptoId: '120', acesso: 'suspenso' });
  assert.equal((await executar('sessaoAtual', {}, novo)).aptoAtivo, false);
  recusada(await chamar('usarAgora', { tipo: 'lavadora', duracaoMin: 1, chaveIdempotencia: randomUUID() }, novo), 'Apartamento suspenso iniciou ciclo');
  await gerenciar('alterarAcesso', { aptoId: '120', acesso: 'ativo' });
  console.log('OK: cadastros, fila de acesso e permissões da administração.');

  const sessao = await executar('sessaoAtual', {}, maria);
  const amanha = new Date(Date.parse(sessao.dataHoje + 'T12:00:00Z') + 86400000).toISOString().slice(0, 10);
  const reserva = await reservar(maria, { data: amanha, hora: 17, tipo: 'lavadora', maquinaId: 'lav6' });
  const manutencao = await gerenciar('maquina', { maquinaId: 'lav6', modo: 'manutencao', motivo: 'Inspeção fictícia' });
  assert.equal(manutencao.movidas, 1);
  const realocada = await doc('reservas/' + reserva.reservaId, maria);
  assert.notEqual(realocada.dados.fields.maquinaId.stringValue, 'lav6');
  await gerenciar('maquina', { maquinaId: 'lav6', modo: 'liberar' });
  const inicioMs = Date.parse(amanha + 'T17:00:00-03:00');
  const periodo = { inicioMs, fimMs: inicioMs + 3600000, motivo: 'Limpeza programada', publicar: true };
  const previa = await gerenciar('preverFechamento', periodo);
  assert.equal(previa.reservas, 1);
  const fechamento = await gerenciar('fechar', periodo);
  assert.equal((await doc('reservas/' + reserva.reservaId, maria)).dados.fields.status.stringValue, 'cancelada');
  const impedida = await chamar('criarReserva', {
    data: amanha, hora: 17, tipo: 'lavadora', maquinaId: 'lav6', chaveIdempotencia: randomUUID(),
  }, maria);
  recusada(impedida, 'Reserva em período fechado');
  assert.equal(impedida.dados.error.details.codigo, 'LAVANDERIA_FECHADA');
  await gerenciar('reabrir', { fechamentoId: fechamento.fechamentoId });
  await reservar(maria, { data: amanha, hora: 17, tipo: 'lavadora', maquinaId: 'lav6' });
  const avisos = (await conteudo(maria, 'listar')).avisos;
  for (const titulo of ['Reserva realocada', 'Reserva cancelada']) assert.ok(avisos.some(a => a.titulo === titulo));
  console.log('OK: manutenção realoca, fechamento cancela, reabertura aceita nova reserva.');

  const relato = await relatar(maria, 'problemaLavanderia', { categoria: 'Iluminação', urgente: true });
  assert.ok((await painel()).ocorrencias.some(o => o.id === relato.ocorrenciaId && o.urgente === true));
  assert.ok(!(await relatar(carlos, 'listar')).ocorrencias.some(o => o.id === relato.ocorrenciaId));
  await gerenciar('ocorrencia', { ocorrenciaId: relato.ocorrenciaId, status: 'resolvida', resposta: 'Lâmpada trocada.' });
  assert.equal((await relatar(maria, 'listar')).ocorrencias.find(o => o.id === relato.ocorrenciaId).resposta, 'Lâmpada trocada.');
  const problema = await relatar(maria, 'problemaMaquina', { maquinaId: 'sec6', categoria: 'Não esquenta', podeUsar: false });
  assert.equal((await doc('maquinas/sec6', maria)).dados.fields.status.stringValue, 'bloqueada');
  assert.ok((await relatar(carlos, 'consultarProblema', { maquinaId: 'sec6' })).relatos.some(x => x.id === problema.ocorrenciaId));
  await relatar(carlos, 'problemaMaquina', { maquinaId: 'sec6', confirmarOcorrenciaId: problema.ocorrenciaId });
  await relatar(carlos, 'problemaMaquina', { maquinaId: 'sec6', confirmarOcorrenciaId: problema.ocorrenciaId });
  assert.equal((await painel()).ocorrencias.find(o => o.id === problema.ocorrenciaId).confirmacoes, 1);
  await gerenciar('ocorrencia', { ocorrenciaId: problema.ocorrenciaId, status: 'resolvida', liberarMaquina: true });
  assert.equal((await doc('maquinas/sec6', maria)).dados.fields.status.stringValue, 'disponivel');
  await gerenciar('maquina', { maquinaId: 'sec6', modo: 'manutencao', motivo: 'Inspeção fictícia' });
  await gerenciar('ocorrencia', { ocorrenciaId: problema.ocorrenciaId, status: 'resolvida', liberarMaquina: true });
  assert.equal((await doc('maquinas/sec6', maria)).dados.fields.status.stringValue, 'manutencao');
  await gerenciar('maquina', { maquinaId: 'sec6', modo: 'liberar' });
  console.log('OK: relatos privados, duplicidade por apartamento e resposta do síndico.');

  const ciclo = await executar('usarAgora', { tipo: 'secadora', maquinaId: 'sec4', duracaoMin: 1, chaveIdempotencia: randomUUID() }, maria);
  const roupa = await relatar(carlos, 'consultarRoupa', { maquinaId: 'sec4' });
  assert.ok(roupa.donoConhecido && roupa.antesDoPrazo && !('aptoId' in roupa));
  await relatar(carlos, 'avisarDonoRoupa', { maquinaId: 'sec4' });
  recusada(await chamar('relatarOperacao', { acao: 'roupaRetirada', maquinaId: 'sec4', local: 'Balcão' }, carlos), 'Retirada sem confirmação');
  const retirada = await relatar(carlos, 'roupaRetirada', { maquinaId: 'sec4', local: 'Balcão', confirmarAntesPrazo: true });
  const publica = (await doc('retiradas/' + retirada.retiradaId, novo)).dados.fields;
  assert.equal(publica.local.stringValue, 'Balcão');
  assert.ok(!publica.aptoId && !publica.aptoProvavel && !publica.moradorId);
  assert.equal((await doc('reservas/' + ciclo.reservaId, maria)).dados.fields.status.stringValue, 'concluida');
  recusada(await chamar('relatarOperacao', { acao: 'recolherRoupa', retiradaId: retirada.retiradaId }, carlos), 'Outro apartamento confirmou recolhimento');
  await relatar(maria, 'recolherRoupa', { retiradaId: retirada.retiradaId });
  console.log('OK: roupa retirada, aviso privado, conduta e recolhimento pelo dono.');

  const restrito = { titulo: 'Comunicado 302 ' + randomUUID(), corpo: 'Comunicado fictício', prioridade: 'urgente',
    publico: 'apartamentos', apartamentos: ['302'], publicada: true, fixada: true };
  await conteudo(admin, 'salvarNoticia', restrito);
  const noticia = (await conteudo(maria, 'listar')).noticias.find(n => n.titulo === restrito.titulo);
  assert.ok(noticia);
  assert.ok(!(await conteudo(carlos, 'listar')).noticias.some(n => n.id === noticia.id));
  recusada(await chamar('conteudoLocal', { acao: 'lerNoticia', id: noticia.id }, carlos), 'Leitura de notícia privada');
  await conteudo(maria, 'lerNoticia', { id: noticia.id });
  assert.ok((await conteudo(maria, 'listar')).noticias.find(n => n.id === noticia.id).lida);
  await conteudo(admin, 'salvarTutorial', { titulo: 'Tutorial fictício', categoria: 'Lavadoras',
    passos: [{ titulo: 'Preparar', texto: 'Separe as roupas.' }], publicada: true });
  assert.ok((await conteudo(carlos, 'listar')).tutoriais.some(x => x.titulo === 'Tutorial fictício'));
  const titulo = 'Sugestão ' + randomUUID();
  await conteudo(maria, 'criarSugestao', { titulo, descricao: 'Texto de teste.', categoria: 'Lavanderia' });
  const sugestao = (await conteudo(carlos, 'listar')).sugestoes.find(x => x.titulo === titulo);
  assert.ok(sugestao && !('aptoAutor' in sugestao));
  await conteudo(carlos, 'votar', { id: sugestao.id });
  assert.equal((await conteudo(carlos, 'listar')).sugestoes.find(x => x.id === sugestao.id).votos, 1);
  await conteudo(carlos, 'votar', { id: sugestao.id });
  await conteudo(admin, 'gerirSugestao', { id: sugestao.id, status: 'Planejada', resposta: 'Anotado.' });
  assert.equal((await conteudo(maria, 'listar')).sugestoes.find(x => x.id === sugestao.id).votos, 0);
  console.log('OK: públicos de comunicados, leituras, tutoriais e votação de sugestões.');

  recusada(await chamar('gerarCodigoTablet', {}, maria), 'Morador gerou código de tablet');
  const codigo = await executar('gerarCodigoTablet', {}, admin);
  const credencial = await executar('parearTablet', { codigo: codigo.codigo });
  recusada(await chamar('parearTablet', { codigo: codigo.codigo }), 'Código de tablet reutilizado');
  const tablet = await autenticar('signInWithCustomToken', credencial);
  const tabletId = JSON.parse(Buffer.from(tablet.idToken.split('.')[1], 'base64url')).sub;
  assert.ok(tabletId, 'O token local deve identificar o aparelho pareado');
  assert.equal((await doc('maquinas/lav1', tablet.idToken)).status, 200);
  recusada(await doc('reservas/' + reserva.reservaId, tablet.idToken), 'Tablet público leu reserva privada');
  const visiveis = await conteudo(tablet.idToken, 'listarPublico');
  assert.ok(visiveis.tutoriais.length && !visiveis.noticias.some(n => n.id === noticia.id) && !('avisos' in visiveis));
  const clienteTablet = await executar('identificarTablet', { apto: '302', nome: 'Maria' }, tablet.idToken);
  const temporario = await autenticar('signInWithCustomToken', { token: clienteTablet.token });
  assert.equal((await executar('sessaoAtual', {}, temporario.idToken)).aptoId, '302');
  assert.equal((await doc('reservas/' + reserva.reservaId, temporario.idToken)).status, 200);
  await executar('encerrarSessaoTablet', { sessaoId: clienteTablet.sessaoId }, tablet.idToken);
  recusada(await chamar('sessaoAtual', {}, temporario.idToken), 'Sessão encerrada permaneceu válida');
  recusada(await chamar('conteudoLocal', { acao: 'listar' }, temporario.idToken), 'Sessão encerrada leu conteúdo privado');
  recusada(await doc('reservas/' + reserva.reservaId, temporario.idToken), 'Sessão encerrada leu reserva');
  await executar('gerenciarTablet', { tabletId, acao: 'desparear' }, admin);
  recusada(await chamar('sinalTablet', {}, tablet.idToken), 'Tablet despareado enviou sinal');
  console.log('OK: pareamento de uso único, painel público, sessão privada e despareamento.');
}

main().catch(erro => { console.error(erro); process.exitCode = 1; });
