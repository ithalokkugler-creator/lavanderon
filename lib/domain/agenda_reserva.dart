import '../core/agenda_ics.dart';
import '../core/formatos.dart';
import 'models/models.dart';

/// Arquivo .ics com as [reservas] (duas no combo lavar + secar): o lembrete
/// toca na agenda do aparelho, mesmo com o app fechado.
String agendaDasReservas(
  List<Reserva> reservas, {
  required String condoId,
  required InfoCondominio condominio,
  required ConfigRegras config,
  required DateTime criadoEm,
}) =>
    gerarIcs([
      for (final r in reservas)
        EventoAgenda(
          uid: '${r.id}.$condoId@ciclocerto',
          inicio: instanteReal(r.inicio, condominio.fusoMinutos),
          fim: instanteReal(r.fim, condominio.fusoMinutos),
          titulo:
              '${r.tipo == TipoMaquina.lavadora ? 'Lavar' : 'Secar'} roupa: ${r.maquinaNome}',
          descricao:
              'Confirme o uso no CicloCerto entre ${hora(r.inicio.subtract(Duration(minutes: config.confirmarAntesMin)))} e ${hora(r.limiteConfirmacao(config.toleranciaMin))}. Depois disso o horário é liberado para outros moradores.',
          local: 'Lavanderia, ${condominio.nome}',
        ),
    ], criadoEm: instanteReal(criadoEm, condominio.fusoMinutos));

/// Arquivo .ics que toca quando o ciclo de uma reserva em uso termina.
String agendaDaRetirada(
  Reserva r, {
  required String condoId,
  required InfoCondominio condominio,
  required DateTime criadoEm,
}) {
  final pronta = instanteReal(r.cronometro!.terminaEm, condominio.fusoMinutos);
  return gerarIcs([
    EventoAgenda(
      uid: '${r.id}.retirar.$condoId@ciclocerto',
      inicio: pronta,
      fim: pronta.add(const Duration(minutes: 15)),
      titulo: 'Retirar a roupa: ${r.maquinaNome}',
      descricao: 'O ciclo terminou. Retire a roupa para liberar a máquina.',
      local: 'Lavanderia, ${condominio.nome}',
      lembreteMin: 0,
    ),
  ], criadoEm: instanteReal(criadoEm, condominio.fusoMinutos));
}

/// A reserva e, se for combo, o par dela que ainda está marcado.
List<Reserva> reservaComPar(Reserva r, Iterable<Reserva> doApto) => [
      r,
      if (r.comboId != null)
        ...doApto.where((x) =>
            x.id != r.id &&
            x.comboId == r.comboId &&
            x.status == StatusReserva.agendada),
    ]..sort((a, b) => a.inicio.compareTo(b.inicio));
