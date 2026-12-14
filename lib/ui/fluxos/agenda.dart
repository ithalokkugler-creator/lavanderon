import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/navegador.dart';
import '../../domain/agenda_reserva.dart';
import '../dominio.dart';

/// Baixa o .ics da reserva (no combo, da lavagem e da secagem): ao abrir, a
/// agenda do aparelho guarda o horário com o lembrete.
///
/// Recebe o [ProviderContainer] porque o botão da mensagem "Reservado!" pode
/// ser tocado depois que a tela de reservar já saiu.
Future<void> adicionarAAgenda(ProviderContainer ref, Reserva r) async {
  final repo = ref.read(lavanderonRepositoryProvider);
  final doApto = await repo.reservasDoApto(r.aptoId).first;
  final texto = agendaDasReservas(
    reservaComPar(r, doApto),
    condoId: ref.read(condoAbertoProvider),
    condominio: await repo.condominio().first,
    config: await repo.config().first,
    criadoEm: repo.agoraAtual,
  );
  baixarArquivo(_nome(r.inicio), 'text/calendar', texto);
}

/// Baixa o .ics que toca quando o ciclo em andamento termina.
Future<void> lembrarDeRetirar(ProviderContainer ref, Reserva r) async {
  final repo = ref.read(lavanderonRepositoryProvider);
  final texto = agendaDaRetirada(
    r,
    condoId: ref.read(condoAbertoProvider),
    condominio: await repo.condominio().first,
    criadoEm: repo.agoraAtual,
  );
  baixarArquivo(_nome(r.cronometro!.terminaEm, 'retirar-roupa'), 'text/calendar', texto);
}

String _nome(DateTime d, [String inicio = 'lavanderia']) {
  String dois(int n) => n.toString().padLeft(2, '0');
  return '$inicio-${d.year}-${dois(d.month)}-${dois(d.day)}-${dois(d.hour)}h${dois(d.minute)}.ics';
}
