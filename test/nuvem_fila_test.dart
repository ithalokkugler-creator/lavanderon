import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:lavanderon/data/demo/demo_lavanderon_repository.dart';
import 'package:lavanderon/data/demo/foto_estado.dart';
import 'package:lavanderon/data/nuvem/acoes_fila.dart';
import 'package:lavanderon/data/nuvem/acoes_sem_resposta.dart';
import 'package:lavanderon/data/nuvem/monitor_conexao.dart';
import 'package:lavanderon/data/nuvem/nuvem_lavanderon_repository.dart';
import 'package:lavanderon/domain/models/models.dart';

import 'util_demo.dart' show erro;

/// A fila da nuvem reaplicada pelo mesmo caminho do app (`aplicarAcao`):
/// ações novas, ações antigas sem os campos novos e a foto do estado.
void main() {
  setUpAll(() => initializeDateFormatting('pt_BR'));

  final ancora = DateTime.utc(2026, 12, 3, 10);
  DateTime em(int dia, int h, [int m = 0]) => DateTime.utc(2026, 12, dia, h, m);
  int ms(DateTime d) => dataParaFila(d)!;

  (DemoLavanderonRepository, RelogioNuvem) aparelho([DateTime? a]) {
    final r = RelogioNuvem(a ?? ancora)..fixo = a ?? ancora;
    final m = DemoLavanderonRepository(relogio: r, autoTick: false)
      ..idsDeterministicos = true;
    return (m, r);
  }

  /// Aplica a ação nº [seq] gravada em [t]; erro de regra não para a fila.
  Future<Object?> aplicar(DemoLavanderonRepository m, RelogioNuvem r, int seq,
      (DateTime, String, Map<String, dynamic>) a) async {
    r.fixo = a.$1;
    m.escopoAcao = 'q$seq';
    final saida = aplicarAcao(m, a.$2, a.$3);
    m.escopoAcao = null;
    try {
      return await saida;
    } on AcaoDesconhecida {
      rethrow;
    } catch (e) {
      return e;
    }
  }

  String hash(DemoLavanderonRepository m) =>
      FotoCompactada.de(estadoParaMapa(m.estado)).hash;

  late String maria, carlos;
  setUp(() async {
    final (m, _) = aparelho();
    final todos = await m.moradores().first;
    maria = todos.firstWhere((x) => x.aptoId == '302').id;
    carlos = todos.firstWhere((x) => x.aptoId == '204').id;
  });

  group('ações antigas, sem os campos novos', () {
    test('marcarNoticiaLida sem quem leu: conta, mas não marca ninguém', () async {
      final (m, r) = aparelho();
      Future<Noticia> n1() async =>
          (await m.noticias().first).firstWhere((n) => n.id == 'n1');
      final antes = (await n1()).leituras;
      final s = await aplicar(m, r, 1, (em(3, 10, 5), 'marcarNoticiaLida', {'id': 'n1'}));
      expect(s, isNull);
      var n = await n1();
      expect(n.leituras, antes + 1);
      expect(n.lidaPor(maria), isFalse);
      await aplicar(m, r, 2, (em(3, 10, 6), 'marcarNoticiaLida', {'id': 'n1', 'quem': maria}));
      n = await n1();
      expect(n.leituras, antes + 2);
      expect(n.lidaPor(maria), isTrue);
      expect(n.lidaPor(carlos), isFalse);
    });

    test('responderAvisoConduta sem quem respondeu', () async {
      final (m, r) = aparelho();
      final o = (await m.ocorrencias().first).firstWhere((o) => o.aptoProvavel != null);
      final s = await aplicar(m, r, 1,
          (em(3, 10, 5), 'responderAvisoConduta', {'id': o.id, 'texto': 'Foi engano'}));
      expect(s, isNull);
      expect((await m.ocorrencias().first).firstWhere((x) => x.id == o.id).respostaApto, 'Foi engano');
    });

    test('editarNoticia, fecharLavanderia e colocarManutencao da versão 1.0', () async {
      final (m, r) = aparelho();
      expect(
          await aplicar(m, r, 1, (em(3, 10, 1), 'editarNoticia', {
            'id': 'n1', 'titulo': 'T', 'corpo': 'C', 'prioridade': 'informativo', 'fixada': false,
          })),
          isNull);
      expect(await aplicar(m, r, 2, (em(3, 10, 2), 'colocarManutencao', {'maquinaId': 'lav2', 'motivo': 'Peça', 'previsao': ms(em(8, 10))})), isNull);
      expect((await m.maquinas().first).firstWhere((x) => x.id == 'lav2').indisponivelAte, em(8, 10));
      expect(await aplicar(m, r, 3, (em(3, 10, 3), 'fecharLavanderia', {'motivo': 'Obra', 'ate': null})), isA<int>());
      expect(await aplicar(m, r, 4, (em(3, 10, 4), 'reabrirLavanderia', <String, dynamic>{})), isNull);
      expect(await m.fechamentoAtivo().first, isNull);
      expect(await aplicar(m, r, 5, (em(3, 10, 5), 'marcarAvisoLido', {'id': 'x'})), isNull);
    });
  });

  test('ação de uma versão mais nova avisa em vez de sumir calada', () async {
    final (m, r) = aparelho();
    await expectLater(
        aplicar(m, r, 1, (em(3, 10, 5), 'acaoDoFuturo', {'x': 1})),
        throwsA(isA<AcaoDesconhecida>().having((e) => e.tipo, 'tipo', 'acaoDoFuturo')));
  });

  /// Uma fila que usa todas as ações novas, misturadas com antigas.
  List<(DateTime, String, Map<String, dynamic>)> fila(String roupa) => [
        (em(3, 10, 1), 'marcarNoticiaLida', {'id': 'n1'}),
        (em(3, 10, 2), 'marcarNoticiaLida', {'id': 'n1', 'quem': maria}),
        (em(3, 10, 3), 'reservar', {'quem': maria, 'inicio': ms(em(5, 9)), 'tipo': 'lavadora', 'maquinaId': 'lav3', 'origem': 'app', 'duracaoMin': 110, 'programa': null}),
        (em(3, 10, 4), 'criarSugestao', {'quem': carlos, 'titulo': 'Mais cestos', 'descricao': '', 'categoria': 'Outros'}),
        (em(3, 10, 5), 'votarSugestao', {'id': 's5', 'quem': maria}),
        (em(3, 10, 6), 'responderSugestao', {'id': 's5', 'status': 'planejada', 'resposta': 'Em janeiro'}),
        (em(3, 10, 7), 'adicionarMaquina', {'nome': 'Lavadora 7', 'tipo': 'lavadora', 'nomeCurto': null, 'cicloMin': null}),
        (em(3, 10, 8), 'renomearMaquina', {'maquinaId': 'lav1', 'nome': 'Lavadora da porta', 'nomeCurto': 'Porta'}),
        (em(3, 10, 9), 'desativarMaquina', {'maquinaId': 'lav3'}),
        (em(3, 10, 10), 'colocarManutencao', {'maquinaId': 'sec2', 'motivo': 'Correia', 'previsao': ms(em(6, 12))}),
        (em(3, 10, 11), 'programarFechamento', {'motivo': 'Dedetização', 'inicio': ms(em(5, 8)), 'fim': ms(em(5, 12))}),
        (em(3, 10, 12), 'darBaixaRoupa', {'roupaId': roupa}),
        (em(3, 10, 13), 'marcarAvisosLidos', {'ids': <dynamic>['a1', 'a2', 'a3']}),
        (em(3, 11, 0), 'desativarMaquina', {'maquinaId': 'sec5'}),
        (em(3, 11, 1), 'reativarMaquina', {'maquinaId': 'sec5'}),
      ];

  test('todas as ações novas reaplicam iguais em dois aparelhos', () async {
    final (a, ra) = aparelho();
    final (b, rb) = aparelho();
    final roupa = (await a.roupasRetiradas().first).first.id;
    final acoes = fila(roupa);
    for (var i = 0; i < acoes.length; i++) {
      // A roda a rotina de cada minuto entre as ações; B reaplica tudo junto.
      ra.fixo = acoes[i].$1.subtract(const Duration(seconds: 20));
      await a.estatisticas();
      final sa = await aplicar(a, ra, i + 1, acoes[i]);
      final sb = await aplicar(b, rb, i + 1, acoes[i]);
      expect(sa is Exception || sa is Error, isFalse, reason: '${acoes[i].$2}: $sa');
      expect(sb.runtimeType, sa.runtimeType, reason: acoes[i].$2);
    }
    // Segue o tempo até depois do fechamento marcado.
    for (final t in [em(5, 9), em(5, 13)]) {
      ra.fixo = t;
      await a.estatisticas();
    }
    rb.fixo = em(5, 13);
    await b.estatisticas();
    expect(hash(a), hash(b));
  });

  test('foto ida e volta guarda os campos novos e continua a fila', () async {
    final (a, ra) = aparelho();
    final roupa = (await a.roupasRetiradas().first).first.id;
    final acoes = fila(roupa);
    for (var i = 0; i < acoes.length; i++) {
      await aplicar(a, ra, i + 1, acoes[i]);
    }
    final foto = FotoCompactada.de(estadoParaMapa(a.estado));
    final (c, rc) = aparelho(acoes.last.$1);
    estadoDeMapa(c.estado, FotoCompactada.abrir(foto.bytes));
    c.estadoRestaurado();
    expect(hash(c), foto.hash);

    final n = (await c.noticias().first).firstWhere((n) => n.id == 'n1');
    final na = (await a.noticias().first).firstWhere((n) => n.id == 'n1');
    expect(n.leitores, {maria});
    expect(n.leiturasAnonimas, na.leiturasAnonimas);
    final f = (await c.fechamentosProgramados().first).single;
    expect((f.motivo, f.inicio, f.fim), ('Dedetização', em(5, 8), em(5, 12)));
    final maqs = {for (final m in await c.maquinas().first) m.nome: m};
    expect(maqs['Lavadora 7'], isNotNull);
    expect(maqs['Lavadora da porta']!.id, 'lav1');
    expect(c.estado.maquinas['lav3']!.status, StatusMaquina.desativada);
    final s = (await c.sugestoes().first).firstWhere((s) => s.id == 's5');
    expect((s.status, s.resposta), (StatusSugestao.planejada, 'Em janeiro'));
    expect(s.votadaPor(maria), isTrue);

    // A próxima ação dá o mesmo resultado a partir da foto.
    final prox = (em(3, 11, 5), 'marcarNoticiaLida', {'id': 'n1', 'quem': carlos});
    await aplicar(a, ra, 100, prox);
    await aplicar(c, rc, 100, prox);
    expect(hash(c), hash(a));
  });

  test('foto sem os campos novos ainda abre', () async {
    final (a, _) = aparelho();
    final mapa = FotoCompactada.abrir(FotoCompactada.de(estadoParaMapa(a.estado)).bytes);
    for (final n in (mapa['noticias'] as List).cast<Map<String, dynamic>>()) {
      n.remove('leitores');
    }
    final (c, _) = aparelho();
    estadoDeMapa(c.estado, mapa);
    expect((await c.noticias().first).every((n) => n.leitores.isEmpty), isTrue);
  });

  test('foto e cache das regras antigas são descartados', () {
    expect(versaoRegras, 3);
    final (m, _) = aparelho();
    expect(() => estadoDeMapa(m.estado, {'v': versaoFoto, 'regras': 2}), throwsFormatException);
  });

  test('morador que não existe mais não derruba a fila', () async {
    final (m, _) = aparelho();
    expect(() => aplicarAcao(m, 'marcarNoticiaLida', {'id': 'n1', 'quem': 'sumiu'}),
        erro('NAO_ENCONTRADO'));
  });

  group('G14/N15/N16: situação da conexão', () {
    final t = em(3, 18, 40);
    // `testWidgets` só para andar com o relógio (`tester.pump`).
    testWidgets('cai: só avisa depois da tolerância, com a hora do último dado', (tester) async {
      var agora = t;
      Future<void> andar(Duration d) {
        agora = agora.add(d);
        return tester.pump(d);
      }

      final mon = MonitorConexao(agora: () => agora);
      final vistos = <EstadoConexao>[];
      final escuta = mon.observar().listen(vistos.add);
      mon.recebeu(doCache: false);
      mon.recebeu(doCache: true);
      await andar(const Duration(seconds: 3));
      mon.recebeu(doCache: true); // repetir não reinicia a contagem
      expect(mon.atual.conectado, isTrue);
      await andar(const Duration(seconds: 3));
      expect(mon.atual.semConexaoDesde, t);
      mon.recebeu(doCache: false);
      await tester.pump();
      expect(mon.atual, EstadoConexao.online);
      expect(vistos.length, 3);
      unawaited(escuta.cancel()); // esperar travaria o relógio do teste
      mon.fechar();
    });

    testWidgets('piscada curta não aparece', (tester) async {
      final mon = MonitorConexao(agora: () => t);
      mon.recebeu(doCache: true);
      await tester.pump(const Duration(seconds: 2));
      mon.recebeu(doCache: false);
      await tester.pump(const Duration(minutes: 1));
      expect(mon.atual, EstadoConexao.online);
      mon.fechar();
    });

    test('servidor recusou o aparelho', () {
      final mon = MonitorConexao(agora: () => t)..falhou(semAcesso: true);
      expect(mon.atual.semAcesso, isTrue);
      expect(mon.atual.conectado, isFalse);
      mon.recebeu(doCache: false);
      expect(mon.atual.conectado, isTrue);
      mon.fechar();
    });

    test('desatualizado: ação desconhecida ou versão mínima maior', () {
      final mon = MonitorConexao(agora: () => t)..versaoMinima('1.2.0', '1.1.0');
      expect(mon.atual.desatualizado, isTrue);
      mon.versaoMinima('', '1.1.0'); // a plataforma apagou a exigência
      expect(mon.atual.desatualizado, isFalse);
      mon.acaoDesconhecida();
      mon.versaoMinima('1.0.0', '1.1.0');
      expect(mon.atual.desatualizado, isTrue);
      mon.recebeu(doCache: false); // reconectar não resolve app antigo
      expect(mon.atual.desatualizado, isTrue);
      mon.fechar();
    });

    test('na demonstração está sempre em dia', () async {
      final (m, _) = aparelho();
      expect(await m.conexao().first, EstadoConexao.online);
      expect((await m.geralPlataforma().first).avisoGeral, '');
    });
  });

  group('ação que ficou sem resposta', () {
    var agora = DateTime(2026, 12, 3, 10);
    late AcoesSemResposta acoes;
    setUp(() => acoes = AcoesSemResposta(agora: () => agora));
    void passam(int segundos) => agora = agora.add(Duration(seconds: segundos));

    test('tocar de novo confere o número de antes, mesmo muito depois', () {
      acoes.guardar('+5', 7, aplicadas: 6);
      passam(600);
      expect(acoes.retomar('+5'), 7);
      expect(acoes.retomar('+5'), isNull, reason: 'só vale para a repetição');
    });

    test('a ação chega e a pessoa insiste na hora: ainda é a mesma', () {
      acoes
        ..guardar('+5', 7, aplicadas: 6)
        ..aplicada(7);
      passam(3);
      expect(acoes.retomar('+5'), 7);
    });

    test('depois de ver que valeu, "+5 min" de novo é outra ação', () {
      acoes
        ..guardar('+5', 7, aplicadas: 6)
        ..aplicada(7);
      passam(10);
      expect(acoes.retomar('+5'), isNull);

      // A fila chegou enquanto o app ainda tentava gravar.
      acoes.guardar('+5', 9, aplicadas: 9);
      passam(10);
      expect(acoes.retomar('+5'), isNull);
    });

    test('reservar, cancelar e reservar igual: a segunda reserva vale', () {
      acoes
        ..guardar('reservar', 7, aplicadas: 6)
        ..aplicada(7);
      expect(acoes.retomar('cancelar'), isNull);
      expect(acoes.retomar('reservar'), isNull);
    });

    test('outra ação antes de a fila chegar não apaga a lembrança', () {
      acoes.guardar('reservar', 7, aplicadas: 6);
      expect(acoes.retomar('lerAviso'), isNull);
      expect(acoes.retomar('reservar'), 7);
    });
  });
}
