import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:lavanderon/data/demo/demo_lavanderon_repository.dart';
import 'package:lavanderon/data/demo/foto_estado.dart';
import 'package:lavanderon/data/nuvem/acoes_fila.dart';
import 'package:lavanderon/data/nuvem/nuvem_lavanderon_repository.dart';
import 'package:lavanderon/domain/app_erro.dart';
import 'package:lavanderon/domain/models/models.dart';

import 'util_aparelho.dart';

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

  // 31/12/2026 é quinta: a semana (segunda a domingo) começa num ano e
  // termina no outro, e os usos passam da meia-noite.
  test('virada do ano: três aparelhos chegam ao mesmo estado', () async {
    final ini = DateTime.utc(2026, 12, 31, 22); // a fila guarda a hora do condomínio em UTC
    DateTime em(int dia, int h, [int m = 0]) => DateTime.utc(2026, 12, dia, h, m); // dia 32 = 01/01
    final a = Aparelho(ini);
    String id(String nome) => a.e.moradores.firstWhere((m) => m.nome == nome).id;
    Map<String, dynamic> lavar(String quem, DateTime t, String? maq, [int min = 45]) =>
        {'quem': id(quem), 'inicio': dataParaFila(t), 'tipo': 'lavadora', 'maquinaId': maq, 'origem': 'app', 'duracaoMin': min};
    final regras = const ConfigRegras().copyWith(lavagensSemana: 2, lavagensDia: 2, futurasMax: 6);

    final fila = <Acao>[];
    final saidas = <Object?>[];
    Future<Object?> fazer(DateTime t, String tipo, Map<String, dynamic> dados) async {
      // O aparelho A fica aberto: roda a rotina a cada minuto até a ação.
      for (var m = a.relogio.fixo!.add(const Duration(minutes: 1)); m.isBefore(t); m = m.add(const Duration(minutes: 1))) {
        await a.andar(m);
      }
      fila.add((t, tipo, dados));
      final s = await a.aplicar(fila.length, fila.last);
      saidas.add(s);
      return s;
    }

    Reserva de(String apto, DateTime t) => a.e.reservas.values.singleWhere((r) => r.aptoId == apto && r.inicio == t);

    await fazer(ini, 'inicializar', {'definicao': condominio(regras).toMap()});
    final maqs = a.e.maquinas.values.where((m) => m.tipo == TipoMaquina.lavadora).map((m) => m.id).toList();
    // Ciclo de 90 min às 23:00: ocupa também a primeira hora do ano.
    expect(await fazer(em(31, 22, 5), 'reservar', lavar('Edu', em(31, 23), maqs[1], 90)), isA<Reserva>());
    expect(await fazer(em(31, 22, 6), 'reservar', lavar('Caio', em(32, 0), maqs[1])), isA<AppErro>(), reason: 'ainda em uso na virada');
    expect(await fazer(em(31, 22, 7), 'reservar', lavar('Ana', em(31, 23), maqs[0])), isA<Reserva>());
    expect(await fazer(em(31, 22, 8), 'reservar', lavar('Dora', em(32, 0), maqs[0])), isA<Reserva>());
    await fazer(em(31, 23, 1), 'confirmarUso', {'reservaId': de('A-201', em(31, 23)).id, 'quem': id('Edu'), 'duracaoMin': 90, 'origem': 'app'});
    await fazer(em(31, 23, 2), 'confirmarUso', {'reservaId': de('A-101', em(31, 23)).id, 'quem': id('Ana'), 'duracaoMin': 45, 'origem': 'app'});
    final fotoNaVirada = fila.length;
    // Já em 2027, na mesma semana: o 101 usou 1 de 2 em 2026.
    expect(await fazer(em(32, 0, 1), 'reservar', lavar('Beto', em(33, 10), null)), isA<Reserva>());
    expect(await fazer(em(32, 0, 2), 'reservar', lavar('Beto', em(34, 10), null)), isA<AppErro>(), reason: 'limite da semana atravessa o ano');
    expect(await fazer(em(32, 0, 3), 'reservar', lavar('Beto', em(35, 10), null)), isA<Reserva>(), reason: 'segunda, 04/01: semana nova');
    // A Dora (103) não apareceu à meia-noite: a vaga dela abre às 00:15.
    expect(await fazer(em(32, 0, 20), 'reservar', lavar('Fê', em(32, 1), null)), isA<Reserva>());
    final fim = em(32, 2);
    for (var m = em(32, 0, 21); !m.isAfter(fim); m = m.add(const Duration(minutes: 1))) {
      await a.andar(m);
    }

    expect(de('A-201', em(31, 23)).status, StatusReserva.concluida);
    expect(de('A-201', em(31, 23)).cronometro!.terminaEm, DateTime.utc(2027, 1, 1, 0, 31));
    expect(de('A-103', em(32, 0)).status, StatusReserva.naoCompareceu);
    expect(de('A-101', em(33, 10)).inicio, DateTime.utc(2027, 1, 2, 10));

    // B estava fechado e só abriu depois: recebe a fila de uma vez.
    final b = Aparelho(ini);
    for (final (i, x) in fila.indexed) {
      final s = await b.aplicar(i + 1, x);
      expect(s is AppErro, saidas[i] is AppErro, reason: 'ação ${i + 1} ${x.$2}');
    }
    await b.andar(fim);
    expect(b.foto, a.foto);

    // C abriu em 2027 pela foto gravada em 2026.
    final velho = Aparelho(ini);
    for (var i = 0; i < fotoNaVirada; i++) {
      await velho.aplicar(i + 1, fila[i]);
    }
    final c = Aparelho(ini);
    estadoDeMapa(c.e, jsonDecode(velho.foto) as Map<String, dynamic>);
    for (var i = fotoNaVirada; i < fila.length; i++) {
      await c.aplicar(i + 1, fila[i]);
    }
    await c.andar(fim);
    expect(c.foto, a.foto);
  });
}
