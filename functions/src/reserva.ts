import { validarSessaoTabletTx } from './tablet';
import { Timestamp, FieldValue } from 'firebase-admin/firestore';
import { onCall } from 'firebase-functions/v2/https';
import { aptoPermitido, condo, erro, horario } from './comum';

export const criarReserva = onCall({ region: 'southamerica-east1' }, async req => {
  const c = condo();
  const auth = req.auth;
  const d = req.data ?? {};
  if (!auth || auth.token.role !== 'morador' || auth.token.condoId !== 'vision' ||
      typeof auth.token.aptoId !== 'string' ||
      !/^[1-6](?:0[1-9]|1[0-9]|20)$/.test(auth.token.aptoId)) {
    erro('NAO_PERMITIDO', 'Sessão inválida.', 'unauthenticated');
  }
  const { data, hora, tipo, maquinaId, chaveIdempotencia } = d;
  const dataValida = typeof data === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(data);
  const horaValida = Number.isInteger(hora) && hora >= 0 && hora <= 23;
  const tipoValido = ['lavadora', 'secadora'].includes(tipo);
  const maquinaValida = maquinaId === undefined ||
    (typeof maquinaId === 'string' && /^[a-zA-Z0-9_-]{1,80}$/.test(maquinaId));
  const uuidValido = typeof chaveIdempotencia === 'string' &&
    /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(chaveIdempotencia);
  if (!dataValida || !horaValida || !tipoValido || !maquinaValida || !uuidValido) {
    erro('HORARIO_INVALIDO', 'Dados da reserva inválidos.', 'invalid-argument');
  }
  const inicioMs = horario(data, hora);
  if (!Number.isFinite(inicioMs)) erro('HORARIO_INVALIDO', 'Data ou horário inválido.', 'invalid-argument');
  const fimMs = inicioMs + 3600000;
  const aptoId = auth.token.aptoId;
  const pessoa = c.collection('moradores').doc(auth.uid);
  const apto = c.collection('apartamentos').doc(aptoId);
  const config = c.collection('config').doc('regras');
  const agenda = c.collection('agendas').doc(data);
  const idem = c.collection('idempotencia').doc(`${aptoId}_${chaveIdempotencia.toLowerCase()}`);
  const reserva = c.collection('reservas').doc();

  return c.firestore.runTransaction(async tx => {
    await validarSessaoTabletTx(tx, auth);
    const [p, a, conf, ag, i, maq, rs, fechamentos] = await Promise.all([
      tx.get(pessoa), tx.get(apto), tx.get(config), tx.get(agenda), tx.get(idem),
      tx.get(c.collection('maquinas').where('tipo', '==', tipo)),
      tx.get(c.collection('reservas').where('aptoId', '==', aptoId)), tx.get(c.collection('fechamentos')),
    ]);
    if (!p.exists || p.data()?.ativo !== true || p.data()?.aptoId !== aptoId ||
        !a.exists || !aptoPermitido(a.data()) || a.data()?.andar !== auth.token.andar) {
      erro('NAO_PERMITIDO', 'Sessão inválida.', 'permission-denied');
    }
    if (a.data()?.acesso !== 'ativo') {
      erro('APTO_SUSPENSO', 'O acesso deste apartamento está suspenso.', 'permission-denied');
    }
    const assinatura = JSON.stringify([data, hora, tipo, maquinaId ?? null]);
    if (i.exists) {
      if (i.data()?.assinatura !== assinatura) {
        erro('NAO_PERMITIDO', 'Chave de idempotência já usada para outra reserva.');
      }
      return i.data()!.resultado;
    }
    const agora = Date.now();
    if (fechamentos.docs.some(x => x.data().status === 'ativo' && x.data().inicioMs < fimMs && (x.data().fimMs === null || x.data().fimMs > inicioMs))) erro('LAVANDERIA_FECHADA', 'Lavanderia fechada neste horário.');
    const regras = conf.data() ?? {};
    if (inicioMs <= agora || inicioMs > agora + (regras.antecedenciaDias ?? 7) * 86400000) {
      erro('HORARIO_INVALIDO', 'Horário fora da janela de reservas.');
    }
    const validas = rs.docs.map(x => x.data()).filter(x =>
      ['agendada', 'emUso', 'em_uso', 'concluida'].includes(x.status));
    const diario = validas.filter(x => x.data === data && x.tipo === tipo).length;
    const futuras = validas.filter(x => x.status === 'agendada' && x.inicio?.toMillis() > agora).length;
    const limiteDiario = tipo === 'lavadora' ? regras.lavagensDia ?? 2 : regras.secagensDia ?? 2;
    if (diario >= limiteDiario || futuras >= (regras.futurasMax ?? 6)) {
      erro('LIMITE', 'Limite de reservas atingido.');
    }
    const slots = ag.data()?.slots ?? {};
    const sufixo = `_${String(hora).padStart(2, '0')}00`;
    const disponiveis = maq.docs.filter(m => m.data().status === 'disponivel');
    const selecionada = maquinaId
      ? disponiveis.find(m => m.id === maquinaId)
      : disponiveis.filter(m => !slots[m.id + sufixo]).sort((x, y) =>
        (x.data().usoMes ?? 0) - (y.data().usoMes ?? 0) ||
        (x.data().ordem ?? 0) - (y.data().ordem ?? 0) || x.id.localeCompare(y.id))[0];
    if (!selecionada) {
      erro(maquinaId ? 'MAQUINA_INDISPONIVEL' : 'SLOT_OCUPADO',
        maquinaId ? 'Máquina indisponível ou tipo incorreto.' : 'Não há máquina disponível neste horário.');
    }
    if (slots[selecionada.id + sufixo]) erro('SLOT_OCUPADO', 'Esse horário já foi reservado.');
    const resultado = {
      reservaId: reserva.id, maquinaId: selecionada.id,
      maquinaNome: selecionada.data().nome, inicioMs, fimMs,
    };
    tx.create(reserva, {
      aptoId, tipo, maquinaId: selecionada.id, maquinaNome: selecionada.data().nome,
      status: 'agendada', data, hora, slots: [String(hora).padStart(2, '0') + '00'], origem: auth.token.tabletId ? 'tablet' : 'web',
      inicio: Timestamp.fromMillis(inicioMs), fim: Timestamp.fromMillis(fimMs),
      criadaPor: { moradorId: auth.uid, nome: p.data()?.nomeExibicao ?? p.data()?.nomeAcesso ?? '' },
      criadaEm: FieldValue.serverTimestamp(), atualizadaEm: FieldValue.serverTimestamp(),
    });
    tx.set(agenda, {
      data, atualizadoEm: FieldValue.serverTimestamp(),
      slots: { [selecionada.id + sufixo]: { reservaId: reserva.id, aptoId, status: 'agendada' } },
    }, { merge: true });
    tx.create(idem, { assinatura, resultado, criadaEm: FieldValue.serverTimestamp() });
    // Qualquer reserva do apartamento disputa o mesmo documento, mesmo em dias distintos.
    tx.update(apto, { controleReservas: FieldValue.increment(1) });
    return resultado;
  });
});

