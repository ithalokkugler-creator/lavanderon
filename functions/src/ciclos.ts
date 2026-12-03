import { FieldValue, Timestamp } from 'firebase-admin/firestore';
import { onCall } from 'firebase-functions/v2/https';
import { onSchedule } from 'firebase-functions/v2/scheduler';
import { condo, local, partes } from './comum';
// Cada reserva é revalidada numa transação; não aceita relógio do chamador.
async function processarCiclos() {
    const c = condo();
    const agora = Date.now();
    const reservas = c.collection('reservas');
    const [iniciadas, comHorarioVencido, configuracao] = await Promise.all([
        reservas.where('status', '==', 'em_uso').get(),
        reservas.where('status', 'in', ['agendada', 'precisa_acao']).where('inicio', '<=', Timestamp.fromMillis(agora)).get(),
        c.collection('config').doc('regras').get(),
    ]);
    const tolerancia = (configuracao.data()?.toleranciaMin ?? 15) * 60000;
    const candidatos = [...iniciadas.docs, ...comHorarioVencido.docs].filter(doc => {
        const reserva = doc.data();
        if (reserva.status === 'agendada' || reserva.status === 'precisa_acao')
            return reserva.inicio?.toMillis() + (reserva.status === 'agendada' ? tolerancia : 0) <= agora;
        return (!reserva.roupaPronta && reserva.terminoCiclo?.toMillis() <= agora) ||
            reserva.fim?.toMillis() <= agora;
    });
    let alteradas = 0;
    for (const candidato of candidatos) {
        const mudou = await c.firestore.runTransaction(async (tx) => {
            const r = await tx.get(candidato.ref);
            if (!r.exists)
                return false;
            const v = r.data()!, agora = Date.now();
            const config = await tx.get(c.collection('config').doc('regras'));
            const pendente = v.status === 'precisa_acao' && v.inicio?.toMillis() <= agora;
            const noShow = v.status === 'agendada' && v.inicio?.toMillis() + (config.data()?.toleranciaMin ?? 15) * 60000 <= agora;
            const pronto = v.status === 'em_uso' && !v.roupaPronta && v.terminoCiclo?.toMillis() <= agora;
            const terminouSlot = v.status === 'em_uso' && v.fim?.toMillis() <= agora;
            if (!noShow && !pendente && !pronto && !terminouSlot)
                return false;
            const maquina = c.collection('maquinas').doc(v.maquinaId);
            const aviso = c.collection('avisos').doc((pronto ? 'roupa-pronta-' : 'falta-') + r.id);
            const [m, avisoAtual] = await Promise.all([tx.get(maquina), pronto || noShow ? tx.get(aviso) : null]);
            const porDia = new Map<string, string[]>();
            if (noShow || terminouSlot) {
                for (let t = v.inicio.toMillis(); t < v.fim.toMillis(); t += 3600000) {
                    const p = partes(t), chave = `${v.maquinaId}_${String(p.hora).padStart(2, '0')}00`;
                    porDia.set(p.data, [...(porDia.get(p.data) ?? []), chave]);
                }
            }
            const agendas = await Promise.all([...porDia.keys()].map(data => tx.get(c.collection('agendas').doc(data))));
            for (const ag of agendas) {
                if (!ag.exists)
                    continue;
                const dados = ag.data()!, slots = { ...(dados.slots ?? {}) };
                for (const chave of porDia.get(ag.id) ?? [])
                    if (slots[chave]?.reservaId === r.id)
                        delete slots[chave];
                tx.set(ag.ref, { ...dados, slots, atualizadoEm: FieldValue.serverTimestamp() });
            }
            if (pendente) tx.update(r.ref, {status:'cancelada', motivo:'maquina_indisponivel', atualizadaEm:FieldValue.serverTimestamp()});
            else if (noShow)
                tx.update(r.ref, { status: 'nao_compareceu', motivo: 'sem_confirmacao', atualizadaEm: FieldValue.serverTimestamp() });
            else {
                const changes: any = { atualizadaEm: FieldValue.serverTimestamp() };
                if (terminouSlot)
                    changes.status = 'concluida';
                if (pronto)
                    changes.roupaPronta = true;
                tx.update(r.ref, changes);
                if (pronto && m.exists && m.data()?.estadoAtual?.reservaId === r.id)
                    tx.update(maquina, { estadoAtual: { situacao: 'aguardando_retirada', reservaId: r.id, terminoCiclo: v.terminoCiclo } });
            }
            if ((pronto || noShow) && !avisoAtual?.exists) {
                tx.create(aviso, {
                    aptoId: v.aptoId, criadoEmMs: agora,
                    titulo: pronto ? 'Roupa pronta' : 'Reserva sem check-in',
                    texto: pronto
                        ? 'O ciclo terminou em ' + v.maquinaNome + '. Retire suas roupas quando puder.'
                        : 'Seu horário em ' + v.maquinaNome + ' foi liberado por falta de check-in.',
                });
            }
            return true;
        });
        if (mudou)
            alteradas++;
    }
    const maquinas = await c.collection('maquinas').get();
    for (const m of maquinas.docs) {
        const v = m.data();
        const venceuBloqueio = v.status === 'bloqueada' && typeof v.bloqueadaAteMs === 'number' && v.bloqueadaAteMs <= agora;
        const venceuOcupacao = v.estadoAtual?.situacao === 'ocupada_sem_registro' && v.estadoAtual.terminoCiclo?.toMillis() <= agora;
        if (!venceuBloqueio && !venceuOcupacao) continue;
        await c.firestore.runTransaction(async tx => {
            const atual = (await tx.get(m.ref)).data();
            if (!atual) return;
            const changes: FirebaseFirestore.DocumentData = {};
            if (atual.status === 'bloqueada' && typeof atual.bloqueadaAteMs === 'number' && atual.bloqueadaAteMs <= agora) {
                Object.assign(changes, { status: 'disponivel', bloqueadaAteMs: null, motivo: '', ocorrenciaBloqueioId: null });
            }
            if (atual.estadoAtual?.situacao === 'ocupada_sem_registro' && atual.estadoAtual.terminoCiclo?.toMillis() <= agora) {
                changes.estadoAtual = { situacao: 'livre' };
            }
            if (Object.keys(changes).length) tx.update(m.ref, changes);
        });
    }
    return { processadas: alteradas };

}
export const processarCiclosLocal = onCall({ region: 'southamerica-east1' }, async () => {
    local();
    return processarCiclos();
});
export const processarCiclosAgendado = onSchedule({ region: 'southamerica-east1', schedule: '* * * * *', timeZone: 'America/Sao_Paulo' }, async () => {
    await processarCiclos();
});

