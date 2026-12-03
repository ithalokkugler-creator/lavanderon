import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:lavanderon/data/demo/demo_lavanderon_repository.dart';
import 'package:lavanderon/data/nuvem/nuvem_lavanderon_repository.dart';
import 'package:lavanderon/domain/models/models.dart';

/// Dois aparelhos que reaplicam as mesmas ações, com a rotina por minuto
/// rodando em momentos diferentes, precisam chegar ao mesmo estado.
void main() {
  setUpAll(() => initializeDateFormatting('pt_BR'));

  final ancora = DateTime(2026, 12, 3, 10, 0);

  (DemoLavanderonRepository, RelogioNuvem) aparelho() {
    final r = RelogioNuvem(ancora)..fixo = ancora;
    final m = DemoLavanderonRepository(relogio: r, autoTick: false)
      ..idsDeterministicos = true;
    return (m, r);
  }

  Future<Object?> aplicar(DemoLavanderonRepository m, RelogioNuvem r, int seq,
      DateTime t, Future<Object?> Function() f) async {
    final antes = r.fixo;
    r.fixo = t;
    m.escopoAcao = 'q$seq';
    final saida = f();
    m.escopoAcao = null;
    r.fixo = antes;
    try {
      return await saida;
    } catch (e) {
      return e;
    }
  }

  Future<String> estado(DemoLavanderonRepository m) async {
    final ms = await m.moradores().first;
    final todas = <String>[];
    for (final apto in ms.map((x) => x.aptoId).toSet()) {
      final rs = await m.reservasDoApto(apto).first;
      todas.addAll(rs.map((r) => '${r.id}:${r.maquinaId}:${r.status.name}'));
    }
    todas.sort();
    return todas.join('\n');
  }

  test('mesmas ações → mesmo estado, mesmo com ticks intercalados', () async {
    final (a, ra) = aparelho();
    final (b, rb) = aparelho();
    final maria = (await a.moradores().first).firstWhere((x) => x.aptoId == '302');
    final ana = (await a.moradores().first).firstWhere((x) => x.aptoId == '105');
    final inicio = DateTime(2026, 12, 3, 14);

    final acoes = <(DateTime, Future<Object?> Function(DemoLavanderonRepository))>[
      (DateTime(2026, 12, 3, 10, 5), (m) => m.reservar(quem: maria, inicio: inicio, tipo: TipoMaquina.lavadora, maquinaId: 'lav2')),
      // Ana tenta a MESMA máquina e horário: tem que falhar nos dois aparelhos.
      (DateTime(2026, 12, 3, 10, 5, 2), (m) => m.reservar(quem: ana, inicio: inicio, tipo: TipoMaquina.lavadora, maquinaId: 'lav2')),
      (DateTime(2026, 12, 3, 11, 40), (m) => m.reservar(quem: ana, inicio: inicio, tipo: TipoMaquina.lavadora)),
    ];

    // Aparelho A: ao vivo, a rotina roda entre uma ação e outra.
    final saidasA = <Object?>[];
    for (var i = 0; i < acoes.length; i++) {
      final (t, f) = acoes[i];
      ra.fixo = t.subtract(const Duration(seconds: 31));
      await a.estatisticas(); // força a rotina por minuto até ali
      saidasA.add(await aplicar(a, ra, i + 1, t, () => f(a)));
    }
    // Aparelho B: abre depois e reaplica tudo de uma vez.
    final saidasB = <Object?>[];
    for (var i = 0; i < acoes.length; i++) {
      final (t, f) = acoes[i];
      saidasB.add(await aplicar(b, rb, i + 1, t, () => f(b)));
    }
    final fim = DateTime(2026, 12, 3, 16);
    ra.fixo = fim;
    rb.fixo = fim;

    expect(saidasA[0], isA<Reserva>());
    expect(saidasA[1], isNot(isA<Reserva>()), reason: 'conflito tem que falhar');
    expect(saidasB[1], isNot(isA<Reserva>()));
    expect((saidasA[2] as Reserva).id, (saidasB[2] as Reserva).id);
    expect(await estado(a), await estado(b));
  });
}
