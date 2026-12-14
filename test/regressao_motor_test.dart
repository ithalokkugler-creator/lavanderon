import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:lavanderon/data/demo/versao_regras.dart';
import 'package:lavanderon/data/nuvem/acoes_fila.dart';
import 'package:lavanderon/domain/app_erro.dart';
import 'package:lavanderon/domain/models/models.dart';

import 'util_aparelho.dart';

/// Problemas achados sorteando ações (veja fuzz_motor_test.dart), cada um com
/// o caso mais curto que o mostra.
void main() {
  setUpAll(() => initializeDateFormatting('pt_BR'));

  final ancora = DateTime.utc(2026, 12, 11, 14);
  DateTime as(int h, [int m = 0, int s = 0]) => DateTime.utc(2026, 12, 11, h, m, s);
  int ms(DateTime d) => d.millisecondsSinceEpoch;

  late Aparelho a;
  late int seq;
  Future<Object?> acao(DateTime t, String tipo, Map<String, dynamic> dados) => a.aplicar(++seq, (t, tipo, dados));
  Future<Reserva> reservar(DateTime t, String quem, String maquina, DateTime inicio, {String tipo = 'lavadora'}) async {
    final r = await acao(t, 'reservar', {'quem': quem, 'inicio': dataParaFila(inicio), 'tipo': tipo, 'maquinaId': maquina, 'origem': 'app'});
    return r is Reserva ? r : throw StateError('$r');
  }

  Future<Object?> confirmar(DateTime t, Reserva r, String quem, int min) => acao(
      t, 'confirmarUso', {'reservaId': r.id, 'duracaoMin': min, 'programa': 'Normal', 'quem': quem, 'origem': 'app'});
  Matcher recusa(String codigo) => isA<AppErro>().having((e) => e.codigo, 'codigo', codigo);

  setUp(() async {
    a = Aparelho(ancora);
    seq = 0;
    expect(await acao(ancora, 'inicializar', {
      'definicao': condominio(const ConfigRegras(lavagensDia: 4, secagensDia: 4, lavagensSemana: 9, secagensSemana: 9)).toMap(),
    }), isNull);
  });

  test('o ciclo que termina segundos depois do horário ainda avisa o dono', () async {
    final r = await reservar(as(14), 'mq1.1', 'sec1', as(15), tipo: 'secadora');
    expect(await confirmar(as(15, 0, 25), r, 'mq1.1', 60), isNull);

    await a.andar(as(16));
    expect(a.e.reservas[r.id]!.status, StatusReserva.emUso, reason: 'faltam 25 s de ciclo');
    await a.andar(as(16, 1));
    expect(a.e.reservas[r.id]!.status, StatusReserva.concluida);
    expect(a.e.aguardando['sec1']?.aptoId, 'A-101', reason: 'a roupa ainda está na máquina');
    expect(a.e.avisos.where((x) => x.aptoId == 'A-101' && x.titulo.startsWith('Sua roupa está pronta')), hasLength(1));
  });

  test('confirmar o horário seguinte e ser recusado não encerra o uso anterior', () async {
    final um = await reservar(as(14), 'mq1.1', 'lav1', as(15));
    final dois = await reservar(as(14, 1), 'mq1.1', 'lav1', as(16));
    await reservar(as(14, 2), 'mq1.3', 'lav1', as(17));
    expect(await confirmar(as(15, 2), um, 'mq1.1', 45), isNull);

    expect(await confirmar(as(15, 55), dois, 'mq1.1', 90), recusa('CRONOMETRO_EXCEDE'));
    expect(a.e.reservas[um.id]!.status, StatusReserva.emUso, reason: 'a roupa ainda está lá');
    expect(a.e.aguardando['lav1']?.aptoId, 'A-101');

    expect(await confirmar(as(15, 56), dois, 'mq1.1', 45), isNull);
    expect(a.e.reservas[um.id]!.status, StatusReserva.concluida);
  });

  group('ciclo do horário anterior ainda rodando', () {
    late Reserva antes, depois;
    setUp(() async {
      antes = await reservar(as(14), 'mq1.1', 'lav1', as(15));
      depois = await reservar(as(14, 1), 'mq1.3', 'lav1', as(16));
      expect(await confirmar(as(15, 5), antes, 'mq1.1', 50), isNull); // até 15:55
    });

    test('quem chega antes da hora não começa por cima', () async {
      expect(await confirmar(as(15, 51), depois, 'mq1.3', 40), recusa('SLOT_OCUPADO'));
      expect(a.e.reservas[antes.id]!.status, StatusReserva.emUso);
      // Retirada a roupa, pode começar.
      await acao(as(15, 56), 'finalizar', {'reservaId': antes.id, 'quem': 'mq1.1'});
      expect(await confirmar(as(15, 57), depois, 'mq1.3', 40), isNull);
    });

    test('"máquina ocupada" também não manda para lá', () async {
      final outra = await reservar(as(14, 2), 'mq1.4', 'lav2', as(16));
      await acao(as(14, 3), 'cancelar', {'reservaId': depois.id, 'quem': 'mq1.3', 'motivo': null});
      final saida = await acao(as(15, 52), 'maquinaOcupada', {'reservaId': outra.id, 'destinoMaquinaId': 'lav1', 'quem': 'mq1.4'});
      expect(saida, isA<AppErro>());
      expect(a.e.reservas[outra.id]!.maquinaId, 'lav2');
    });
  });

  group('confirmar antes da hora com horários curtos', () {
    setUp(() async {
      a = Aparelho(ancora);
      seq = 0;
      await acao(ancora, 'inicializar', {
        'definicao': condominio(const ConfigRegras(slotMin: 30, checkinAntesMin: 60, toleranciaMin: 30, lavagensDia: 4, lavagensSemana: 9)).toMap(),
      });
    });

    test('não toma a máquina de quem ainda pode confirmar', () async {
      final primeira = await reservar(as(14), 'mq1.1', 'lav1', as(15));
      final segunda = await reservar(as(14, 1), 'mq1.3', 'lav1', as(15, 30));
      expect(await confirmar(as(15, 10), segunda, 'mq1.3', 30), recusa('SLOT_OCUPADO'));
      expect(await confirmar(as(15, 12), primeira, 'mq1.1', 15), isNull);
    });

    test('o horário do meio não fica à venda com a máquina em uso', () async {
      final r = await reservar(as(14), 'mq1.1', 'lav1', as(15, 30));
      expect(await confirmar(as(14, 40), r, 'mq1.1', 60), isNull);
      final uso = a.e.reservas[r.id]!;
      expect((uso.status, uso.inicio, uso.fim), (StatusReserva.emUso, as(14, 30), as(16)));
      expect(
          await acao(as(14, 41), 'reservar', {'quem': 'mq1.3', 'inicio': dataParaFila(as(15)), 'tipo': 'lavadora', 'maquinaId': 'lav1', 'origem': 'app'}),
          recusa('SLOT_OCUPADO'));
    });
  });

  test('manutenção com a previsão vencida continua fora de uso', () async {
    await acao(as(14), 'colocarManutencao', {'maquinaId': 'lav1', 'motivo': 'Trocar a bomba', 'previsao': ms(as(15))});
    // Depois da previsão dá para reservar, porque ela deve ter voltado.
    final r = await reservar(as(14, 5), 'mq1.1', 'lav1', as(17));

    // Passou da previsão e ninguém devolveu a máquina.
    expect(
        await acao(as(15, 5), 'usarAgora', {'quem': 'mq1.3', 'maquinaId': 'lav1', 'duracaoMin': 30, 'programa': 'Normal', 'origem': 'app'}),
        isA<AppErro>());
    expect(a.e.reservas[r.id]!.maquinaId, 'lav2', reason: 'a reserva passa para a outra lavadora');
    final grade = await a.motor.grade(as(18), TipoMaquina.lavadora).first;
    expect(grade.firstWhere((s) => s.inicio == as(18)).livres, 1);

    await acao(as(15, 10), 'liberarMaquina', {'maquinaId': 'lav1'});
    expect((await reservar(as(15, 11), 'mq1.3', 'lav1', as(18))).maquinaId, 'lav1');
  });

  test('aparelho sem internet refaz os minutos quando a fila chega', () async {
    final fila = <Acao>[
      (ancora, 'inicializar', {'definicao': condominio(const ConfigRegras()).toMap()}),
      (as(14), 'reservar', {'quem': 'mq1.1', 'inicio': dataParaFila(as(15)), 'tipo': 'lavadora', 'maquinaId': 'lav1', 'origem': 'app'}),
      (as(15, 5), 'confirmarUso', {'reservaId': 'rq2.1', 'duracaoMin': 45, 'programa': 'Normal', 'quem': 'mq1.1', 'origem': 'app'}),
    ];
    Future<void> aplicar(Aparelho x, AplicadorFila f, int i) async {
      final (t, tipo, dados) = fila[i];
      x.relogio.fixo = t;
      await f.aplicar(i + 1, t, tipo, comVersaoDasRegras(dados));
      f.guardarBase();
    }

    final ligado = Aparelho(ancora), semRede = Aparelho(ancora);
    final fl = AplicadorFila(ligado.motor), fs = AplicadorFila(semRede.motor);
    final titulos = <String>[];
    semRede.motor.novosAvisos().listen((x) => titulos.add(x.titulo));
    for (var i = 0; i < 2; i++) {
      await aplicar(ligado, fl, i);
      await aplicar(semRede, fs, i);
    }
    // Sem internet até 15:30: para este aparelho, ninguém confirmou.
    await semRede.andar(as(15, 30));
    expect(semRede.e.reservas['rq2.1']!.status, StatusReserva.naoCompareceu);

    // A internet volta e a confirmação das 15:05 chega.
    await aplicar(ligado, fl, 2);
    await aplicar(semRede, fs, 2);
    expect(semRede.e.reservas['rq2.1']!.status, StatusReserva.emUso);
    await ligado.andar(as(15, 31));
    await semRede.andar(as(15, 31));
    expect(semRede.foto, ligado.foto);
    // O lembrete das 14:50 não aparece de novo ao refazer os minutos.
    expect(titulos.toSet().length, titulos.length, reason: '$titulos');
  });
}
