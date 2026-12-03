import { getAuth } from 'firebase-admin/auth';
import { onCall } from 'firebase-functions/v2/https';
import { app, aptoPermitido, codigoValido, ambiente, condo, erro, normalizar, partes } from './comum';
import { validarSessaoTablet } from './tablet';
const op = { region: 'southamerica-east1' };
export const loginMorador = onCall(op, async (req) => {
  app();
  const apto = typeof req.data?.apto === 'string' ? req.data.apto.trim() : '';
  const nome = typeof req.data?.nome === 'string' ? normalizar(req.data.nome) : '';
  if (!/^[1-6](?:0[1-9]|1[0-9]|20)$/.test(apto)) {
    erro('APTO_INEXISTENTE', 'Esse número não existe no prédio.', 'invalid-argument');
  }
  if (!nome || nome.length > 100) erro('LOGIN_INVALIDO', 'Informe o nome de acesso.', 'invalid-argument');
  const c = condo(), db = c.firestore, agora = Date.now();
  const tentativas = c.collection('tentativasLogin').doc(apto);
  const aptoRef = c.collection('apartamentos').doc(apto);
  const moradores = c.collection('moradores').where('aptoId','==',apto);
  const resultado = await db.runTransaction(async tx => {
    const [t, a, lista] = await Promise.all([tx.get(tentativas),tx.get(aptoRef),tx.get(moradores)]);
    const info = t.data() ?? {};
    if ((info.bloqueadoAte ?? 0) > agora) return { erro: 'MUITAS_TENTATIVAS' };
    const pessoa = lista.docs.find(d => d.data().ativo === true && normalizar(String(d.data().nomeAcesso ?? d.data().nomeNormalizado ?? '')) === nome);
    if (!a.exists || !aptoPermitido(a.data()) || !codigoValido(a.data(), req.data?.codigo) || !pessoa) {
      const falhas = (Array.isArray(info.falhas) ? info.falhas : []).filter((n: unknown) => typeof n === 'number' && n > agora - 900000);
      falhas.push(agora);
      tx.set(tentativas, falhas.length >= 10 ? {falhas: [], bloqueadoAte: agora + 900000} : {falhas, bloqueadoAte: 0});
      return { erro: 'LOGIN_INVALIDO' };
    }
    tx.delete(tentativas);
    return { uid: pessoa.id, andar: a.data()?.andar };
  });
  if (resultado.erro) erro(resultado.erro, resultado.erro === 'MUITAS_TENTATIVAS' ? 'Muitas tentativas. Tente novamente em 15 minutos.' : 'Não encontramos esse nome nesse apartamento.', resultado.erro === 'MUITAS_TENTATIVAS' ? 'resource-exhausted' : 'permission-denied');
  const token = await getAuth(app()).createCustomToken(resultado.uid!, {role:'morador', condoId:'vision', aptoId:apto, andar:resultado.andar, ambiente:ambiente()});
  return {token};
});
export const sessaoAtual = onCall(op, async req => {
  await validarSessaoTablet(req.auth);
  const c = condo();
  const auth = req.auth;
  if (!auth || auth.token.condoId !== 'vision' || !['morador','sindico'].includes(auth.token.role)) erro('NAO_PERMITIDO','Sessão inválida.', 'unauthenticated');
  const role = auth.token.role;
  const [pessoa, regras] = await Promise.all([c.collection(role === 'morador' ? 'moradores' : 'administradores').doc(auth.uid).get(),c.collection('config').doc('regras').get()]);
  if (!pessoa.exists || pessoa.data()?.ativo !== true) erro('NAO_PERMITIDO','Sessão inválida.', 'permission-denied');
  let aptoAtivo: boolean | undefined;
  if (role === 'morador') {
    if (pessoa.data()?.aptoId !== auth.token.aptoId) erro('NAO_PERMITIDO','Sessão inválida.', 'permission-denied');
    const a = await c.collection('apartamentos').doc(auth.token.aptoId).get();
    if (!a.exists || !aptoPermitido(a.data())) erro('NAO_PERMITIDO','Apartamento indisponível.', 'permission-denied');
    aptoAtivo = a.data()?.acesso === 'ativo';
  }
  const agoraMs = Date.now(), hoje = partes(agoraMs), limite = partes(agoraMs + (regras.data()?.antecedenciaDias ?? 7) * 86400000);
  return {papel:role, nome:pessoa.data()?.nomeExibicao ?? pessoa.data()?.nome ?? '', ...(role === 'morador' ? {aptoId: auth.token.aptoId, aptoAtivo} : {}), agoraMs, dataHoje:hoje.data, horaAtual:hoje.hora, dataLimite:limite.data, horaLimite:limite.hora};
});
