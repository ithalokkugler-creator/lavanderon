import { validarSessaoTabletTx } from './tablet';
import { DocumentSnapshot, FieldValue, QuerySnapshot, Timestamp, Transaction } from 'firebase-admin/firestore';
import { onCall } from 'firebase-functions/v2/https';
import { aptoPermitido, codigoValido, condo, erro, normalizar, partes } from './comum';
import { agendaOperacional, fimDoBloqueio } from './operacao_agenda';
const op = {region:'southamerica-east1'};
const idOk = (v:any) => typeof v === 'string' && /^[\w-]{1,80}$/.test(v);
const texto = (v:any, max=500) => typeof v === 'string' && v.trim().length > 0 && v.trim().length <= max;
const aptoOk = (v:any) => typeof v === 'string' && /^[1-6](?:0[1-9]|1[0-9]|20)$/.test(v);
const ms = (v:any) => typeof v === 'number' && Number.isSafeInteger(v);
const stamp = (v:number) => Timestamp.fromMillis(v);
const cRef = () => condo();
async function autorizar(tx:Transaction, c:ReturnType<typeof condo>, auth:any, papel:'sindico'|'morador', ativo=true) {
  if (!auth || auth.token.condoId !== 'vision' || auth.token.role !== papel) erro('NAO_PERMITIDO','Sessão inválida.','unauthenticated');
  const p = await tx.get(c.collection(papel === 'sindico' ? 'administradores' : 'moradores').doc(auth.uid));
  if (!p.exists || p.data()?.ativo !== true) erro('NAO_PERMITIDO','Sessão inválida.','permission-denied');
  if (papel === 'morador') {
    await validarSessaoTabletTx(tx,auth);
    if (!aptoOk(auth.token.aptoId) || p.data()?.aptoId !== auth.token.aptoId) erro('NAO_PERMITIDO','Sessão inválida.','permission-denied');
    const a = await tx.get(c.collection('apartamentos').doc(auth.token.aptoId));
    if (!a.exists || !aptoPermitido(a.data()) || a.data()?.andar !== auth.token.andar ||
        (ativo && a.data()?.acesso !== 'ativo')) erro('NAO_PERMITIDO','Apartamento indisponível.','permission-denied');
  }
  return p.data()!;
}
function aviso(tx:Transaction,c:ReturnType<typeof condo>,aptoId:string,titulo:string,texto:string,agora:number) { tx.create(c.collection('avisos').doc(),{aptoId,titulo,texto,criadoEmMs:agora}); }
function registros(s: QuerySnapshot) { return s.docs.map(x => ({ ...x.data(), id: x.id }) as FirebaseFirestore.DocumentData); }

async function realocarBloqueio(
  tx: Transaction, c: ReturnType<typeof condo>, maquinaId: string, tipo: string, agora: number,
  fim: number, emUso?: DocumentSnapshot,
) {
  const [reservas, maquinas, configuracao] = await Promise.all([
    tx.get(c.collection('reservas').where('maquinaId', '==', maquinaId)),
    tx.get(c.collection('maquinas').where('tipo', '==', tipo)),
    tx.get(c.collection('config').doc('regras')),
  ]);
  const afetadas = reservas.docs.filter(doc => {
    const r = doc.data();
    return r.status === 'agendada' && r.inicio.toMillis() < fim && r.fim.toMillis() > agora;
  });
  const agenda = await agendaOperacional(tx, c, emUso ? [...afetadas, emUso] : afetadas);
  const candidatas = configuracao.data()?.realocacaoAutomatica === false ? [] :
    maquinas.docs.filter(m => m.id !== maquinaId && m.data().status === 'disponivel');
  let movidas = 0;
  for (const doc of afetadas) {
    const r = doc.data();
    const destino = candidatas.find(m => (r.inicio.toMillis() > agora ||
      m.data().estadoAtual?.situacao === 'livre') && agenda.livre(m.id, r));
    agenda.liberar(doc.id, r);
    if (destino) {
      agenda.ocupar(doc.id, destino.id, r, 'agendada');
      tx.update(doc.ref, { maquinaId: destino.id, maquinaNome: destino.data().nome, atualizadaEm: FieldValue.serverTimestamp() });
      aviso(tx, c, r.aptoId, 'Reserva realocada', 'Sua reserva foi movida para ' + destino.data().nome + ', no mesmo horário.', agora);
      movidas++;
    } else {
      tx.update(doc.ref, { status: 'precisa_acao', motivo: 'maquina_indisponivel', atualizadaEm: FieldValue.serverTimestamp() });
      aviso(tx, c, r.aptoId, 'Reserva precisa de ação', 'Escolha outra máquina ou horário.', agora);
    }
  }
  if (emUso) {
    agenda.liberar(emUso.id, emUso.data()!);
    tx.update(emUso.ref, { status: 'interrompida', motivo: 'problema_maquina', atualizadaEm: FieldValue.serverTimestamp() });
  }
  agenda.gravar();
  return { movidas, pendentes: afetadas.length - movidas };
}
export const solicitarAcesso = onCall(op, async req=>{
  const c=cRef(), d=req.data ?? {}; if (!aptoOk(d.aptoId) || !texto(d.nome,100)) erro('DADOS_INVALIDOS','Informe apartamento e nome.','invalid-argument');
  const resultado = await c.firestore.runTransaction(async tx=>{
    const tent=c.collection('tentativasLogin').doc(d.aptoId), agora=Date.now();
    const [a,pendentes,moradores,t]=await Promise.all([tx.get(c.collection('apartamentos').doc(d.aptoId)),tx.get(c.collection('pedidosAcesso').where('aptoId','==',d.aptoId)),tx.get(c.collection('moradores').where('aptoId','==',d.aptoId)),tx.get(tent)]);
    const info=t.data() ?? {};
    if ((info.bloqueadoAte ?? 0)>agora) return {erro:'MUITAS_TENTATIVAS'};
    if(!a.exists || !aptoPermitido(a.data()) || !codigoValido(a.data(), d.codigo)) {
      const falhas=(Array.isArray(info.falhas)?info.falhas:[]).filter((n:unknown)=>typeof n==='number' && n>agora-900000); falhas.push(agora);
      tx.set(tent,falhas.length>=10?{falhas:[],bloqueadoAte:agora+900000}:{falhas,bloqueadoAte:0});
      return {erro:'DADOS_INVALIDOS'};
    }
    tx.delete(tent);
    const nomeNormalizado=normalizar(d.nome);
    const abertos = pendentes.docs.filter(x => x.data().status === 'pendente');
    if (moradores.docs.some(x => x.data().ativo && x.data().nomeNormalizado === nomeNormalizado) ||
        abertos.some(x => x.data().nomeNormalizado === nomeNormalizado)) return { ok: true };
    if (abertos.length >= 10) erro('MUITOS_PEDIDOS', 'O apartamento já tem pedidos suficientes. Aguarde a administração.', 'resource-exhausted');
    const ref = c.collection('pedidosAcesso').doc();
    tx.create(ref, { aptoId: d.aptoId, nome: d.nome.trim(), nomeNormalizado, status: 'pendente',
        observacao: typeof d.observacao === 'string' ? d.observacao.trim().slice(0, 500) : '', criadoEmMs: Date.now() });
    tx.update(a.ref, { controlePedidos: FieldValue.increment(1) });
    return { pedidoId: ref.id };
  });
  if (resultado.erro) erro(resultado.erro, resultado.erro === 'MUITAS_TENTATIVAS' ? 'Muitas tentativas. Tente novamente em 15 minutos.' : 'Dados de acesso inválidos.', resultado.erro === 'MUITAS_TENTATIVAS' ? 'resource-exhausted' : 'permission-denied');
  return resultado;
});
export const painelOperacional = onCall(op, async req => {
  const c = condo();
  return c.firestore.runTransaction(async tx => {
    await autorizar(tx, c, req.auth, 'sindico');
    const agora = Date.now();
    const diaMs = 86400000;
    const [aptos, moradores, pedidos, relatos, fechamentos, roupas, reservas, maquinas] = await Promise.all([
      tx.get(c.collection('apartamentos')), tx.get(c.collection('moradores')),
      tx.get(c.collection('pedidosAcesso').where('status', '==', 'pendente')),
      tx.get(c.collection('ocorrencias').orderBy('criadoEmMs', 'desc').limit(300)),
      tx.get(c.collection('fechamentos').where('status', '==', 'ativo')),
      tx.get(c.collection('retiradas').where('status', '==', 'aguardando')),
      tx.get(c.collection('reservas').where('inicio', '>=', stamp(agora - 30 * diaMs))),
      tx.get(c.collection('maquinas')),
    ]);
    const porDia: Record<string, { reservas: number; 'check-ins': number; 'não comparecimentos': number; 'de ocupação': string }> = {};
    for (let i = 0; i < 30; i++) {
      porDia[partes(agora - i * diaMs).data] = { reservas: 0, 'check-ins': 0, 'não comparecimentos': 0, 'de ocupação': '0%' };
    }
    const porMaquina: Record<string, number> = {}, porTipo: Record<string, number> = {};
    const porApartamento: Record<string, { reservas: number; 'check-ins': number; 'não comparecimentos': number }> = {};
    const horasPorDia: Record<string, number> = {}, ocorrenciasPorTipo: Record<string, number> = {};
    const nomes = new Map(maquinas.docs.map(x => [x.id, x.data().nome]));
    for (const doc of reservas.docs) {
      const r = doc.data(), dia = porDia[r.data];
      if (!dia || r.status === 'cancelada') continue;
      const apto = porApartamento[r.aptoId] ??= { reservas: 0, 'check-ins': 0, 'não comparecimentos': 0 };
      for (const contagem of [dia, apto]) {
        contagem.reservas++;
        if (r.checkinEm) contagem['check-ins']++;
        if (r.status === 'nao_compareceu') contagem['não comparecimentos']++;
      }
      if (!r.checkinEm) continue;
      const maquina = nomes.get(r.maquinaId) ?? r.maquinaId;
      porMaquina[maquina] = (porMaquina[maquina] ?? 0) + 1;
      porTipo[r.tipo] = (porTipo[r.tipo] ?? 0) + 1;
      horasPorDia[r.data] = (horasPorDia[r.data] ?? 0) + (r.slots?.length ?? 1);
    }
    const capacidadeDiaria = maquinas.size * 24;
    for (const [data, dia] of Object.entries(porDia)) {
      const percentual = capacidadeDiaria ? Math.min(100, Math.round((horasPorDia[data] ?? 0) * 100 / capacidadeDiaria)) : 0;
      dia['de ocupação'] = percentual + '%';
    }
    const ocorrencias = registros(relatos).sort((a, b) => Number(b.urgente === true) - Number(a.urgente === true));
    for (const o of ocorrencias) {
      if (o.criadoEmMs >= agora - 30 * diaMs) ocorrenciasPorTipo[o.tipo] = (ocorrenciasPorTipo[o.tipo] ?? 0) + 1;
    }
    return {
      apartamentos: registros(aptos).map(({pilotoCodigoHash, ...resto}) => resto), moradores: registros(moradores), pedidos: registros(pedidos),
      ocorrencias, fechamentos: registros(fechamentos), roupas: registros(roupas),
      estatisticas: { porDia, porMaquina, porTipo, porApartamento, ocorrenciasPorTipo },
    };
  });
});
export const administrarOperacao = onCall(op,async req=>{
 const c=cRef(), d=req.data??{}, agora=Date.now();
 if(d.modo!==undefined)d.operacao=d.modo;if(d.cancelarFuturas!==undefined)d.cancelarReservas=d.cancelarFuturas;if(d.observacao!==undefined)d.observacoes=d.observacao;
 return c.firestore.runTransaction(async tx=>{
  await autorizar(tx,c,req.auth,'sindico');
  if(['aprovarPedido','recusarPedido'].includes(d.acao)) {
   if(!idOk(d.pedidoId)) erro('DADOS_INVALIDOS','Pedido inválido.','invalid-argument');
   const ref=c.collection('pedidosAcesso').doc(d.pedidoId), p=await tx.get(ref); if(!p.exists || p.data()?.status!=='pendente') erro('NAO_PERMITIDO','Pedido indisponível.');
   const v=p.data()!;
   if (d.acao === 'aprovarPedido') {
     const [apto, lista] = await Promise.all([
       tx.get(c.collection('apartamentos').doc(v.aptoId)),
       tx.get(c.collection('moradores').where('aptoId', '==', v.aptoId)),
     ]);
     if (!apto.exists || apto.data()?.existente === false) erro('APTO_INEXISTENTE', 'Apartamento indisponível.');
     if (lista.docs.some(x => x.data().ativo && normalizar(x.data().nomeAcesso ?? '') === v.nomeNormalizado)) {
       erro('NOME_EXISTENTE', 'Nome já cadastrado.');
     }
     tx.create(c.collection('moradores').doc(), { aptoId: v.aptoId, nomeAcesso: v.nome,
       nomeNormalizado: v.nomeNormalizado, nomeExibicao: v.nome, ativo: true });
     tx.update(apto.ref, { controlePedidos: FieldValue.increment(1) });
     aviso(tx, c, v.aptoId, 'Acesso aprovado', 'Um pedido de acesso foi aprovado para seu apartamento.', agora);
   }
   tx.update(ref,{status:d.acao==='aprovarPedido'?'aprovado':'recusado',motivo:typeof d.motivo==='string'?d.motivo.slice(0,500):'',respondidoEmMs:agora});return {ok:true};
  }
  if(d.acao==='salvarMorador') {
   if(!aptoOk(d.aptoId)||!texto(d.nome,100)||(d.moradorId!==undefined&&!idOk(d.moradorId))) erro('DADOS_INVALIDOS','Dados inválidos.','invalid-argument');
   const [a,lista]=await Promise.all([tx.get(c.collection('apartamentos').doc(d.aptoId)),tx.get(c.collection('moradores').where('aptoId','==',d.aptoId))]);
   if(!a.exists || !aptoPermitido(a.data())) erro('APTO_INEXISTENTE','Apartamento indisponível.','permission-denied');
   const nomeNormalizado=normalizar(d.nome); if(lista.docs.some(x=>x.id!==d.moradorId && x.data().ativo && normalizar(x.data().nomeAcesso??'')===nomeNormalizado)) erro('NOME_EXISTENTE','Nome já cadastrado.');
   const ref=d.moradorId?c.collection('moradores').doc(d.moradorId):c.collection('moradores').doc();
   if (d.moradorId && (await tx.get(ref)).data()?.aptoId !== d.aptoId) erro('NAO_PERMITIDO','Morador não encontrado neste apartamento.');
   tx.set(ref,{aptoId:d.aptoId,nomeAcesso:d.nome.trim(),nomeNormalizado,nomeExibicao:texto(d.nomeExibicao,100)?d.nomeExibicao.trim():d.nome.trim(),ativo:d.ativo!==false},{merge:true});
   tx.update(a.ref, { controlePedidos: FieldValue.increment(1) });
   return {moradorId:ref.id};
  }
  if(d.acao==='salvarApartamento') { if(!aptoOk(d.aptoId)) erro('DADOS_INVALIDOS','Apartamento inválido.','invalid-argument');tx.set(c.collection('apartamentos').doc(d.aptoId),{numero:d.aptoId,andar:Number(d.aptoId[0]),existente:d.existente!==false,observacoes:typeof d.observacoes==='string'?d.observacoes.slice(0,500):''},{merge:true});return {ok:true}; }
  if(d.acao==='alterarAcesso') {
   if(!aptoOk(d.aptoId)||!['ativo','suspenso'].includes(d.acesso)) erro('DADOS_INVALIDOS','Dados inválidos.','invalid-argument');
   const ref = c.collection('apartamentos').doc(d.aptoId);
   const a = await tx.get(ref);
   if (!a.exists || !aptoPermitido(a.data())) erro('APTO_INEXISTENTE', 'Apartamento inexistente.');
   if (d.acesso === 'suspenso' && d.cancelarReservas === true) {
     const rs = await tx.get(c.collection('reservas').where('aptoId', '==', d.aptoId));
     const futuras = rs.docs.filter(x => ['agendada', 'precisa_acao'].includes(x.data().status) && x.data().inicio.toMillis() > agora);
     const agenda = await agendaOperacional(tx, c, futuras);
     for (const reserva of futuras) {
       agenda.liberar(reserva.id, reserva.data());
       tx.update(reserva.ref, { status: 'cancelada', motivo: 'acesso_suspenso', atualizadaEm: FieldValue.serverTimestamp() });
       aviso(tx, c, d.aptoId, 'Reserva cancelada', 'A reserva foi cancelada devido à suspensão do acesso.', agora);
     }
     agenda.gravar();
   }
   tx.update(ref, { acesso: d.acesso, controleReservas: FieldValue.increment(1) });
   return { ok: true };
  }
  if (d.acao === 'maquina') {
    if (!idOk(d.maquinaId) || !['bloquear', 'manutencao', 'liberar'].includes(d.modo)) {
      erro('DADOS_INVALIDOS', 'Máquina ou operação inválida.', 'invalid-argument');
    }
    const ref = c.collection('maquinas').doc(d.maquinaId);
    const maquina = await tx.get(ref);
    if (!maquina.exists) erro('NAO_PERMITIDO', 'Máquina inexistente.');
    const anterior = maquina.data()!;
    if (d.modo === 'liberar') {
      const id = anterior.ocorrenciaBloqueioId;
      const relato = d.resolverOcorrencia === true && idOk(id) ? await tx.get(c.collection('ocorrencias').doc(id)) : null;
      if (relato?.exists) tx.update(relato.ref, { status: 'resolvida', atualizadoEmMs: agora });
      tx.update(ref, { status: 'disponivel', bloqueadaAteMs: null, motivo: '', ocorrenciaBloqueioId: null });
      return { ok: true };
    }
    if (!texto(d.motivo)) erro('DADOS_INVALIDOS', 'Informe o motivo.', 'invalid-argument');
    const configuracao = d.modo === 'bloquear' ? await tx.get(c.collection('config').doc('regras')) : null;
    const fim = configuracao ? fimDoBloqueio(agora, configuracao.data()) : Infinity;
    const resultado = await realocarBloqueio(tx, c, maquina.id, anterior.tipo, agora, fim);
    tx.update(ref, {
      status: d.modo === 'bloquear' ? 'bloqueada' : 'manutencao',
      motivo: d.motivo.trim(), bloqueadaAteMs: Number.isFinite(fim) ? fim : null, ocorrenciaBloqueioId: null,
    });
    return { ok: true, ...resultado };
  }
  if(['preverFechamento','fechar','reabrir'].includes(d.acao)) {
   if(d.acao==='reabrir'){if(!idOk(d.fechamentoId)) erro('DADOS_INVALIDOS','Fechamento inválido.','invalid-argument');const ref=c.collection('fechamentos').doc(d.fechamentoId),f=await tx.get(ref);if(!f.exists) erro('NAO_PERMITIDO','Fechamento inexistente.');tx.update(ref,{status:'cancelado'});return {ok:true};}
   const ini=d.inicioMs===undefined?agora:d.inicioMs, fim=d.fimMs??null;
   if (!ms(ini) || ini > agora + 366 * 86400000 || (fim !== null && (!ms(fim) || fim <= Math.max(ini, agora))) ||
       (d.acao === 'fechar' && !texto(d.motivo, 500))) erro('DADOS_INVALIDOS', 'Intervalo inválido.', 'invalid-argument');
   const rs = await tx.get(c.collection('reservas').where('status', 'in', ['agendada', 'precisa_acao', 'em_uso']));
   const afetadas = rs.docs.filter(x => {
     const v = x.data();
     return v.fim?.toMillis() > Math.max(ini, agora) && (fim === null || v.inicio?.toMillis() < fim);
   });
   const canceladas=afetadas.filter(x=>x.data().status!=='em_uso'), apartamentos=new Set(canceladas.map(x=>x.data().aptoId)).size;
   if(d.acao==='preverFechamento')return {reservas:canceladas.length,apartamentos,emUso:afetadas.length-canceladas.length};
   const agenda = await agendaOperacional(tx, c, canceladas);
   for (const r of afetadas) {
     const v = r.data();
     if (v.status === 'em_uso') {
       aviso(tx, c, v.aptoId, 'Lavanderia fechada', 'Retire suas roupas assim que o ciclo terminar.', agora);
       continue;
     }
     agenda.liberar(r.id, v);
     tx.update(r.ref, { status: 'cancelada', motivo: 'fechamento', atualizadaEm: FieldValue.serverTimestamp() });
     aviso(tx, c, v.aptoId, 'Reserva cancelada', 'A lavanderia foi fechada: ' + d.motivo.trim(), agora);
   }
   agenda.gravar();
   const ref=c.collection('fechamentos').doc();tx.create(ref,{inicioMs:ini,fimMs:fim,motivo:d.motivo.trim(),status:'ativo'});if(d.publicar===true)tx.create(c.collection('noticias').doc(),{titulo:'Fechamento da lavanderia',corpo:d.motivo.trim(),prioridade:'importante',publico:'todos',fixada:false,publicada:true,publicadaEmMs:agora});return {fechamentoId:ref.id,reservas:canceladas.length,apartamentos};
  }
  if (d.acao === 'ocorrencia') {
    if (!idOk(d.ocorrenciaId) || !['aberta', 'em_andamento', 'resolvida', 'descartada'].includes(d.status)) {
      erro('DADOS_INVALIDOS', 'Ocorrência ou estado inválido.', 'invalid-argument');
    }
    const ref = c.collection('ocorrencias').doc(d.ocorrenciaId);
    const ocorrencia = (await tx.get(ref)).data();
    if (!ocorrencia) erro('NAO_PERMITIDO', 'Ocorrência inexistente.');
    const maquina = d.liberarMaquina === true && idOk(ocorrencia.maquinaId)
      ? await tx.get(c.collection('maquinas').doc(ocorrencia.maquinaId)) : null;
    const update: FirebaseFirestore.DocumentData = { status: d.status, atualizadoEmMs: agora };
    if (texto(d.resposta, 1000)) {
      update.resposta = d.resposta.trim();
      if (ocorrencia.aptoId) aviso(tx, c, ocorrencia.aptoId, 'Resposta à ocorrência', update.resposta, agora);
    }
    if (maquina?.data()?.status === 'bloqueada' && maquina.data()?.ocorrenciaBloqueioId === ref.id) {
      tx.update(maquina.ref, { status: 'disponivel', bloqueadaAteMs: null, motivo: '', ocorrenciaBloqueioId: null });
    }
    tx.update(ref, update);
    return { ok: true };
  }
  erro('DADOS_INVALIDOS','Ação inválida.','invalid-argument');
 });
});
async function operarRoupa(
  tx: Transaction, c: ReturnType<typeof condo>, d: FirebaseFirestore.DocumentData,
  maquina: DocumentSnapshot, base: FirebaseFirestore.DocumentData, agora: number,
) {
  const [config, reservas] = await Promise.all([
    tx.get(c.collection('config').doc('regras')),
    tx.get(c.collection('reservas').where('maquinaId', '==', maquina.id)),
  ]);
  const prazoMin = (config.data()?.prazoRetiradaMin ?? 10) * 60000;
  const usoAtual = maquina.data()?.estadoAtual?.reservaId;
  const anterior = reservas.docs.find(doc => doc.id === usoAtual && doc.data().checkinEm && !doc.data().retiradaEm);
  const dono = anterior?.data();
  const prazo = dono?.terminoCiclo?.toMillis() + prazoMin;
  const antesDoPrazo = Number.isFinite(prazo) && agora < prazo;
  if (d.acao === 'consultarRoupa') {
    return { prazoMs: Number.isFinite(prazo) ? prazo : null, antesDoPrazo,
      donoConhecido: !!dono && dono.aptoId !== base.aptoId };
  }
  if (d.acao === 'avisarDonoRoupa') {
    if (!anterior || !dono || dono.aptoId === base.aptoId) erro('SEM_DONO_CONHECIDO', 'Não há outro apartamento identificado nesta máquina.');
    const ref = c.collection('avisos').doc('roupa-encontrada-' + anterior.id);
    if (!(await tx.get(ref)).exists) {
      tx.create(ref, { aptoId: dono.aptoId, titulo: 'Roupa na máquina',
        texto: 'Encontraram suas roupas na ' + base.maquinaNome + '.', criadoEmMs: agora });
    }
    return { ok: true };
  }
  if (!texto(d.local, 200)) erro('DADOS_INVALIDOS', 'Informe onde estão as roupas.', 'invalid-argument');
  const local = d.local.trim();
  const ref = c.collection('ocorrencias').doc();
  if (d.acao === 'minhaRoupaRetirada') {
    const recente = reservas.docs.filter(doc => {
      const r = doc.data();
      return r.aptoId === base.aptoId && r.checkinEm?.toMillis() >= agora - 86400000;
    }).sort((a, b) => b.data().checkinEm.toMillis() - a.data().checkinEm.toMillis())[0];
    const antes = recente && agora < recente.data().terminoCiclo?.toMillis() + prazoMin;
    tx.create(ref, { ...base, local, ...(recente ? { reservaId: recente.id } : {}), antesDoPrazo: !!antes, conduta: !!antes });
    return { ocorrenciaId: ref.id };
  }
  if (dono?.aptoId === base.aptoId) erro('PROPRIA_ROUPA', 'Use a opção Já retirei na sua reserva.');
  if (!dono && maquina.data()?.estadoAtual?.situacao === 'em_uso') {
    erro('MAQUINA_EM_USO', 'Aguarde o ciclo terminar antes de registrar uma retirada.');
  }
  if (antesDoPrazo && d.confirmarAntesPrazo !== true) erro('CONFIRMACAO_PRAZO', 'A retirada antes do prazo será informada ao síndico.');
  const roupaJaRegistrada = await tx.get(c.collection('retiradas').where('maquinaId', '==', maquina.id));
  const ultima = roupaJaRegistrada.docs.find(doc => doc.data().status === 'aguardando');
  if (!anterior && ultima && ultima.data().local === local &&
      agora - ultima.data().criadoEmMs < 60000) return { retiradaId: ultima.id };
  const agenda = anterior ? await agendaOperacional(tx, c, [anterior]) : null;
  const retirada = c.collection('retiradas').doc();
  if (anterior && dono) {
    aviso(tx, c, dono.aptoId, 'Roupas retiradas', 'Suas roupas foram retiradas e estão em ' + local + '.', agora);
    agenda!.liberar(anterior.id, dono);
    agenda!.gravar();
    tx.update(anterior.ref, { status: 'concluida', retiradaEm: stamp(agora), atualizadaEm: FieldValue.serverTimestamp() });
  }
  tx.update(maquina.ref, { estadoAtual: { situacao: 'livre' } });
  tx.create(retirada, { maquinaId: maquina.id, maquinaNome: base.maquinaNome, local, criadoEmMs: agora, status: 'aguardando' });
  if (antesDoPrazo) aviso(tx, c, base.aptoId, 'Aviso de conduta', 'A retirada ocorreu antes do prazo. O síndico foi informado.', agora);
  tx.create(ref, { ...base, local, retiradaId: retirada.id, aptoProvavel: dono?.aptoId ?? null, antesDoPrazo, conduta: antesDoPrazo });
  return { ocorrenciaId: ref.id, retiradaId: retirada.id };
}

async function relatarOcupacao(
  tx: Transaction, c: ReturnType<typeof condo>, d: FirebaseFirestore.DocumentData,
  reserva: DocumentSnapshot, maquina: DocumentSnapshot, base: FirebaseFirestore.DocumentData, agora: number,
) {
  const r = reserva.data()!;
  const configuracao = (await tx.get(c.collection('config').doc('regras'))).data() ?? {};
  const inicio = r.inicio.toMillis();
  if (agora < inicio - (configuracao.checkinAntesMin ?? 10) * 60000 ||
      agora >= inicio + (configuracao.toleranciaMin ?? 15) * 60000) {
    erro('FORA_JANELA_CHECKIN', 'Registre a ocupação no horário do seu check-in.');
  }
  const anteriorId = maquina.data()?.estadoAtual?.reservaId;
  const anterior = idOk(anteriorId) ? (await tx.get(c.collection('reservas').doc(anteriorId))).data() : null;
  if (d.maquinaDestinoId !== undefined) {
    if (!idOk(d.maquinaDestinoId) || d.maquinaDestinoId === maquina.id) erro('DADOS_INVALIDOS', 'Escolha outra máquina.', 'invalid-argument');
    if (agora < inicio) erro('FORA_JANELA_CHECKIN', 'A troca com início imediato fica disponível no horário da reserva.');
    const [destino, fechamentos] = await Promise.all([
      tx.get(c.collection('maquinas').doc(d.maquinaDestinoId)),
      tx.get(c.collection('fechamentos').where('status', '==', 'ativo')),
    ]);
    const outra = destino.data();
    if (!outra || outra.tipo !== r.tipo || outra.status !== 'disponivel' || outra.estadoAtual?.situacao !== 'livre') {
      erro('MAQUINA_INDISPONIVEL', 'Máquina indisponível.');
    }
    const minutos = d.duracaoMin ?? Math.min(outra.cicloMin ?? 60, Math.floor((r.fim.toMillis() - agora) / 60000));
    const termino = agora + minutos * 60000;
    if (!Number.isInteger(minutos) || minutos < 1 || termino > r.fim.toMillis()) {
      erro('CRONOMETRO_EXCEDE', 'Informe um ciclo que caiba no horário restante.');
    }
    if (fechamentos.docs.some(x => x.data().inicioMs < termino && (x.data().fimMs === null || x.data().fimMs > agora))) {
      erro('LAVANDERIA_FECHADA', 'Lavanderia fechada neste horário.');
    }
    const agenda = await agendaOperacional(tx, c, [reserva]);
    if (!agenda.livre(destino.id, r)) erro('SLOT_OCUPADO', 'A outra máquina já tem uma reserva neste horário.');
    agenda.liberar(reserva.id, r);
    agenda.ocupar(reserva.id, destino.id, r, 'em_uso');
    agenda.gravar();
    tx.update(reserva.ref, { maquinaId: destino.id, maquinaNome: outra.nome, status: 'em_uso', checkinEm: stamp(agora),
      terminoCiclo: stamp(termino), atualizadaEm: FieldValue.serverTimestamp() });
    tx.update(destino.ref, { estadoAtual: { situacao: 'em_uso', reservaId: reserva.id, terminoCiclo: stamp(termino) },
      usoMes: FieldValue.increment(1) });
  }
  if (anterior?.checkinEm && !anterior.retiradaEm && anterior.aptoId !== r.aptoId && anterior.fim?.toMillis() <= agora) {
    base.deducao = 'atraso';
    base.aptoProvavel = anterior.aptoId;
    aviso(tx, c, anterior.aptoId, 'Aviso de conduta', 'Seu ciclo passou do seu horário e a máquina foi relatada como ocupada. O síndico foi informado.', agora);
  } else {
    base.deducao = 'uso_sem_reserva';
  }
  if (!anterior || anterior.retiradaEm) tx.update(maquina.ref, {
    estadoAtual: { situacao: 'ocupada_sem_registro', terminoCiclo: stamp(agora + (maquina.data()?.cicloMin ?? 60) * 60000) },
  });
}

export const relatarOperacao = onCall(op, async req => {
  const c = condo(), d = req.data ?? {};
  return c.firestore.runTransaction(async tx => {
    const agora = Date.now();
    const p = await autorizar(tx, c, req.auth, 'morador', d.acao !== 'listar');
    const aptoId = req.auth!.token.aptoId as string;
    if (d.acao === 'listar') {
      const docs = await tx.get(c.collection('ocorrencias').where('aptoId', '==', aptoId));
      return { ocorrencias: docs.docs.map(doc => {
        const x = doc.data();
        return { id: doc.id, tipo: x.tipo, maquinaNome: x.maquinaNome ?? null, categoria: x.categoria ?? '',
          status: x.status, resposta: x.resposta ?? '', criadoEmMs: x.criadoEmMs };
      }).sort((a, b) => b.criadoEmMs - a.criadoEmMs) };
    }
    if (d.acao === 'recolherRoupa') {
      if (!idOk(d.retiradaId)) erro('DADOS_INVALIDOS', 'Registro inválido.', 'invalid-argument');
      const ref = c.collection('retiradas').doc(d.retiradaId);
      const [v, ocorrencias] = await Promise.all([
        tx.get(ref), tx.get(c.collection('ocorrencias').where('retiradaId', '==', d.retiradaId).limit(1)),
      ]);
      if (v.data()?.status !== 'aguardando' || ocorrencias.empty) erro('NAO_PERMITIDO', 'Registro indisponível.');
      const ocorrencia = ocorrencias.docs[0], dono = ocorrencia.data().aptoProvavel;
      if (dono && dono !== aptoId) erro('NAO_PERMITIDO', 'Somente o dono pode recolher este registro.', 'permission-denied');
      tx.update(ref, { status: 'recolhida', recolhidaEmMs: agora });
      tx.update(ocorrencia.ref, { recolhidaPorApto: aptoId, recolhidaEmMs: agora });
      return { ok: true };
    }
    const base: FirebaseFirestore.DocumentData = {
      tipo: d.acao, aptoId, moradorId: req.auth!.uid, nome: p.nomeExibicao ?? p.nomeAcesso,
      descricao: typeof d.descricao === 'string' ? d.descricao.trim().slice(0, 1000) : '',
      categoria: typeof d.categoria === 'string' ? d.categoria.trim().slice(0, 100) : '',
      urgente: d.urgente === true, status: 'aberta', criadoEmMs: agora, origem: req.auth!.token.tabletId ? 'tablet' : 'web',
    };
    const ref = c.collection('ocorrencias').doc();
    if (d.acao === 'problemaLavanderia') {
      if (!base.categoria) erro('DADOS_INVALIDOS', 'Escolha uma categoria.', 'invalid-argument');
      tx.create(ref, base);
      return { ocorrenciaId: ref.id };
    }
    let reserva: DocumentSnapshot | null = null;
    if (d.acao === 'maquinaOcupada') {
      if (!idOk(d.reservaId)) erro('DADOS_INVALIDOS', 'Reserva inválida.', 'invalid-argument');
      reserva = await tx.get(c.collection('reservas').doc(d.reservaId));
      if (reserva.data()?.aptoId !== aptoId || reserva.data()?.status !== 'agendada') erro('NAO_PERMITIDO', 'Reserva indisponível.');
    }
    const id = reserva?.data()?.maquinaId ?? d.maquinaId;
    if (!idOk(id)) erro('DADOS_INVALIDOS', 'Máquina inválida.', 'invalid-argument');
    const maquina = await tx.get(c.collection('maquinas').doc(id));
    const dados = maquina.data();
    if (!dados) erro('DADOS_INVALIDOS', 'Máquina inexistente.', 'invalid-argument');
    base.maquinaId = id;
    base.maquinaNome = dados.nome;
    switch (d.acao) {
      case 'consultarRoupa': case 'avisarDonoRoupa': case 'roupaRetirada': case 'minhaRoupaRetirada':
        return operarRoupa(tx, c, d, maquina, base, agora);
      case 'consultarProblema': {
        const anteriores = await tx.get(c.collection('ocorrencias').where('maquinaId', '==', id));
        return { relatos: anteriores.docs.filter(doc => {
          const x = doc.data();
          return x.tipo === 'problemaMaquina' && x.status === 'aberta' && partes(x.criadoEmMs).data === partes(agora).data;
        }).map(doc => ({ id: doc.id, categoria: doc.data().categoria })) };
      }
      case 'problemaMaquina': {
        if (idOk(d.confirmarOcorrenciaId)) {
          const o = await tx.get(c.collection('ocorrencias').doc(d.confirmarOcorrenciaId)), p = o.data();
          if (!p || p.maquinaId !== id || p.tipo !== 'problemaMaquina' || p.status !== 'aberta' ||
              partes(p.criadoEmMs).data !== partes(agora).data) erro('NAO_PERMITIDO', 'Ocorrência indisponível.');
          if (p.aptoId !== aptoId && !p.confirmadaPor?.includes(aptoId)) {
            tx.update(o.ref, { confirmadaPor: FieldValue.arrayUnion(aptoId), confirmacoes: FieldValue.increment(1) });
          }
          return { ocorrenciaId: o.id };
        }
        if (!base.categoria || typeof d.podeUsar !== 'boolean') erro('DADOS_INVALIDOS', 'Escolha a categoria e indique se a máquina pode ser usada.', 'invalid-argument');
        if (d.podeUsar === false && dados.status === 'disponivel') {
          const atual = dados.estadoAtual?.reservaId;
          const r = idOk(atual) ? await tx.get(c.collection('reservas').doc(atual)) : null;
          const propria = r && r.data()?.aptoId === aptoId && r.data()?.status === 'em_uso' ? r : undefined;
          const configuracao = await tx.get(c.collection('config').doc('regras'));
          const fim = fimDoBloqueio(agora, configuracao.data());
          await realocarBloqueio(tx, c, maquina.id, dados.tipo, agora, fim, propria);
          tx.update(maquina.ref, { status: 'bloqueada', bloqueadaAteMs: fim, motivo: base.categoria, ocorrenciaBloqueioId: ref.id,
            ...(propria ? { estadoAtual: { situacao: 'livre' } } : {}) });
        }
        break;
      }
      case 'maquinaOcupada':
        await relatarOcupacao(tx, c, d, reserva!, maquina, base, agora);
        break;
      default: erro('DADOS_INVALIDOS', 'Ação inválida.', 'invalid-argument');
    }
    tx.create(ref, base);
    return { ocorrenciaId: ref.id };
  });
});
