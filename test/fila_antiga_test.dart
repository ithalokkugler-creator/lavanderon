import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:lavanderon/data/demo/estado_demo.dart';
import 'package:lavanderon/data/demo/foto_estado.dart';
import 'package:lavanderon/data/nuvem/acoes_fila.dart';
import 'package:lavanderon/domain/app_erro.dart';
import 'package:lavanderon/domain/models/models.dart';

import 'util_aparelho.dart';

/// Atualizar o app não pode reescrever a história de quem já usa.
///
/// `fixtures/fila_app_1_0.json.gz` foi gerada pelo app publicado em 11/2026
/// (commit 1f0f1c3), com o motor dele: quatro semanas de um condomínio de 32
/// apartamentos, com reservas, usos, trocas, faltas, manutenção, fechamento,
/// mudança de regras e moradores colados da planilha. Para cada ação está o
/// resultado que aquele app deu, e no fim o estado a que ele chegou.
/// NÃO gere de novo com o código atual: o valor dela é ser antiga.
void main() {
  setUpAll(() => initializeDateFormatting('pt_BR'));

  final fixture = jsonDecode(utf8.decode(gzip.decode(
      File('test/fixtures/fila_app_1_0.json.gz').readAsBytesSync()))) as Map<String, dynamic>;
  DateTime dt(Object? ms) => dataDaFila(ms)!;
  final ancora = dt(fixture['ancora']), fim = dt(fixture['fim']);
  final fila = [
    for (final x in fixture['fila'] as List)
      (dt(x['t']), x['tipo'] as String, x['dados'] as Map<String, dynamic>),
  ];
  final esperado = fixture['estado'] as Map<String, dynamic>;

  /// Aparelho novo que leu a fila antiga inteira e ficou aberto até o fim.
  Future<Aparelho> atualizado() async {
    final a = Aparelho(ancora);
    for (var i = 0; i < fila.length; i++) {
      await a.aplicar(i + 1, fila[i], appAntigo: true);
    }
    await a.andar(fim);
    return a;
  }

  test('cada ação antiga dá o mesmo resultado e o estado final é o mesmo', () async {
    final a = Aparelho(ancora);
    for (var i = 0; i < fila.length; i++) {
      final era = fixture['fila'][i] as Map<String, dynamic>;
      final s = await a.aplicar(i + 1, fila[i], appAntigo: true);
      final onde = 'ação ${i + 1} (${era['tipo']})';
      expect(s is AppErro ? s.codigo : 'ok', era['erro'] ?? 'ok', reason: onde);
      if (era['id'] != null) expect((s as Reserva).id, era['id'], reason: onde);
    }
    await a.andar(fim);

    // A redação do histórico e dos avisos pode melhorar; os fatos, não.
    Object? fatos(Object? v) => switch (v) {
          List() => [for (final x in v) fatos(x)],
          Map() => {
              for (final en in v.entries)
                if (!const {'hist', 'corpo', 'msg'}.contains(en.key)) en.key: fatos(en.value),
            },
          _ => v,
        };
    final obtido = jsonDecode(a.foto) as Map<String, dynamic>;
    for (final campo in esperado.keys.where((k) => k != 'regras')) {
      expect(fatos(obtido[campo]), fatos(esperado[campo]), reason: campo);
    }
    expect(a.e.regras, regrasSemVersao);
    expect(a.e.reservas, hasLength(greaterThan(250)));
  });

  test('a foto e o cache gravados pelo app antigo são recusados', () {
    // Como a fila é reprocessada, um estado que o aparelho antigo guardou
    // errado (ele se adiantava à fila) não é herdado.
    final a = Aparelho(ancora);
    expect(() => estadoDeMapa(a.e, esperado), throwsFormatException);
  });

  test('a primeira ação do app novo não mexe em reserva, uso nem cadastro', () async {
    final a = await atualizado();
    final antes = a.e.guardar();
    final mapa = jsonDecode(a.foto) as Map<String, dynamic>;
    final vencidas = {
      for (final m in a.e.maquinas.values)
        if (m.status == StatusMaquina.manutencao && m.indisponivelAte != null && !m.indisponivelAte!.isAfter(fim)) m.id,
    };
    expect(a.e.reservas.values.where((r) => r.status == StatusReserva.agendada), isNotEmpty);

    final t = fim.add(const Duration(seconds: 5));
    expect(await a.aplicar(fila.length + 1, (t, 'marcarAvisosLidos', {'ids': <String>[]})), isNull);
    expect(a.e.regras, versaoRegras);
    final depois = jsonDecode(a.foto) as Map<String, dynamic>;
    for (final campo in const ['maquinas', 'reservas', 'ocorrencias', 'moradores', 'apartamentos', 'config', 'travas', 'noticias', 'sugestoes', 'votos', 'aguardando']) {
      expect(depois[campo], mapa[campo], reason: campo);
    }

    // No minuto seguinte, só as reservas numa máquina que segue em manutenção
    // depois da previsão são movidas (ou pedem ação), com aviso.
    a.e.voltarPara(antes);
    await a.aplicar(fila.length + 1, (t, 'marcarAvisosLidos', {'ids': <String>[]}));
    await a.andar(t.add(const Duration(minutes: 2)));
    for (final en in (mapa['reservas'] as List)) {
      final r = a.e.reservas[en['id']]!;
      if (r.status != StatusReserva.agendada && r.status != StatusReserva.precisaAcao) continue;
      if (!vencidas.contains(en['maq'])) expect(r.maquinaId, en['maq'], reason: r.id);
    }
  });

  test('aparelho que abre por uma foto no meio da fila antiga chega ao mesmo estado', () async {
    for (final corte in [1, 100, fila.length ~/ 2, fila.length - 3]) {
      final a = Aparelho(ancora), b = Aparelho(ancora);
      for (var i = 0; i < fila.length; i++) {
        await a.aplicar(i + 1, fila[i], appAntigo: true);
        if (i + 1 == corte) {
          estadoDeMapa(b.e, jsonDecode(a.foto) as Map<String, dynamic>);
          b.motor.estadoRestaurado();
        } else if (i + 1 > corte) {
          await b.aplicar(i + 1, fila[i], appAntigo: true);
        }
      }
      // E segue com o app novo e o antigo misturados.
      final m = a.e.moradores.first.id;
      for (final (i, antigo) in [(1, true), (2, false), (3, true), (4, false)]) {
        final acao = (
          fim.add(Duration(minutes: i * 7)),
          'reservar',
          <String, dynamic>{'quem': m, 'inicio': dataParaFila(a.e.inicioDoSlot(fim).add(Duration(hours: 3 * i))), 'tipo': 'lavadora', 'origem': 'app'},
        );
        final s = await a.aplicar(fila.length + i, acao, appAntigo: antigo);
        final u = await b.aplicar(fila.length + i, acao, appAntigo: antigo);
        expect('$u', '$s');
      }
      expect(b.foto, a.foto, reason: 'foto da ação $corte');
    }
  });

  group('aparelho que ainda não recarregou a página', () {
    late Aparelho a;
    late int seq;
    final t0 = DateTime.utc(2026, 12, 14, 14);
    Future<Object?> acao(int min, String tipo, Map<String, dynamic> d, {bool antigo = false}) =>
        a.aplicar(++seq, (t0.add(Duration(minutes: min)), tipo, d), appAntigo: antigo);

    setUp(() async {
      a = Aparelho(t0);
      seq = 0;
      await acao(0, 'inicializar', {'definicao': condominio(const ConfigRegras()).toMap()}, antigo: true);
      for (final (quem, h) in [('mq1.1', 15), ('mq1.3', 16)]) {
        expect(
            await acao(1, 'reservar', {
              'quem': quem, 'inicio': dataParaFila(DateTime.utc(2026, 12, 14, h)), 'tipo': 'lavadora', 'maquinaId': 'lav1', 'origem': 'app',
            }, antigo: true),
            isA<Reserva>());
      }
      await acao(65, 'confirmarUso', {'reservaId': 'rq2.1', 'duracaoMin': 50, 'quem': 'mq1.1', 'origem': 'app'}, antigo: true);
    });
    Future<Object?> confirmarEmCima({required bool antigo}) =>
        acao(111, 'confirmarUso', {'reservaId': 'rq3.1', 'duracaoMin': 40, 'quem': 'mq1.3', 'origem': 'app'}, antigo: antigo);

    test('o "pronto" que ele mostrou vale para todos', () async {
      // O outro aparelho já é novo: as regras de hoje estão em vigor.
      await acao(100, 'marcarAvisosLidos', {'ids': <String>[]});
      expect(a.e.regras, versaoRegras);
      expect(await confirmarEmCima(antigo: true), isNull);
      expect(a.e.reservas['rq3.1']!.status, StatusReserva.emUso);
      // E o uso anterior é encerrado: nunca dois ao mesmo tempo.
      expect(a.e.reservas['rq2.1']!.status, StatusReserva.concluida);
    });

    test('o app novo é recusado enquanto a máquina está em uso', () async {
      expect(await confirmarEmCima(antigo: false),
          isA<AppErro>().having((e) => e.codigo, 'codigo', 'SLOT_OCUPADO'));
      expect(a.e.reservas['rq2.1']!.status, StatusReserva.emUso, reason: 'recusa não mexe no uso dos outros');
    });
  });

  test('condomínio criado pelo app novo já nasce nas regras de hoje', () async {
    final a = Aparelho(ancora);
    await a.aplicar(1, (ancora, 'inicializar', {'definicao': condominio(const ConfigRegras()).toMap()}));
    expect(a.e.regras, versaoRegras);
    expect(EstadoDemo(a.relogio).regras, versaoRegras, reason: 'demonstração');
  });
}
