import { createHash } from 'node:crypto';
import { getMessaging } from 'firebase-admin/messaging';
import { onCall } from 'firebase-functions/v2/https';
import { onDocumentCreated } from 'firebase-functions/v2/firestore';
import { ambiente, app, aptoPermitido, condo, erro } from './comum';

const op = { region: 'southamerica-east1' };
const aptoValido = (v: unknown): v is string => typeof v === 'string' && /^[1-6](?:0[1-9]|1[0-9]|20)$/.test(v);
const tokenValido = (v: unknown): v is string => typeof v === 'string' && v.length >= 20 && v.length <= 4096 && !/\s/.test(v);
const hash = (token: string) => createHash('sha256').update(token).digest('hex');

export const registrarTokenPush = onCall(op, async req => {
  const c = condo(), a = req.auth, token = req.data?.token;
  if (ambiente() === 'local') erro('NAO_PERMITIDO', 'Push indisponível nos emuladores.', 'permission-denied');
  if (!a || a.token.role !== 'morador' || a.token.condoId !== 'vision' || a.token.tabletId || a.token.tabletSessaoId || !aptoValido(a.token.aptoId))
    erro('NAO_PERMITIDO', 'Sessão inválida.', 'permission-denied');
  if (!tokenValido(token)) erro('DADOS_INVALIDOS', 'Token inválido.', 'invalid-argument');
  const [p, apartamento] = await Promise.all([c.collection('moradores').doc(a.uid).get(), c.collection('apartamentos').doc(a.token.aptoId).get()]);
  if (p.data()?.ativo !== true || p.data()?.aptoId !== a.token.aptoId || !aptoPermitido(apartamento.data()))
    erro('NAO_PERMITIDO', 'Sessão inválida.', 'permission-denied');
  // Um dispositivo pertence somente à última pessoa que autorizou esse token.
  await c.collection('pushTokens').doc(hash(token)).set({ token, uid: a.uid, aptoId: a.token.aptoId, atualizadoEmMs: Date.now() });
  return {ok: true};
});

export const removerTokenPush = onCall(op, async req => {
  const c = condo(), a = req.auth, token = req.data?.token;
  if (ambiente() === 'local') erro('NAO_PERMITIDO', 'Push indisponível nos emuladores.', 'permission-denied');
  if (!a || a.token.role !== 'morador' || a.token.condoId !== 'vision' || a.token.tabletId || a.token.tabletSessaoId)
    erro('NAO_PERMITIDO', 'Sessão inválida.', 'permission-denied');
  if (!tokenValido(token)) erro('DADOS_INVALIDOS', 'Token inválido.', 'invalid-argument');
  const ref = c.collection('pushTokens').doc(hash(token));
  await c.firestore.runTransaction(async tx => { const d = await tx.get(ref); if (d.data()?.uid === a.uid) tx.delete(ref); });
  return {ok: true};
});

export const enviarAvisoPush = onDocumentCreated({ ...op, document: 'condominios/vision/avisos/{id}' }, async event => {
  // Jamais chamar FCM a partir dos emuladores.
  const c = condo();
  if (ambiente() === 'local') return;
  const apto = event.data?.data()?.aptoId;
  if (!aptoValido(apto)) return;
  const apartamento = await c.collection('apartamentos').doc(apto).get();
  if (!aptoPermitido(apartamento.data())) return;
  const tokens = await c.collection('pushTokens').where('aptoId', '==', apto).get();
  for (const item of tokens.docs) {
    const dado = item.data();
    if (!tokenValido(dado.token) || typeof dado.uid !== 'string' || dado.uid.includes('/')) continue;
    const morador = await c.collection('moradores').doc(dado.uid).get();
    if (morador.data()?.ativo !== true || morador.data()?.aptoId !== apto) continue;
    try {
      await getMessaging(app()).send({ token: dado.token, notification: { title: 'Lavanderon', body: 'Você tem um novo aviso. Abra o aplicativo para conferir.' }, webpush: { notification: { tag: `aviso-${hash(event.params.id)}` } } });
    } catch (e) {
      const codigo = (e as {code?: string}).code;
      if (codigo !== 'messaging/registration-token-not-registered' && codigo !== 'messaging/invalid-registration-token') throw e;
      // Não apagar uma inscrição que tenha sido renovada enquanto enviávamos.
      await c.firestore.runTransaction(async tx => { const atual = await tx.get(item.ref); if (atual.data()?.atualizadoEmMs === dado.atualizadoEmMs && atual.data()?.uid === dado.uid) tx.delete(item.ref); });
    }
  }
});
