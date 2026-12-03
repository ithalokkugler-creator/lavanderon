import { onCall } from 'firebase-functions/v2/https';
import { aptoPermitido, condo, erro } from './comum';
import { validarSessaoTablet } from './tablet';

const op = { region: 'southamerica-east1' };
const idValido = (v: unknown): v is string => typeof v === 'string' && /^[\w-]{1,100}$/.test(v);
const texto = (v: unknown, max: number, obrigatorio = true) => {
  if (typeof v !== 'string' || v.trim().length > max || (obrigatorio && !v.trim())) erro('DADOS_INVALIDOS', 'Confira os campos informados.', 'invalid-argument');
  return (v as string).trim();
};
const escolha = (v: unknown, valores: string[]) => { if (typeof v !== 'string' || !valores.includes(v)) erro('DADOS_INVALIDOS', 'Opção inválida.', 'invalid-argument'); return v as string; };
const base = [
  ['Como reservar e confirmar o uso', 'Primeiros passos', 'Escolha a máquina e o horário no aplicativo. Confirme o uso ao chegar e informe o tempo indicado no visor.'],
  ['Como usar uma lavadora', 'Lavadoras', 'Separe as roupas e confira as etiquetas. Não sobrecarregue o tambor; escolha o programa adequado.'],
  ['Como usar uma secadora', 'Secadoras', 'Confira a etiqueta antes de secar. Escolha a temperatura adequada e retire as peças ao terminar.'],
  ['Limpeza do filtro de fiapos', 'Cuidados e segurança', 'Limpe o filtro antes e depois de cada uso e recoloque-o corretamente.'],
  ['Produtos e dosagem', 'Dosagem de produtos', 'Traga seus produtos e siga a dose indicada na embalagem. Não misture produtos.'],
];
const defaults = base.map((x, i) => ({id:`inicial${i+1}`, titulo:x[0], categoria:x[1], resumo:x[2], passos:[{titulo:'Orientação', texto:x[2]}], publicada:true, ordem:i}));

export const conteudoLocal = onCall(op, async req => {
  const c = condo(), a = req.auth, d = req.data ?? {}, acao = d.acao;
  if (!a || a.token.condoId !== 'vision' || !['morador','sindico','tablet'].includes(a.token.role)) erro('NAO_PERMITIDO','Sessão inválida.', 'unauthenticated');
  const role = a.token.role as string;
  if (role === 'tablet' && acao !== 'listarPublico') erro('NAO_PERMITIDO','Identifique-se para esta ação.', 'permission-denied');
  if (role !== 'tablet') {
    await validarSessaoTablet(a);
    const p = await c.collection(role === 'morador' ? 'moradores' : 'administradores').doc(a.uid).get();
    if (!p.exists || p.data()?.ativo !== true || (role === 'morador' && p.data()?.aptoId !== a.token.aptoId)) erro('NAO_PERMITIDO','Sessão inválida.', 'permission-denied');
    if (role === 'morador') {
      const apartamento = await c.collection('apartamentos').doc(a.token.aptoId).get();
      if (!apartamento.exists || !aptoPermitido(apartamento.data())) erro('NAO_PERMITIDO', 'Apartamento indisponível.', 'permission-denied');
    }
  } else {
    const dispositivo = await c.collection('dispositivos').doc(a.uid).get();
    if (!dispositivo.exists || dispositivo.data()?.ativo !== true) erro('NAO_PERMITIDO','Tablet não autorizado.', 'permission-denied');
  }
  const admin = role === 'sindico', apto = String(a.token.aptoId ?? ''), agora = Date.now();
  const adminOnly = () => { if (!admin) erro('NAO_PERMITIDO','Ação exclusiva do síndico.', 'permission-denied'); };
  const moradorOnly = () => { if (role !== 'morador') erro('NAO_PERMITIDO','Ação exclusiva do morador.', 'permission-denied'); };
  const docId = () => { if (!idValido(d.id)) erro('DADOS_INVALIDOS','Identificador inválido.','invalid-argument'); return d.id as string; };
  const news = c.collection('noticias'), tutorials = c.collection('tutoriais'), suggestions = c.collection('sugestoes');
  if (acao === 'listar' || acao === 'listarPublico') {
    const publico = role === 'tablet' || acao === 'listarPublico';
    const [ns, ts, ss, as, prefs, leituras, votos] = await Promise.all([
      news.get(), tutorials.get(), publico ? null : suggestions.get(),
      role === 'morador' && !publico ? c.collection('avisos').where('aptoId','==',apto).get() : null,
      role === 'morador' && !publico ? c.collection('preferencias').doc(a.uid).get() : null,
      role === 'morador' && !publico ? c.collection('leiturasConteudo').doc(a.uid).get() : null,
      role === 'morador' && !publico ? c.collection('votosConteudo').doc(a.uid).get() : null,
    ]);
    const lidos = (leituras?.data()?.noticias ?? {}) as Record<string, boolean>;
    const votados = (votos?.data()?.sugestoes ?? {}) as Record<string, boolean>;
    const noticias = ns.docs.map(x => ({...x.data(), id:x.id} as any)).filter(x => {
      if (admin && !publico) return true;
      if (!x.publicada || (x.publicadaEmMs ?? 0) > agora || (x.expiraEmMs && x.expiraEmMs <= agora)) return false;
      if (publico) return !x.publico || x.publico === 'todos';
      return !x.publico || x.publico === 'todos' || (x.publico === 'apartamentos' && Array.isArray(x.apartamentos) && x.apartamentos.includes(apto)) || (x.publico === 'andares' && Array.isArray(x.andares) && x.andares.includes(a.token.andar));
    }).map(x => { const { apartamentos, andares, ...resto } = x; return {...resto, ...(admin && !publico ? {apartamentos, andares} : {}), lida:!!lidos[x.id]}; }).sort((x,y) => Number(!!y.fixada)-Number(!!x.fixada) || (y.publicadaEmMs ?? 0)-(x.publicadaEmMs ?? 0));
    const salvos = ts.docs.map(x => ({...x.data(),id:x.id} as any));
    const tutoriais = [...defaults.filter(x => !salvos.some(y => y.id === x.id)), ...salvos].filter(x => (admin && !publico) || x.publicada).sort((x,y) => (x.ordem ?? 0)-(y.ordem ?? 0));
    const sugestoes = ss?.docs.map(x => { const data = x.data(); return {id:x.id,titulo:data.titulo,descricao:data.descricao,categoria:data.categoria,status:data.status,votos:data.votos ?? 0,resposta:data.resposta ?? '',criadaEmMs:data.criadaEmMs,votada:!!votados[x.id], ...(admin ? {aptoAutor:data.aptoAutor,exportar:!!data.exportar} : {})}; }).sort((x,y) => y.votos-x.votos) ?? [];
    const avisos = as?.docs.map(x => ({...x.data(),id:x.id} as any)).sort((x,y) => (y.criadoEmMs ?? 0)-(x.criadoEmMs ?? 0)) ?? [];
    return {noticias,tutoriais,...(!publico ? {sugestoes,avisos,preferencias:prefs?.data() ?? {}} : {})};
  }
  if (acao === 'lerNoticia') {
    moradorOnly(); const id=docId(), ref=news.doc(id), lref=c.collection('leiturasConteudo').doc(a.uid);
    await c.firestore.runTransaction(async tx => { const [n,l] = await Promise.all([tx.get(ref),tx.get(lref)]); const x=n.data(); if (!x || !x.publicada || (x.publicadaEmMs ?? 0)>agora || (x.expiraEmMs && x.expiraEmMs<=agora) || !(x.publico === 'todos' || !x.publico || (x.publico === 'apartamentos' && x.apartamentos?.includes(apto)) || (x.publico === 'andares' && x.andares?.includes(a.token.andar)))) erro('NAO_PERMITIDO','Comunicado indisponível.','permission-denied'); const mapa=l.data()?.noticias ?? {}; if (!mapa[id]) { tx.set(lref,{noticias:{...mapa,[id]:true}},{merge:true}); tx.update(ref,{leituras:(x.leituras ?? 0)+1}); } }); return {ok:true};
  }
  if (acao === 'lerAviso') { moradorOnly(); const ref=c.collection('avisos').doc(docId()); await c.firestore.runTransaction(async tx=>{ const x=await tx.get(ref); if (!x.exists || x.data()?.aptoId!==apto) erro('NAO_PERMITIDO','Aviso indisponível.','permission-denied'); tx.update(ref,{lido:true}); }); return {ok:true}; }
  if (acao === 'preferencias') { moradorOnly(); const lembrete = d.lembreteMin; if (![0,10,15,30].includes(lembrete) || typeof d.antesCiclo !== 'boolean' || typeof d.som !== 'boolean' || typeof d.noticiasInformativas !== 'boolean') erro('DADOS_INVALIDOS','Preferências inválidas.','invalid-argument'); await c.collection('preferencias').doc(a.uid).set({lembreteMin:lembrete,antesCiclo:d.antesCiclo,som:d.som,noticiasInformativas:d.noticiasInformativas}); return {ok:true}; }
  if (acao === 'salvarNoticia') { adminOnly(); const titulo=texto(d.titulo,180), corpo=texto(d.corpo,20000), prioridade=escolha(d.prioridade,['informativo','importante','urgente']), publico=escolha(d.publico,['todos','apartamentos','andares']); const apartamentos = Array.isArray(d.apartamentos) ? d.apartamentos : [], andares = Array.isArray(d.andares) ? d.andares : []; if ((publico==='apartamentos' && (!apartamentos.length || apartamentos.some((x:any)=>typeof x!=='string' || !/^[1-6](?:0[1-9]|1[0-9]|20)$/.test(x)))) || (publico==='andares' && (!andares.length || andares.some((x:any)=>!Number.isInteger(x) || x<1 || x>6)))) erro('DADOS_INVALIDOS','Público inválido.','invalid-argument'); const ref=d.id ? news.doc(docId()) : news.doc(), existente=await ref.get(); if (d.id && !existente.exists) erro('DADOS_INVALIDOS','Comunicado não encontrado.','invalid-argument'); await ref.set({titulo,corpo,prioridade,publico,apartamentos,andares,fixada:d.fixada===true,publicada:d.publicada===true,publicadaEmMs:existente.data()?.publicadaEmMs ?? agora,leituras:existente.data()?.leituras ?? 0,editada:existente.exists},{merge:true}); return {ok:true}; }
  if (acao === 'avisoIndividual') { adminOnly(); const destino=texto(d.aptoId,3); if (!/^[1-6](?:0[1-9]|1[0-9]|20)$/.test(destino)) erro('DADOS_INVALIDOS','Apartamento inválido.','invalid-argument'); await c.collection('avisos').add({aptoId:destino,titulo: texto(d.titulo,180),texto:texto(d.texto,3000),criadoEmMs:agora,lido:false}); return {ok:true}; }
  if (acao === 'salvarTutorial') { adminOnly(); const titulo=texto(d.titulo,180), categoria=texto(d.categoria,80), resumo=texto(d.resumo ?? '',1000,false); if (!Array.isArray(d.passos) || !d.passos.length || d.passos.length>30) erro('DADOS_INVALIDOS','Informe ao menos um passo.','invalid-argument'); const passos=d.passos.map((x:any)=>({titulo:texto(x?.titulo,180),texto:texto(x?.texto,5000)})); const ref=d.id ? tutorials.doc(docId()) : tutorials.doc(); await ref.set({titulo,categoria,resumo,passos,publicada:d.publicada===true,ordem:Number.isInteger(d.ordem) ? d.ordem : 100},{merge:true}); return {ok:true}; }
  if (acao === 'criarSugestao') { moradorOnly(); await suggestions.add({titulo:texto(d.titulo,180),descricao:texto(d.descricao,5000),categoria:escolha(d.categoria,['Aplicativo','Lavanderia','Regras de uso','Outro']),status:'Recebida',votos:0,aptoAutor:apto,autorUid:a.uid,criadaEmMs:agora}); return {ok:true}; }
  if (acao === 'votar') { moradorOnly(); const id=docId(), s=suggestions.doc(id), v=c.collection('votosConteudo').doc(a.uid); await c.firestore.runTransaction(async tx=>{ const [sd,vd]=await Promise.all([tx.get(s),tx.get(v)]); if(!sd.exists) erro('DADOS_INVALIDOS','Sugestão não encontrada.','invalid-argument'); const mapa=vd.data()?.sugestoes ?? {}, ativo=!!mapa[id]; if(ativo) delete mapa[id]; else mapa[id]=true; tx.set(v,{sugestoes:mapa,aptoId:apto}); tx.update(s,{votos:Math.max(0,(sd.data()?.votos ?? 0)+(ativo?-1:1))}); }); return {ok:true}; }
  if (acao === 'gerirSugestao') { adminOnly(); const id=docId(), ref=suggestions.doc(id), status=escolha(d.status,['Recebida','Em avaliação','Planejada','Implementada','Não será feita']), resposta=texto(d.resposta ?? '',3000,false); if (status==='Não será feita' && !resposta) erro('DADOS_INVALIDOS','Informe a justificativa.','invalid-argument'); await c.firestore.runTransaction(async tx=>{const [s,votos]=await Promise.all([tx.get(ref),tx.get(c.collection('votosConteudo'))]); if(!s.exists) erro('DADOS_INVALIDOS','Sugestão não encontrada.','invalid-argument'); tx.update(ref,{status,resposta,exportar:d.exportar===true}); if(s.data()?.status!==status) { const destinos = new Set<string>([s.data()?.aptoAutor,...votos.docs.filter(v=>v.data().sugestoes?.[id]).map(v=>v.data().aptoId)].filter((x):x is string=>typeof x==='string')); for(const destino of destinos) tx.create(c.collection('avisos').doc(),{aptoId:destino,titulo:'Atualização de sugestão',texto:`${s.data()?.titulo}: ${status}. ${resposta}`,criadoEmMs:agora,lido:false}); } }); return {ok:true}; }
  erro('DADOS_INVALIDOS','Ação inválida.','invalid-argument');
});

