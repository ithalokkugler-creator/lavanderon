import '../../core/formatos.dart';
import '../../domain/models/models.dart';
import 'estado_demo.dart';

/// Movimento dos últimos 30 dias na demonstração. O exemplo tem perto de 12
/// usos por dia no passado e mais de 40 hoje; nas estatísticas isso parecia
/// defeito. Aqui os dias passados ganham os usos que faltam.
///
/// Só a demonstração chama isto. O exemplo da nuvem reaplica a fila de ações
/// e precisa nascer sempre igual em todo aparelho, então não muda.
void completarHistoricoDemo(EstadoDemo e) {
  final agora = e.relogio.inicio;
  final hoje = inicioDoDia(agora);
  final ocupados = {
    for (final r in e.reservas.values)
      for (var t = r.inicio; t.isBefore(r.fim); t = t.add(const Duration(hours: 1))) (r.maquinaId, t),
  };
  // Quem tem papel na demonstração fica com o histórico combinado.
  const personagens = {'302', '410', '105', '205', '612', '101', '508'};
  final aptos = e.apartamentos.where((a) => a.existe && a.ativo && a.moradoresNomes.isNotEmpty && !personagens.contains(a.id)).toList();
  if (aptos.isEmpty) return;

  var n = 0;
  for (var dia = -29; dia <= -1; dia++) {
    final d0 = dataComo(hoje, hoje.year, hoje.month, hoje.day + dia);
    final fimDeSemana = d0.weekday >= DateTime.saturday;
    for (final m in e.maquinas.values) {
      // A mesma quantidade para todas: a "menos usada" continua a mesma.
      final horas = [..._noite, if (fimDeSemana) ..._manha];
      var faltam = fimDeSemana ? 3 : 2;
      for (var i = 0; i < horas.length + 24 && faltam > 0; i++) {
        final h = i < horas.length ? horas[(i + m.ordem + dia.abs()) % horas.length] : i - horas.length;
        final ini = dataComo(hoje, hoje.year, hoje.month, hoje.day + dia, h);
        if (!ocupados.add((m.id, ini))) continue;
        faltam--;
        n++;
        // Passo primo em relação ao total: passa por todos antes de repetir.
        final apto = aptos[(n * 37) % aptos.length];
        final nome = apto.moradoresNomes.first;
        final checkin = ini.add(Duration(minutes: n % 9));
        final dur = m.cicloMin;
        final fim = ini.add(const Duration(hours: 1));
        final id = 'rh$n';
        e.reservas[id] = Reserva(
          id: id,
          maquinaId: m.id,
          maquinaNome: m.nome,
          tipo: m.tipo,
          aptoId: apto.id,
          criadaPorNome: nome,
          inicio: ini,
          fim: fim,
          status: StatusReserva.concluida,
          origem: OrigemAcao.app,
          checkinEm: checkin,
          cronometro: Cronometro(programa: 'Normal', duracaoMin: dur, iniciadoEm: checkin, terminaEm: checkin.add(Duration(minutes: dur))),
          finalizadaEm: checkin.add(Duration(minutes: dur + n % 11)),
          historico: [
            e.linha('Reserva criada por $nome no app', ini.subtract(const Duration(hours: 20))),
            e.linha('Uso confirmado por $nome no app', checkin),
            e.linha('Uso finalizado por $nome: roupa retirada', checkin.add(Duration(minutes: dur + n % 11))),
          ],
        );
      }
    }
  }
}

const _noite = [19, 20, 21, 18, 22];
const _manha = [10, 9, 14, 16];
