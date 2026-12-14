import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lavanderon/data/demo/versao_regras.dart';
import 'package:lavanderon/domain/models/models.dart';

/// A permissão de cada ação da fila existe em três lugares que precisam
/// concordar: o app (`Permissoes.exigidaPara`), o servidor (`exigida` do
/// `firestore.rules`) e o motor (`aplicarAcao`). Ação esquecida num deles
/// vira falha de segurança ou ação que ninguém consegue fazer.
void main() {
  final regras = File('firestore.rules').readAsStringSync();
  final motor = File('lib/data/nuvem/acoes_fila.dart').readAsStringSync();
  final nuvem =
      File('lib/data/nuvem/nuvem_lavanderon_repository.dart').readAsStringSync();

  /// O mapa da função `exigida(tipo)` das regras.
  final corpo = RegExp(r'function exigida\(tipo\) \{(.*?)\n    \}', dotAll: true)
      .firstMatch(regras)!
      .group(1)!
      .replaceAll(RegExp(r'//.*'), '');
  final noServidor = {
    for (final m in RegExp(r"'([A-Za-z]+)'\s*:\s*'([a-zA-Z.]*)'").allMatches(corpo))
      m.group(1)!: m.group(2)!,
  };
  final padraoServidor =
      RegExp(r"\.get\(tipo,\s*'([^']*)'\)").firstMatch(corpo)!.group(1)!;

  /// Tipos que o motor sabe reaplicar.
  final noMotor = {
    for (final m in RegExp(r"^    '([A-Za-z.]+)' ?=>", multiLine: true).allMatches(motor))
      m.group(1)!,
  };
  bool soPlataforma(String t) => t == 'inicializar' || t.startsWith('plataforma.');

  test('a leitura dos arquivos achou as ações', () {
    expect(noServidor.length, greaterThan(40));
    expect(noMotor.length, greaterThan(45));
    expect(noMotor.where(soPlataforma).length, 6);
  });

  test('app e servidor exigem a mesma permissão em cada ação', () {
    for (final en in noServidor.entries) {
      expect(Permissoes.exigidaPara(en.key), en.value, reason: en.key);
    }
  });

  test('toda ação do motor está no servidor, e nada sobra', () {
    expect(noServidor.keys.toSet(), noMotor.where((t) => !soPlataforma(t)).toSet());
  });

  test('toda ação que o app envia existe no motor', () {
    final enviadas = {
      for (final m in RegExp(r"_enviar(?:<[^(]*>)?\(\s*'([A-Za-z.]+)'").allMatches(nuvem))
        m.group(1)!,
    };
    expect(enviadas.length, greaterThan(40));
    expect(enviadas.difference(noMotor), isEmpty);
  });

  test('as permissões usadas existem no catálogo', () {
    expect(noServidor.values.toSet().difference({'', ...Permissoes.todas}), isEmpty);
  });

  test('ação esquecida fica barrada dos dois lados', () {
    expect(padraoServidor, Permissoes.desconhecida);
    expect(Permissoes.exigidaPara('acaoInventada'), Permissoes.desconhecida);
    expect(Permissoes.todas, isNot(contains(Permissoes.desconhecida)));
  });

  test('as ações de morador são as mesmas', () {
    expect({for (final en in noServidor.entries) if (en.value.isEmpty) en.key},
        Permissoes.acoesDeMorador);
  });

  /// Campos que o app manda em cada ação, lidos do mapa do `_enviar`.
  final camposEnviados = {
    for (final m in RegExp(r"_enviar(?:<[^(]*>)?\(\s*'([A-Za-z.]+)',\s*(\{[^{}]*\})?").allMatches(nuvem))
      m.group(1)!: m.group(2) == null
          ? null
          : {for (final c in RegExp(r"'([A-Za-z]+)'\s*:").allMatches(m.group(2)!)) c.group(1)!},
  };

  /// Campos que o servidor aceita nas ações sem permissão especial.
  final dadosDeMorador = RegExp(r'function dadosDeMorador\(dados\) \{(.*?)\n    \}', dotAll: true)
      .firstMatch(regras)!
      .group(1)!;
  final camposAceitos = {
    for (final m in RegExp(r"'([A-Za-z]+)'")
        .allMatches(RegExp(r'hasOnly\(\[(.*?)\]\)', dotAll: true).firstMatch(dadosDeMorador)!.group(1)!))
      m.group(1)!,
  };

  test('o servidor aceita todo campo que o app manda nas ações de morador, e nada sobra', () {
    // A versão das regras vai em toda ação (`comVersaoDasRegras`).
    final usados = <String>{campoRegras};
    for (final tipo in Permissoes.acoesDeMorador) {
      final campos = camposEnviados[tipo];
      // Sem o mapa escrito no próprio `_enviar`, este teste não enxerga os campos.
      expect(campos, isNotNull, reason: '$tipo: escreva o mapa de dados dentro do _enviar');
      expect(campos, isNotEmpty, reason: tipo);
      expect(campos!.difference(camposAceitos), isEmpty,
          reason: '$tipo: falta no hasOnly de dadosDeMorador (firestore.rules)');
      usados.addAll(campos);
    }
    expect(camposAceitos.difference(usados), isEmpty, reason: 'campo que o app não manda mais');
    expect(camposAceitos, contains(campoRegras));
  });

  test('ações novas do síndico exigem permissão', () {
    expect(Permissoes.exigidaPara('responderSugestao'), Permissoes.comunicadosPublicar);
    expect(Permissoes.exigidaPara('programarFechamento'), Permissoes.lavanderiaAbrirFechar);
    expect(Permissoes.exigidaPara('cancelarFechamento'), Permissoes.lavanderiaAbrirFechar);
    expect(Permissoes.exigidaPara('darBaixaRoupa'), Permissoes.ocorrenciasResolver);
    for (final t in ['adicionarMaquina', 'renomearMaquina', 'desativarMaquina', 'reativarMaquina']) {
      expect(Permissoes.exigidaPara(t), Permissoes.estruturaEditar, reason: t);
    }
    expect(Permissoes.exigidaPara('marcarAvisosLidos'), '');
  });
}
