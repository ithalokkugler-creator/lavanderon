import '../core/formatos.dart';
import 'models/models.dart';

/// Como se conta o uso de um apartamento para os limites do síndico (RN-04).
/// O motor e as telas usam estas mesmas funções: o "2 de 3 lavagens" mostrado
/// é exatamente o que barra (ou não) a próxima reserva.
abstract final class UsoLimites {
  /// Reservas que gastam o limite: agendadas, em uso e já usadas. Canceladas
  /// e não comparecimentos não contam.
  static bool conta(Reserva r) =>
      r.ativa || r.status == StatusReserva.concluida;

  /// Reservas de [tipo] do apartamento no dia de [dia].
  static Iterable<Reserva> doDia(
          Iterable<Reserva> reservas, String aptoId, TipoMaquina tipo, DateTime dia) =>
      reservas.where((r) =>
          r.aptoId == aptoId &&
          r.tipo == tipo &&
          mesmoDia(r.inicio, dia) &&
          conta(r));

  /// Reservas de [tipo] na semana de [dia] (segunda a domingo).
  static Iterable<Reserva> daSemana(
      Iterable<Reserva> reservas, String aptoId, TipoMaquina tipo, DateTime dia) {
    final seg = inicioDoDia(dia).subtract(Duration(days: dia.weekday - 1));
    final proxSeg = seg.add(const Duration(days: 7));
    return reservas.where((r) =>
        r.aptoId == aptoId &&
        r.tipo == tipo &&
        !r.inicio.isBefore(seg) &&
        r.inicio.isBefore(proxSeg) &&
        conta(r));
  }

  /// Reservas marcadas que ainda não começaram (dos dois tipos juntos).
  static Iterable<Reserva> futuras(
          Iterable<Reserva> reservas, String aptoId, DateTime agora) =>
      reservas.where((r) =>
          r.aptoId == aptoId &&
          (r.status == StatusReserva.agendada ||
              r.status == StatusReserva.precisaAcao) &&
          r.inicio.isAfter(agora));
}
