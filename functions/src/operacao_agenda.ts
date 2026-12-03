import { DocumentData, DocumentSnapshot, FieldValue, Timestamp, Transaction } from 'firebase-admin/firestore';
import { condo, horario, partes } from './comum';

export const horaMs = 3600000;
export const minutoMs = 60000;
export const diaMs = 24 * horaMs;
export const timestamp = (ms: number) => Timestamp.fromMillis(ms);

export function fimDoBloqueio(agora: number, regras?: DocumentData) {
  const hoje = partes(agora);
  const amanha = partes(agora + diaMs).data;
  const lerHora = (valor: unknown, padrao: number) =>
    typeof valor === 'string' && /^(?:[01]\d|2[0-3]):00$/.test(valor) ? Number(valor.slice(0, 2)) : padrao;
  const inicio = lerHora(regras?.bloqueioNoturnoDe, 20);
  const fim = lerHora(regras?.bloqueioNoturnoAte, 8);
  return horario(amanha, hoje.hora >= inicio ? fim : 0);
}

export function slotsDaReserva(r: DocumentData) {
  const slots: { dia: string; sufixo: string }[] = [];
  for (let t = r.inicio.toMillis(); t < r.fim.toMillis(); t += horaMs) {
    const { data, hora } = partes(t);
    slots.push({ dia: data, sufixo: String(hora).padStart(2, '0') + '00' });
  }
  return slots;
}

type DadosSlot = { reservaId: string; aptoId: string; status: string };

export async function agendaOperacional(
  tx: Transaction,
  c: ReturnType<typeof condo>,
  reservas: DocumentSnapshot[],
) {
  const dias = new Set(reservas.flatMap(r => slotsDaReserva(r.data()!).map(s => s.dia)));
  const refs = [...dias].map(dia => c.collection('agendas').doc(dia));
  const snapshots = refs.length ? await tx.getAll(...refs) : [];
  const mapas = new Map(snapshots.map(snap => [
    snap.id,
    {
      ...snap.data(),
      data: snap.id,
      slots: { ...snap.data()?.slots } as Record<string, DadosSlot>,
    },
  ]));
  const alterados = new Set<string>();
  function livre(maquinaId: string, r: DocumentData) {
    return slotsDaReserva(r).every(s => !mapas.get(s.dia)?.slots[maquinaId + '_' + s.sufixo]);
  }
  function liberar(reservaId: string, r: DocumentData) {
    for (const s of slotsDaReserva(r)) {
      const mapa = mapas.get(s.dia);
      const chave = r.maquinaId + '_' + s.sufixo;
      if (mapa?.slots[chave]?.reservaId !== reservaId) continue;
      delete mapa.slots[chave];
      alterados.add(s.dia);
    }
  }
  function ocupar(reservaId: string, maquinaId: string, r: DocumentData, status: string) {
    for (const s of slotsDaReserva(r)) {
      mapas.get(s.dia)!.slots[maquinaId + '_' + s.sufixo] = { reservaId, aptoId: r.aptoId, status };
      alterados.add(s.dia);
    }
  }
  function gravar() {
    for (const dia of alterados) {
      tx.set(c.collection('agendas').doc(dia), {
        ...mapas.get(dia)!,
        atualizadoEm: FieldValue.serverTimestamp(),
      });
    }
  }
  return { livre, liberar, ocupar, gravar };
}
