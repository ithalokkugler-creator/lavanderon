import { validarSessaoTabletTx } from './tablet';
import { FieldValue, Timestamp } from 'firebase-admin/firestore';
import { onCall } from 'firebase-functions/v2/https';
import { aptoPermitido, condo, erro, horario, partes } from './comum';
const H = 3600000, stamp = (n: number) => Timestamp.fromMillis(n);
const pos = (n: number) => { const p = partes(n); return { ...p, chave: String(p.hora).padStart(2, '0') + '00' }; };
const inicio = (n: number) => { const p = partes(n); return horario(p.data, p.hora); };
const resposta = (id: string, r: any) => ({ reservaId: id, maquinaId: r.maquinaId, maquinaNome: r.maquinaNome, inicioMs: r.inicio.toMillis(), fimMs: r.fim.toMillis(), ...(r.terminoCiclo ? { terminoCicloMs: r.terminoCiclo.toMillis() } : {}) });
const idOk = (x: any) => typeof x === 'string' && /^[\w-]{1,80}$/.test(x);
const dataHora = (d: any, h: any) => { if (typeof d !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(d) || !Number.isInteger(h) || h < 0 || h > 23)
    erro('HORARIO_INVALIDO', 'HorÃ¡rio invÃ¡lido.', 'invalid-argument'); const t = horario(d, h); if (!Number.isFinite(t))
    erro('HORARIO_INVALIDO', 'Data invÃ¡lida.', 'invalid-argument'); return t; };
function acao(nome: string) {
    return onCall({ region: 'southamerica-east1' }, async (req) => {
        const c = condo(), a = req.auth, d = req.data ?? {};
        if (!a || a.token.role !== 'morador' || a.token.condoId !== 'vision' || typeof a.token.aptoId !== 'string' || !/^[1-6](?:0[1-9]|1[0-9]|20)$/.test(a.token.aptoId))
            erro('NAO_PERMITIDO', 'SessÃ£o invÃ¡lida.', 'unauthenticated');
        if (typeof d.chaveIdempotencia !== 'string' || !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(d.chaveIdempotencia))
            erro('NAO_PERMITIDO', 'Chave invÃ¡lida.', 'invalid-argument');
        for (const k of ['reservaId', 'maquinaId', 'lavadoraId', 'secadoraId'])
            if (d[k] !== undefined && !idOk(d[k]))
                erro('NAO_PERMITIDO', 'Identificador invÃ¡lido.', 'invalid-argument');
        if (!['criarReservaCombo', 'usarAgora'].includes(nome) && !idOk(d.reservaId))
            erro('NAO_PERMITIDO', 'Reserva invÃ¡lida.', 'invalid-argument');
        if (d.cancelarCombo !== undefined && typeof d.cancelarCombo !== 'boolean')
            erro('NAO_PERMITIDO', 'OpÃ§Ã£o invÃ¡lida.', 'invalid-argument');
        const aptoId = a.token.aptoId as string, apto = c.collection('apartamentos').doc(aptoId), idem = c.collection('idempotencia').doc(`${aptoId}_${d.chaveIdempotencia.toLowerCase()}`), assinatura = JSON.stringify([nome, ...Object.keys(d).filter(k => k !== 'chaveIdempotencia').sort().map(k => [k, d[k]])]);
        return c.firestore.runTransaction(async (tx) => {
            await validarSessaoTabletTx(tx, a);
            const [p, ap, conf, i, ms, rs, fechamentos] = await Promise.all([tx.get(c.collection('moradores').doc(a.uid)), tx.get(apto), tx.get(c.collection('config').doc('regras')), tx.get(idem), tx.get(c.collection('maquinas')), tx.get(c.collection('reservas').where('aptoId', '==', aptoId)), tx.get(c.collection('fechamentos'))]);
            if (!p.exists || p.data()?.ativo !== true || p.data()?.aptoId !== aptoId || !ap.exists || !aptoPermitido(ap.data()) || ap.data()?.andar !== a.token.andar)
                erro('NAO_PERMITIDO', 'SessÃ£o invÃ¡lida.', 'permission-denied');
            if (ap.data()?.acesso !== 'ativo')
                erro('APTO_SUSPENSO', 'Apartamento suspenso.', 'permission-denied');
            if (i.exists) {
                if (i.data()?.assinatura !== assinatura)
                    erro('NAO_PERMITIDO', 'Chave jÃ¡ utilizada.');
                return i.data()!.resultado;
            }
            const now = Date.now(), regras = conf.data() ?? {};
            const datas = new Set<string>();
            const incluir = (t: number) => { for (let n = 0; n <= 2; n++)
                datas.add(pos(t + n * H).data); };
            incluir(inicio(now));
            const existente = rs.docs.find(x => x.id === d.reservaId)?.data();
            if (existente?.inicio)
                incluir(existente.inicio.toMillis());
            if (nome === 'criarReservaCombo' || nome === 'trocarReserva')
                incluir(dataHora(d.data ?? existente?.data, d.hora ?? existente?.hora));
            if (nome === 'cancelarReserva' && d.cancelarCombo && existente?.comboId)
                for (const x of rs.docs)
                    if (x.data().comboId === existente.comboId)
                        incluir(x.data().inicio.toMillis());
            const ags = await Promise.all([...datas].map(data => tx.get(c.collection('agendas').doc(data))));
            const ag = new Map<string, any>(ags.filter(x => x.exists).map(x => [x.id, { ...x.data(), slots: { ...(x.data()?.slots ?? {}) } }])), alteradas = new Set<string>();
            let tardios = 0;
            const mapa = (data: string) => { if (!ag.has(data))
                ag.set(data, { data, slots: {} }); return ag.get(data); };
            const lista = (ini: number, fim: number) => { const arr: number[] = []; for (let t = ini; t < fim; t += H)
                arr.push(t); return arr; };
            const livre = (m: string, ini: number, fim: number, id?: string) => !fechamentos.docs.some(x => x.data().status === 'ativo' && x.data().inicioMs < fim && (x.data().fimMs === null || x.data().fimMs > ini)) && lista(ini, fim).every(t => { const s = pos(t), v = mapa(s.data).slots[`${m}_${s.chave}`]; return !v || v.reservaId === id; });
            const limpar = (id: string, r: any) => { for (const t of lista(r.inicio.toMillis(), r.fim.toMillis())) {
                const s = pos(t), map = mapa(s.data), k = `${r.maquinaId}_${s.chave}`;
                if (map.slots[k]?.reservaId === id) {
                    delete map.slots[k];
                    alteradas.add(s.data);
                }
            } };
            const ocupar = (id: string, r: any) => { for (const t of lista(r.inicio.toMillis(), r.fim.toMillis())) {
                const s = pos(t);
                mapa(s.data).slots[`${r.maquinaId}_${s.chave}`] = { reservaId: id, aptoId, status: r.status };
                alteradas.add(s.data);
            } };
            const escolher = (tipo: string, ini: number, fim: number, querida?: string, id?: string, fisica = false, preferida?: string) => {
                const disponiveis = ms.docs.filter(m => {
                    const dados = m.data();
                    const estado = dados.estadoAtual;
                    const livreFisicamente = !estado || estado.situacao === 'livre' ||
                        (id !== undefined && estado.reservaId === id);
                    return dados.tipo === tipo && dados.status === 'disponivel' &&
                        (!querida || m.id === querida) && (!fisica || livreFisicamente) &&
                        livre(m.id, ini, fim, id);
                });
                disponiveis.sort((x, y) => Number(y.id === preferida) - Number(x.id === preferida) ||
                    (x.data().usoMes ?? 0) - (y.data().usoMes ?? 0) ||
                    (x.data().ordem ?? 0) - (y.data().ordem ?? 0) || x.id.localeCompare(y.id));
                if (!disponiveis.length)
                    erro('SLOT_OCUPADO', 'NÃ£o hÃ¡ mÃ¡quina disponÃ­vel neste horÃ¡rio.');
                return disponiveis[0];
            };
            const janela = (t: number) => { if (t <= now || t > now + (regras.antecedenciaDias ?? 7) * 86400000)
                erro('HORARIO_INVALIDO', 'HorÃ¡rio fora da janela de reservas.'); };
            const limite = (tipo: string, data: string, exceto?: string, novasFuturas = 1) => {
                const validas = rs.docs.filter(x => x.id !== exceto &&
                    ['agendada', 'emUso', 'em_uso', 'concluida'].includes(x.data().status));
                const diario = validas.filter(x => x.data().data === data && x.data().tipo === tipo).length;
                const futuras = validas.filter(x => x.data().status === 'agendada' &&
                    x.data().inicio?.toMillis() > now).length;
                const maximoDia = tipo === 'lavadora' ? regras.lavagensDia ?? 2 : regras.secagensDia ?? 2;
                if (diario >= maximoDia || futuras + novasFuturas > (regras.futurasMax ?? 6))
                    erro('LIMITE', 'Limite de reservas atingido.');
            };
            const base = (m: any, ini: number, fim: number, status: string) => ({ aptoId, tipo: m.data().tipo, maquinaId: m.id, maquinaNome: m.data().nome, status, data: pos(ini).data, hora: pos(ini).hora, slots: lista(ini, fim).map(t => pos(t).chave), origem: a.token.tabletId ? 'tablet' : 'web', inicio: stamp(ini), fim: stamp(fim), criadaPor: { moradorId: a.uid, nome: p.data()?.nomeExibicao ?? p.data()?.nomeAcesso ?? '' }, criadaEm: FieldValue.serverTimestamp(), atualizadaEm: FieldValue.serverTimestamp() });
            const ref = d.reservaId ? c.collection('reservas').doc(d.reservaId) : null, doc = d.reservaId ? rs.docs.find(x => x.id === d.reservaId) : undefined;
            if (ref && !doc)
                erro('NAO_PERMITIDO', 'Reserva nÃ£o encontrada.', 'permission-denied');
            let out: any;
            if (nome === 'criarReservaCombo') {
                const ini = dataHora(d.data, d.hora), prox = ini + H;
                janela(ini);
                janela(prox);
                limite('lavadora', pos(ini).data, undefined, 2);
                limite('secadora', pos(prox).data, undefined, 2);
                const m1 = escolher('lavadora', ini, prox, d.lavadoraId), m2 = escolher('secadora', prox, prox + H, d.secadoraId), r1 = c.collection('reservas').doc(), r2 = c.collection('reservas').doc(), comboId = c.collection('reservas').doc().id;
                const v1 = { ...base(m1, ini, prox, 'agendada'), comboId }, v2 = { ...base(m2, prox, prox + H, 'agendada'), comboId };
                ocupar(r1.id, v1);
                ocupar(r2.id, v2);
                tx.create(r1, v1);
                tx.create(r2, v2);
                out = { comboId, lavagem: resposta(r1.id, v1), secagem: resposta(r2.id, v2) };
            }
            else if (nome === 'trocarReserva') {
                const r = doc!.data();
                if (!['agendada', 'precisa_acao'].includes(r.status) || r.inicio.toMillis() <= now)
                    erro('NAO_PERMITIDO', 'Reserva nÃ£o pode ser alterada.');
                const ini = dataHora(d.data ?? r.data, d.hora ?? r.hora);
                janela(ini);
                limite(r.tipo, pos(ini).data, doc!.id);
                const m = escolher(r.tipo, ini, ini + H, d.maquinaId, doc!.id, false, r.maquinaId);
                limpar(doc!.id, r);
                const v = { ...r, status: 'agendada', maquinaId: m.id, maquinaNome: m.data().nome, data: pos(ini).data, hora: pos(ini).hora, slots: [pos(ini).chave], inicio: stamp(ini), fim: stamp(ini + H), atualizadaEm: FieldValue.serverTimestamp() };
                ocupar(doc!.id, v);
                tx.set(ref!, v);
                out = resposta(doc!.id, v);
            }
            else if (nome === 'cancelarReserva') {
                const r = doc!.data();
                if (!['agendada', 'precisa_acao'].includes(r.status) || r.inicio.toMillis() <= now)
                    erro('NAO_PERMITIDO', 'Reserva nÃ£o pode ser cancelada.');
                const alvos = d.cancelarCombo && r.comboId ? rs.docs.filter(x => x.data().comboId === r.comboId) : [doc!];
                if (alvos.some(x => !['agendada', 'cancelada', 'precisa_acao'].includes(x.data().status) ||
                    (x.data().status !== 'cancelada' && x.data().inicio.toMillis() <= now)))
                    erro('NAO_PERMITIDO', 'A outra parte do combo jÃ¡ foi iniciada.');
                for (const x of alvos.filter(x => x.data().status !== 'cancelada')) {
                    limpar(x.id, x.data());
                    const tardio = x.data().status === 'agendada' && x.data().inicio.toMillis() - now < 30 * 60000;
                    if (tardio)
                        tardios++;
                    tx.update(x.ref, { status: 'cancelada', motivo: 'cancelamento_morador', cancelamentoTardio: tardio, atualizadaEm: FieldValue.serverTimestamp() });
                }
                out = resposta(doc!.id, r);
            }
            else if (nome === 'usarAgora' || nome === 'confirmarUso') {
                const r = doc?.data();
                if (r && r.status !== 'agendada')
                    erro('NAO_PERMITIDO', 'Reserva nÃ£o pode ser confirmada.');
                if (!r && !['lavadora', 'secadora'].includes(d.tipo))
                    erro('NAO_PERMITIDO', 'Tipo invÃ¡lido.', 'invalid-argument');
                if (r && now >= r.inicio.toMillis() + (regras.toleranciaMin ?? 15) * 60000)
                    erro('FORA_JANELA_CHECKIN', 'Prazo para confirmaÃ§Ã£o encerrado.');
                const ini = r && now >= r.inicio.toMillis() ? r.inicio.toMillis() : inicio(now);
                const tipo = r?.tipo ?? d.tipo;
                const maquinaPadrao = ms.docs.find(x => x.id === (d.maquinaId ?? r?.maquinaId));
                const defaultMin = maquinaPadrao?.data().cicloMin ?? (tipo === 'lavadora' ? 45 : 60);
                const min = d.duracaoMin ?? defaultMin;
                if (!Number.isInteger(min) || min < 1 || min > 240)
                    erro('NAO_PERMITIDO', 'DuraÃ§Ã£o invÃ¡lida.', 'invalid-argument');
                const termina = now + min * 60000;
                const count = Math.max(1, Math.ceil((termina - ini) / H));
                if (count > 2)
                    erro('CRONOMETRO_EXCEDE', 'O ciclo ultrapassa dois horÃ¡rios.');
                const fim = ini + count * H;
                if (!r || pos(ini).data !== r.data)
                    limite(tipo, pos(ini).data, doc?.id, 0);
                const desejada = r && now >= r.inicio.toMillis() ? r.maquinaId : d.maquinaId;
                const m = escolher(tipo, ini, fim, desejada, doc?.id, true, r?.maquinaId);
                const rr = ref ?? c.collection('reservas').doc();
                if (r)
                    limpar(rr.id, r);
                const v = { ...(r ?? base(m, ini, fim, 'em_uso')), maquinaId: m.id, maquinaNome: m.data().nome, data: pos(ini).data, hora: pos(ini).hora, slots: lista(ini, fim).map(t => pos(t).chave), inicio: stamp(ini), fim: stamp(fim), status: 'em_uso', terminoCiclo: stamp(termina), checkinEm: stamp(now), usoImediato: !r, atualizadaEm: FieldValue.serverTimestamp() };
                ocupar(rr.id, v);
                tx.set(rr, v);
                tx.update(m.ref, { estadoAtual: { situacao: 'em_uso', reservaId: rr.id, terminoCiclo: stamp(termina) }, usoMes: FieldValue.increment(1) });
                out = resposta(rr.id, v);
            }
            else if (nome === 'ajustarCronometro') {
                const r = doc!.data();
                if (r.status !== 'em_uso' || !r.terminoCiclo || r.fim.toMillis() <= now)
                    erro('NAO_PERMITIDO', 'CronÃ´metro indisponÃ­vel.');
                if ((d.deltaMin === undefined) === (d.restanteMin === undefined) || (d.deltaMin !== undefined && !Number.isInteger(d.deltaMin)) || (d.restanteMin !== undefined && (!Number.isInteger(d.restanteMin) || d.restanteMin < 1)))
                    erro('NAO_PERMITIDO', 'Ajuste invÃ¡lido.', 'invalid-argument');
                const termina = d.restanteMin !== undefined
                    ? now + d.restanteMin * 60000
                    : r.terminoCiclo.toMillis() + d.deltaMin * 60000;
                const ini = r.inicio.toMillis();
                const count = Math.max(1, Math.ceil((termina - ini) / H));
                if (termina <= now || count > 2)
                    erro('CRONOMETRO_EXCEDE', 'TÃ©rmino invÃ¡lido ou acima de dois horÃ¡rios.');
                const fim = ini + count * H;
                if (!livre(r.maquinaId, ini, fim, doc!.id))
                    erro('SLOT_OCUPADO', 'HorÃ¡rio adicional ocupado.');
                const m = ms.docs.find(x => x.id === r.maquinaId);
                if (!m || m.data().estadoAtual?.reservaId !== doc!.id)
                    erro('MAQUINA_INDISPONIVEL', 'MÃ¡quina nÃ£o vinculada Ã  reserva.');
                limpar(doc!.id, r);
                const v = { ...r, fim: stamp(fim), slots: lista(ini, fim).map(t => pos(t).chave), terminoCiclo: stamp(termina), cronometroAjustado: true, roupaPronta: false, atualizadaEm: FieldValue.serverTimestamp() };
                ocupar(doc!.id, v);
                tx.set(ref!, v);
                tx.update(m.ref, { estadoAtual: { situacao: 'em_uso', reservaId: doc!.id, terminoCiclo: stamp(termina) } });
                out = resposta(doc!.id, v);
            }
            else {
                const r = doc!.data(), m = ms.docs.find(x => x.id === r.maquinaId);
                if (!['em_uso', 'concluida'].includes(r.status) || !m || m.data().estadoAtual?.reservaId !== doc!.id)
                    erro('NAO_PERMITIDO', 'Uso nÃ£o pode ser finalizado.');
                limpar(doc!.id, r);
                const v = { ...r, status: 'concluida', retiradaEm: stamp(now), atualizadaEm: FieldValue.serverTimestamp() };
                tx.set(ref!, v);
                tx.update(m.ref, { estadoAtual: { situacao: 'livre' } });
                out = resposta(doc!.id, v);
            }
            for (const data of alteradas)
                tx.set(c.collection('agendas').doc(data), { ...mapa(data), atualizadoEm: FieldValue.serverTimestamp() });
            tx.create(idem, { assinatura, resultado: out, criadaEm: FieldValue.serverTimestamp() });
            tx.update(apto, { controleReservas: FieldValue.increment(1), ...(tardios ? { cancelamentosTardios: FieldValue.increment(tardios) } : {}) });
            return out;
        });
    });
}
export const criarReservaCombo = acao('criarReservaCombo');
export const trocarReserva = acao('trocarReserva');
export const cancelarReserva = acao('cancelarReserva');
export const usarAgora = acao('usarAgora');
export const confirmarUso = acao('confirmarUso');
export const ajustarCronometro = acao('ajustarCronometro');
export const finalizarUso = acao('finalizarUso');
