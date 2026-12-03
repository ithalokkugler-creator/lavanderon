import { randomInt } from 'node:crypto';
import { getAuth } from 'firebase-admin/auth';
import { onCall, CallableRequest } from 'firebase-functions/v2/https';
import { app, aptoPermitido, codigoValido, ambiente, condo, erro, normalizar } from './comum';
const op = {region:'southamerica-east1'};
const c = () => condo();
async function admin(req: CallableRequest<any>) {
  const a=req.auth;
  if (!a || a.token.role !== 'sindico' || a.token.condoId !== 'vision' || (await c().collection('administradores').doc(a.uid).get()).data()?.ativo !== true)
    erro('NAO_PERMITIDO','Acesso restrito ao síndico.','permission-denied');
}
async function dispositivo(req: CallableRequest<any>) {
  const a=req.auth;
  if (!a || a.token.role !== 'tablet' || a.token.condoId !== 'vision') erro('NAO_PERMITIDO','Tablet inválido.','unauthenticated');
  const ref=c().collection('dispositivos').doc(a.uid), snap=await ref.get();
  if (!snap.exists || snap.data()?.ativo !== true) erro('NAO_PERMITIDO','Tablet despareado.','permission-denied');
  return ref;
}
/** Verificar também em toda Function que aceite token de morador. */
export async function validarSessaoTablet(auth: {uid:string, token: {[key:string]:any}} | undefined) {
  if (!auth?.token.tabletId && !auth?.token.tabletSessaoId) return;
  const {tabletId,tabletSessaoId}=auth.token;
  if (typeof tabletId !== 'string' || typeof tabletSessaoId !== 'string' || tabletId.includes('/') || tabletSessaoId.includes('/')) erro('NAO_PERMITIDO','Sessão de tablet inválida.','permission-denied');
  const [d,s]=await Promise.all([c().collection('dispositivos').doc(tabletId).get(),c().collection('sessoesTablet').doc(tabletSessaoId).get()]);
  if (d.data()?.ativo !== true || d.data()?.sessaoAtualId !== tabletSessaoId || s.data()?.ativo !== true || s.data()?.tabletId !== tabletId || s.data()?.moradorId !== auth.uid || typeof s.data()?.expiraEmMs !== 'number' || s.data()!.expiraEmMs <= Date.now())
    erro('NAO_PERMITIDO','Sessão do tablet encerrada.','permission-denied');
}

export async function validarSessaoTabletTx(tx: FirebaseFirestore.Transaction, auth: {uid:string, token:{[key:string]:any}} | undefined) {
  if (!auth?.token.tabletId && !auth?.token.tabletSessaoId) return;
  const {tabletId, tabletSessaoId}=auth.token;
  if (typeof tabletId !== 'string' || typeof tabletSessaoId !== 'string' || tabletId.includes('/') || tabletSessaoId.includes('/')) erro('NAO_PERMITIDO','Sessão de tablet inválida.','permission-denied');
  const [d,s]=await Promise.all([tx.get(c().collection('dispositivos').doc(tabletId)), tx.get(c().collection('sessoesTablet').doc(tabletSessaoId))]);
  if (d.data()?.ativo !== true || d.data()?.sessaoAtualId !== tabletSessaoId || s.data()?.ativo !== true || s.data()?.tabletId !== tabletId || s.data()?.moradorId !== auth.uid || typeof s.data()?.expiraEmMs !== 'number' || s.data()!.expiraEmMs <= Date.now()) erro('NAO_PERMITIDO','Sessão do tablet encerrada.','permission-denied');
}
export const gerarCodigoTablet=onCall(op,async req=>{
  app(); await admin(req);
  const codigo=String(randomInt(0,1000000)).padStart(6,'0'), ref=c().collection('codigosTablet').doc(codigo);
  await ref.set({expiraEmMs:Date.now()+600000,usado:false});
  return {codigo,expiraEmMs:Date.now()+600000};
});
export const parearTablet=onCall(op,async req=>{
  app(); const codigo=String(req.data?.codigo ?? '');
  if (!/^\d{6}$/.test(codigo)) erro('CODIGO_INVALIDO','Código inválido ou expirado.','invalid-argument');
  const ref=c().collection('codigosTablet').doc(codigo), dev=c().collection('dispositivos').doc();
  await c().firestore.runTransaction(async tx=>{
    const snap=await tx.get(ref), data=snap.data();
    if (!snap.exists || data?.usado || data?.expiraEmMs <= Date.now()) erro('CODIGO_INVALIDO','Código inválido ou expirado.','permission-denied');
    tx.update(ref,{usado:true}); tx.set(dev,{nome:'Tablet da lavanderia',ativo:true,criadoEmMs:Date.now(),ultimoSinalMs:Date.now(),versao:'demo local'});
  });
  const token=await getAuth(app()).createCustomToken(dev.id,{role:'tablet',condoId:'vision'});
  return {token};
});
export const gerenciarTablet=onCall(op,async req=>{
  app(); await admin(req);
  const {tabletId,acao}=req.data ?? {};
  if(typeof tabletId !== 'string' || tabletId.includes('/') || !['renomear','desparear'].includes(acao)) erro('INVALIDO','Dados inválidos.','invalid-argument');
  const ref=c().collection('dispositivos').doc(tabletId), snap=await ref.get();
  if (!snap.exists) erro('INVALIDO','Tablet não encontrado.');
  if (acao==='desparear') { await ref.update({ativo:false}); try { await getAuth(app()).revokeRefreshTokens(tabletId); } catch {} }
  else { const nome=String(req.data?.nome ?? '').trim(); if(!nome || nome.length>80) erro('INVALIDO','Informe um nome válido.','invalid-argument'); await ref.update({nome}); }
  return {ok:true};
});
export const configurarTablet=onCall(op,async req=>{
  app(); await admin(req); const tempo=Number(req.data?.tempoLimiteSegundos), mostrar=req.data?.mostrarNomes;
  if (!Number.isInteger(tempo) || tempo<20 || tempo>600 || typeof mostrar!=='boolean') erro('INVALIDO','Configuração inválida.','invalid-argument');
  await c().collection('config').doc('tablet').set({tempoLimiteSegundos:tempo,mostrarNomes:mostrar},{merge:true}); return {ok:true};
});
export const sinalTablet=onCall(op,async req=>{
  app(); const ref=await dispositivo(req); await ref.update({ultimoSinalMs:Date.now()});
  const config=(await c().collection('config').doc('tablet').get()).data() ?? {};
  return {tempoLimiteSegundos:config.tempoLimiteSegundos ?? 60,mostrarNomes:config.mostrarNomes === true};
});
export const opcoesIdentificacaoTablet=onCall(op,async req=>{
  app(); await dispositivo(req);
  const [config, apartamentos]=await Promise.all([c().collection('config').doc('tablet').get(),c().collection('apartamentos').where('acesso','==','ativo').get()]);
  const ids=apartamentos.docs.filter(x=>aptoPermitido(x.data())).map(x=>x.id).filter(x=>/^[1-6](?:0[1-9]|1[0-9]|20)$/.test(x));
  if (ambiente() !== 'local' || config.data()?.mostrarNomes !== true) return {apartamentos:ids, nomes:{}};
  const pessoas=await c().collection('moradores').where('ativo','==',true).get();
  const nomes:Record<string,string[]>={};
  for(const p of pessoas.docs){const a=p.data().aptoId, n=p.data().nomeAcesso; if(ids.includes(a) && typeof n==='string') (nomes[a] ??= []).push(n);}
  return {apartamentos:ids,nomes};
});
export const identificarTablet=onCall(op,async req=>{
  app(); const dev=await dispositivo(req), apto=String(req.data?.apto ?? '').trim(), nome=normalizar(String(req.data?.nome ?? ''));
  if (!/^[1-6](?:0[1-9]|1[0-9]|20)$/.test(apto) || !nome || nome.length>100) erro('LOGIN_INVALIDO','Não encontramos esse nome nesse apartamento.','permission-denied');
  const tent=c().collection('tentativasLogin').doc(apto), ar=c().collection('apartamentos').doc(apto), query=c().collection('moradores').where('aptoId','==',apto), agora=Date.now();
  const result=await c().firestore.runTransaction(async tx=>{
    const [t,a,lista]=await Promise.all([tx.get(tent),tx.get(ar),tx.get(query)]), dados=t.data() ?? {};
    if ((dados.bloqueadoAte ?? 0)>agora) return {erro:'MUITAS_TENTATIVAS'};
    const p=lista.docs.find(x=>x.data().ativo===true && normalizar(String(x.data().nomeAcesso ?? x.data().nomeNormalizado ?? ''))===nome);
    if (!a.exists || !aptoPermitido(a.data()) || !codigoValido(a.data(), req.data?.codigo) || a.data()?.acesso !== 'ativo' || !p) {
      const falhas=(Array.isArray(dados.falhas)?dados.falhas:[]).filter((n:unknown)=>typeof n==='number' && n>agora-900000); falhas.push(agora);
      tx.set(tent,falhas.length>=10?{falhas:[],bloqueadoAte:agora+900000}:{falhas,bloqueadoAte:0}); return {erro:'LOGIN_INVALIDO'};
    }
    tx.delete(tent); return {uid:p.id,nome:p.data().nomeExibicao ?? p.data().nomeAcesso, andar:a.data()?.andar};
  });
  if (result.erro) erro(result.erro,result.erro==='MUITAS_TENTATIVAS'?'Muitas tentativas. Tente novamente em 15 minutos.':'Não encontramos esse nome nesse apartamento.',result.erro==='MUITAS_TENTATIVAS'?'resource-exhausted':'permission-denied');
  const config=(await c().collection('config').doc('tablet').get()).data() ?? {}, tempo=Math.max(20,Math.min(600,Number(config.tempoLimiteSegundos ?? 60)));
  const s=c().collection('sessoesTablet').doc();
  await c().firestore.runTransaction(async tx => {
    const dispositivo = await tx.get(dev);
    if (dispositivo.data()?.ativo !== true) erro('NAO_PERMITIDO', 'Tablet despareado.', 'permission-denied');
    tx.create(s, { tabletId: dev.id, moradorId: result.uid, ativo: true, expiraEmMs: Date.now() + tempo * 1000 });
    tx.update(dev, { sessaoAtualId: s.id });
  });
  const token=await getAuth(app()).createCustomToken(result.uid!,{role:'morador',condoId:'vision',aptoId:apto,andar:result.andar,ambiente:ambiente(),tabletId:dev.id,tabletSessaoId:s.id});
  return {token,nome:result.nome,aptoId:apto,sessaoId:s.id,tempoLimiteSegundos:tempo};
});
export const renovarSessaoTablet=onCall(op,async req=>{
  app(); const dev=await dispositivo(req), id=req.data?.sessaoId;
  if(typeof id!=='string' || id.includes('/')) erro('INVALIDO','Sessão inválida.','invalid-argument');
  const ref=c().collection('sessoesTablet').doc(id), config=(await c().collection('config').doc('tablet').get()).data() ?? {}, tempo=Math.max(20,Math.min(600,Number(config.tempoLimiteSegundos ?? 60)));
  await c().firestore.runTransaction(async tx => {
    const [d, s] = await Promise.all([tx.get(dev), tx.get(ref)]);
    if (d.data()?.ativo !== true || d.data()?.sessaoAtualId !== id || s.data()?.tabletId !== dev.id ||
        s.data()?.ativo !== true || s.data()?.expiraEmMs <= Date.now()) erro('INVALIDO', 'Sessão encerrada.', 'permission-denied');
    tx.update(ref, { expiraEmMs: Date.now() + tempo * 1000 });
  });
  return { ok: true };
});
export const encerrarSessaoTablet=onCall(op,async req=>{
  app(); const dev=await dispositivo(req), id=req.data?.sessaoId;
  if(typeof id!=='string' || id.includes('/')) erro('INVALIDO','Sessão inválida.','invalid-argument');
  const ref=c().collection('sessoesTablet').doc(id); await c().firestore.runTransaction(async tx=>{const s=await tx.get(ref); if(s.data()?.tabletId===dev.id) tx.update(ref,{ativo:false});}); return {ok:true};
});
