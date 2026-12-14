import 'dart:convert';

import 'package:lavanderon/data/demo/demo_lavanderon_repository.dart';
import 'package:lavanderon/data/demo/estado_demo.dart';
import 'package:lavanderon/data/demo/foto_estado.dart';
import 'package:lavanderon/data/nuvem/acoes_fila.dart';
import 'package:lavanderon/data/nuvem/nuvem_lavanderon_repository.dart';
import 'package:lavanderon/domain/app_erro.dart';
import 'package:lavanderon/domain/models/models.dart';

/// Ação gravada na fila: hora do servidor (no fuso do condomínio), tipo e dados.
typedef Acao = (DateTime, String, Map<String, dynamic>);

/// Um aparelho da nuvem, com o relógio na mão.
class Aparelho {
  Aparelho(DateTime ancora) : relogio = RelogioNuvem(ancora)..fixo = ancora {
    motor = DemoLavanderonRepository(
      relogio: relogio,
      autoTick: false,
      vazio: true,
    )..idsDeterministicos = true;
  }

  final RelogioNuvem relogio;
  late final DemoLavanderonRepository motor;
  EstadoDemo get e => motor.estado;

  /// Aplica a ação [seq] como o app. Só erro de regra é aceitável.
  /// [appAntigo]: gravada por um app de antes da 1.1, sem a versão das regras.
  Future<Object?> aplicar(int seq, Acao a, {bool appAntigo = false}) async {
    final dados = appAntigo ? a.$3 : comVersaoDasRegras(a.$3);
    relogio.fixo = a.$1;
    motor.escopoAcao = 'q$seq';
    try {
      final saida = aplicarAcao(
        motor,
        a.$2,
        jsonDecode(jsonEncode(dados)) as Map<String, dynamic>,
      );
      motor.escopoAcao = null;
      return await saida;
    } on AppErro catch (x) {
      return x;
    } finally {
      motor.escopoAcao = null;
    }
  }

  /// Roda a rotina por minuto até [t], como acontece com o app aberto.
  Future<void> andar(DateTime t) async {
    relogio.fixo = t;
    await motor.estatisticas();
  }

  String get foto => jsonEncode(estadoParaMapa(e));
}

/// Condomínio pequeno: pouca máquina para muita gente, para dar conflito.
DefinicaoCondominio condominio(ConfigRegras config) => DefinicaoCondominio(
  nome: 'Residencial Fuzz',
  nomeCurto: 'Fuzz',
  apartamentos: gerarApartamentos(
    blocos: const ['A'],
    andarDe: 1,
    andarAte: 2,
    finalDe: 1,
    finalAte: 3,
  ),
  moradores: const [
    Morador(id: 'x1', aptoId: 'A-101', nome: 'Ana'),
    Morador(id: 'x2', aptoId: 'A-101', nome: 'Beto'),
    Morador(id: 'x3', aptoId: 'A-102', nome: 'Caio'),
    Morador(id: 'x4', aptoId: 'A-103', nome: 'Dora'),
    Morador(id: 'x5', aptoId: 'A-201', nome: 'Edu'),
    Morador(id: 'x6', aptoId: 'A-202', nome: 'Fê'),
  ],
  maquinas: gerarMaquinas(lavadoras: 2, secadoras: 2),
  config: config,
  travas: const TravasRegras(),
);
