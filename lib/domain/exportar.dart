import '../core/csv.dart';
import '../core/formatos.dart';
import 'models/models.dart';

String _data(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

String rotuloStatusReserva(StatusReserva s) => switch (s) {
      StatusReserva.agendada => 'Agendada',
      StatusReserva.emUso => 'Em uso',
      StatusReserva.concluida => 'Concluída',
      StatusReserva.cancelada => 'Cancelada',
      StatusReserva.naoCompareceu => 'Não compareceu',
      StatusReserva.precisaAcao => 'Precisa de ação',
      StatusReserva.interrompida => 'Interrompida',
    };

/// Planilha das reservas, uma por linha, da mais antiga para a mais nova.
String csvReservas(Iterable<Reserva> reservas) {
  final lista = reservas.toList()
    ..sort((a, b) {
      final c = a.inicio.compareTo(b.inicio);
      return c != 0 ? c : a.maquinaNome.compareTo(b.maquinaNome);
    });
  return gerarCsv(const [
    'Data',
    'Início',
    'Fim',
    'Apartamento',
    'Reservada por',
    'Máquina',
    'Tipo',
    'Situação',
    'Uso confirmado às',
    'Ciclo (min)',
    'Feita',
    'Motivo do cancelamento',
  ], [
    for (final r in lista)
      [
        _data(r.inicio),
        hora(r.inicio),
        hora(r.fim),
        r.aptoId,
        r.criadaPorNome,
        r.maquinaNome,
        r.tipo.rotulo,
        rotuloStatusReserva(r.status),
        r.checkinEm == null ? null : hora(r.checkinEm!),
        r.cronometro?.duracaoMin ?? r.duracaoPrevistaMin,
        switch (r.origem) {
          OrigemAcao.app => 'No app',
          OrigemAcao.tablet => 'No tablet',
          OrigemAcao.sindico => 'Pelo síndico',
        },
        r.motivoCancelamento,
      ],
  ]);
}

/// "reservas-vision-2026-11-01-a-2026-11-30.csv"
String nomeArquivoReservas(String condoId, DateTime de, DateTime ate) {
  String iso(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  return 'reservas-$condoId-${iso(de)}-a-${iso(ate)}.csv';
}
