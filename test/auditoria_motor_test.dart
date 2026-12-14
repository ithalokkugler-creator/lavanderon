import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:lavanderon/data/demo/demo_lavanderon_repository.dart';
import 'package:lavanderon/domain/models/models.dart';

import 'util_demo.dart';

/// Regras corrigidas e criadas depois da auditoria (G2, G5, G6, G7, M11,
/// N2, N3, N7, N8, N10 e N11 do AUDITORIA-CICLOCERTO.md).
void main() {
  setUpAll(() => initializeDateFormatting('pt_BR'));

  Future<Noticia> noticia(DemoLavanderonRepository r, String id) async =>
      (await r.noticias().first).firstWhere((n) => n.id == id);
  Future<Sugestao> sugestao(DemoLavanderonRepository r, String id) async =>
      (await r.sugestoes().first).firstWhere((s) => s.id == id);

  /// Horário de [dia] com todas as máquinas do tipo livres.
  Future<DateTime> diaVazio(DemoLavanderonRepository repo) async {
    final g = await repo.grade(emDias(3, 12), TipoMaquina.lavadora).first;
    final maq = (await repo.maquinas().first)
        .where((m) => m.tipo == TipoMaquina.lavadora)
        .length;
    for (var h = 1; h < 20; h++) {
      if (g[h].livres == maq && g[h + 1].livres == maq && g[h + 2].livres == maq) {
        return emDias(3, h);
      }
    }
    throw StateError('sem horário vazio no seed');
  }

  group('G2: leitura de comunicado é de cada morador', () {
    test('Maria lê, Carlos continua sem ler e o síndico conta as pessoas',
        () async {
      final repo = novoRepo();
      final maria = await repo.moradorDe('302');
      final carlos = await repo.moradorDe('204');
      final antes = (await noticia(repo, 'n1')).leituras;

      await repo.marcarNoticiaLida('n1', maria);
      var n = await noticia(repo, 'n1');
      expect(n.lidaPor(maria.id), isTrue);
      expect(n.lidaPor(carlos.id), isFalse);
      expect(n.leituras, antes + 1);

      await repo.marcarNoticiaLida('n1', carlos);
      await repo.marcarNoticiaLida('n1', maria); // abrir de novo não conta
      n = await noticia(repo, 'n1');
      expect(n.lidaPor(carlos.id), isTrue);
      expect(n.leituras, antes + 2);
      expect(n.lidaPor(null), isFalse, reason: 'sem ninguém identificado');
    });

    test('quem votou na sugestão também é de cada morador', () async {
      final repo = novoRepo();
      final maria = await repo.moradorDe('302');
      final carlos = await repo.moradorDe('204');
      await repo.votarSugestao('s5', maria);
      await repo.entrar('204', carlos.nome); // o último a entrar não importa
      final s = await sugestao(repo, 's5');
      expect(s.votadaPor(maria.id), isTrue);
      expect(s.votadaPor(carlos.id), isFalse);
    });
  });

  group('G5: alternativa livre até o fim da reserva', () {
    test('reserva longa não cai em cima da reserva de outra pessoa', () async {
      final repo = novoRepo();
      final inicio = await diaVazio(repo);
      final maria = await repo.moradorDe('302');
      final carlos = await repo.moradorDe('204');
      final lavs = (await repo.maquinas().first)
          .where((m) => m.tipo == TipoMaquina.lavadora && m.id != 'lav2')
          .toList();
      // Dois horários na Lavadora 2; as outras ficam ocupadas no SEGUNDO.
      final longa = await repo.reservar(
          quem: maria, inicio: inicio, tipo: TipoMaquina.lavadora, maquinaId: 'lav2', duracaoMin: 110);
      expect(longa.fim.difference(longa.inicio).inMinutes, greaterThan(60));
      final segundo = inicio.add(const Duration(hours: 1));
      final outras = <Reserva>[];
      for (final m in lavs) {
        // Cada apartamento tem limite: usa um diferente por máquina.
        final quem = (await repo.moradores().first).firstWhere((x) =>
            x.aptoId != '302' &&
            x.aptoId != carlos.aptoId &&
            outras.every((r) => r.aptoId != x.aptoId));
        outras.add(await repo.reservar(
            quem: quem, inicio: segundo, tipo: TipoMaquina.lavadora, maquinaId: m.id));
      }

      expect(
          await repo.alternativas(
              tipo: TipoMaquina.lavadora, inicio: inicio, excetoMaquinaId: 'lav2'),
          isNotEmpty,
          reason: 'só no primeiro horário ainda há máquina livre');
      expect(
          await repo.alternativas(
              tipo: TipoMaquina.lavadora,
              inicio: inicio,
              fim: longa.fim,
              excetoMaquinaId: 'lav2',
              excetoReservaId: longa.id),
          isEmpty);

      await repo.colocarManutencao('lav2', 'Motor queimado', null);
      final depois = await repo.res(longa.id);
      expect(depois.status, StatusReserva.precisaAcao);
      expect(depois.maquinaId, 'lav2');
    });

    test('com outra livre até o fim, a reserva longa é movida inteira', () async {
      final repo = novoRepo();
      final inicio = await diaVazio(repo);
      final maria = await repo.moradorDe('302');
      final longa = await repo.reservar(
          quem: maria, inicio: inicio, tipo: TipoMaquina.lavadora, maquinaId: 'lav2', duracaoMin: 110);
      await repo.colocarManutencao('lav2', 'Motor queimado', null);
      final depois = await repo.res(longa.id);
      expect(depois.status, StatusReserva.agendada);
      expect(depois.maquinaId, isNot('lav2'));
      expect(depois.fim, longa.fim);
    });
  });

  group('G6: relato não devolve ao serviço uma máquina parada', () {
    test('em manutenção continua em manutenção, e no dia seguinte também',
        () async {
      final repo = novoRepo();
      final maria = await repo.moradorDe('302');
      await repo.colocarManutencao('lav2', 'Peça encomendada', emDias(5, 12));
      await repo.relatarProblemaMaquina(
          quem: maria, maquinaId: 'lav2', categoria: 'Não liga', impedeUso: true);
      var m = await repo.maq('lav2');
      expect(m.status, StatusMaquina.manutencao);
      expect(m.motivoIndisponivel, 'Peça encomendada');
      expect(m.indisponivelAte, emDias(5, 12));
      repo.avancarRelogio(const Duration(days: 1));
      m = await repo.maq('lav2');
      expect(m.status, StatusMaquina.manutencao);
    });

    test('desativada continua desativada', () async {
      final repo = novoRepo();
      final maria = await repo.moradorDe('302');
      await repo.desativarMaquina('lav2');
      await repo.relatarProblemaMaquina(
          quem: maria, maquinaId: 'lav2', categoria: 'Não liga', impedeUso: true);
      repo.avancarRelogio(const Duration(days: 1));
      expect((await repo.maq('lav2')).status, StatusMaquina.desativada);
    });

    test('um bloqueio maior não é encurtado', () async {
      final repo = novoRepo();
      final maria = await repo.moradorDe('302');
      // Depois das 20h o bloqueio vai até as 8h do dia seguinte.
      repo.avancarRelogio(const Duration(hours: 2));
      await repo.bloquearMaquina('lav2', 'Vazando');
      final ate = (await repo.maq('lav2')).indisponivelAte;
      expect(ate, emDias(1, 8));
      repo.avancarRelogio(const Duration(hours: 4)); // 00:40: até as 8h também
      await repo.relatarProblemaMaquina(
          quem: maria, maquinaId: 'lav2', categoria: 'Barulho', impedeUso: true);
      final m = await repo.maq('lav2');
      expect(m.indisponivelAte, ate);
      expect(m.motivoIndisponivel, 'Vazando');
    });

    test('bloquear uma máquina em manutenção pede outro caminho', () async {
      final repo = novoRepo();
      await repo.colocarManutencao('lav2', 'Peça', emDias(2, 12));
      await expectLater(
          repo.bloquearMaquina('lav2', 'Vazando'), erro('NAO_PERMITIDO'));
    });
  });

  test('G7: o motor recusa sugestão sem título', () async {
    final repo = novoRepo();
    final maria = await repo.moradorDe('302');
    final antes = (await repo.sugestoes().first).length;
    await expectLater(
      repo.criarSugestao(quem: maria, titulo: '   ', descricao: 'x', categoria: 'Outros'),
      erro('NAO_PERMITIDO'),
    );
    expect((await repo.sugestoes().first).length, antes);
  });

  group('M11: avisos lidos', () {
    test('vários numa ação só, e só os que foram pedidos', () async {
      final repo = novoRepo();
      final avisos = await repo.avisos('302').first;
      final naoLidos = avisos.where((a) => !a.lido).toList();
      expect(naoLidos.length, greaterThan(1));
      final doVizinho = (await repo.avisos('204').first).where((a) => !a.lido).length;
      await repo.marcarAvisosLidos([for (final a in naoLidos) a.id, 'nao-existe']);
      expect((await repo.avisos('302').first).every((a) => a.lido), isTrue);
      expect((await repo.avisos('204').first).where((a) => !a.lido).length, doVizinho);
    });
  });

  group('N2: síndico responde sugestões', () {
    test('muda o andamento, responde e avisa quem sugeriu', () async {
      final repo = novoRepo();
      final maria = await repo.moradorDe('302');
      await repo.criarSugestao(
          quem: maria, titulo: 'Mais cestos', descricao: 'Faltam cestos', categoria: 'Outros');
      final s = (await repo.sugestoes().first).firstWhere((s) => s.titulo == 'Mais cestos');
      await repo.responderSugestao(s.id, StatusSugestao.planejada, resposta: '  Compramos em dezembro. ');
      final r = await sugestao(repo, s.id);
      expect(r.status, StatusSugestao.planejada);
      expect(r.resposta, 'Compramos em dezembro.');
      final aviso = (await repo.avisos('302').first).first;
      expect(aviso.titulo, 'Resposta à sua sugestão');
      expect(aviso.corpo, contains('Compramos em dezembro.'));
      expect(aviso.rota, '/sugestoes');

      // Repetir igual não manda outro aviso; resposta vazia apaga.
      final n = (await repo.avisos('302').first).length;
      await repo.responderSugestao(s.id, StatusSugestao.planejada, resposta: 'Compramos em dezembro.');
      expect((await repo.avisos('302').first).length, n);
      await repo.responderSugestao(s.id, StatusSugestao.implementada, resposta: '');
      expect((await sugestao(repo, s.id)).resposta, isNull);
    });

    test('sugestão que não existe', () async {
      await expectLater(novoRepo().responderSugestao('x', StatusSugestao.recusada),
          erro('NAO_ENCONTRADO'));
    });
  });

  group('N3: fechamento com data marcada', () {
    test('bloqueia e cancela só o período; a prévia confere', () async {
      final repo = novoRepo();
      final maria = await repo.moradorDe('302');
      final ini = emDias(1, 8), fim = emDias(1, 12);
      final previsto = await repo.impactoFechamento(fim, de: ini);
      final antes = await repo.reservasDoDia(ini).first;
      final esperadas = antes
          .where((r) => r.status == StatusReserva.agendada && r.inicio.isBefore(fim) && r.fim.isAfter(ini))
          .map((r) => r.id)
          .toSet();
      expect(previsto, esperadas.length);
      expect(previsto, greaterThan(0));

      final n = await repo.programarFechamento(motivo: ' Dedetização ', inicio: ini, fim: fim);
      expect(n, previsto);
      final depois = await repo.reservasDoDia(ini).first;
      final canceladas = depois
          .where((r) => (r.motivoCancelamento ?? '').contains('Dedetização'))
          .map((r) => r.id)
          .toSet();
      expect(canceladas, esperadas);

      // Agora continua aberta e o bloqueio vale só das 8h às 12h.
      expect(await repo.fechamentoAtivo().first, isNull);
      final f = (await repo.fechamentosProgramados().first).single;
      expect(f.motivo, 'Dedetização');
      final g = await repo.grade(ini, TipoMaquina.lavadora).first;
      expect([for (final s in g) if (s.fechado) s.inicio.hour], [8, 9, 10, 11]);
      await expectLater(
          repo.reservar(quem: maria, inicio: emDias(1, 9), tipo: TipoMaquina.lavadora),
          erro('FECHADA'));
      // Uma reserva longa que entra no período também não passa.
      await expectLater(
          repo.reservar(quem: maria, inicio: emDias(1, 7), tipo: TipoMaquina.lavadora, duracaoMin: 110),
          erro('FECHADA'));
      final ok = await repo.reservar(quem: maria, inicio: emDias(1, 12), tipo: TipoMaquina.lavadora);
      expect(ok.status, StatusReserva.agendada);
    });

    test('começa e termina sozinho', () async {
      final repo = novoRepo();
      await repo.programarFechamento(motivo: 'Obra', inicio: emDias(0, 22), fim: emDias(0, 23));
      repo.avancarRelogio(const Duration(hours: 3, minutes: 25)); // 22:05
      expect((await repo.fechamentoAtivo().first)?.motivo, 'Obra');
      expect(await repo.fechamentosProgramados().first, isEmpty);
      repo.avancarRelogio(const Duration(hours: 1)); // 23:05
      expect(await repo.fechamentoAtivo().first, isNull);
    });

    test('fechar e reabrir agora não mexem no que está marcado', () async {
      final repo = novoRepo();
      await repo.programarFechamento(motivo: 'Obra', inicio: emDias(2, 8), fim: emDias(2, 12));
      await repo.fecharLavanderia('Vazamento', ate: hoje(21));
      expect((await repo.fechamentosProgramados().first).single.motivo, 'Obra');
      await repo.reabrirLavanderia();
      expect(await repo.fechamentoAtivo().first, isNull);
      expect((await repo.fechamentosProgramados().first).single.motivo, 'Obra');
    });

    test('cancelar libera o período e avisa quem perdeu o horário', () async {
      final repo = novoRepo();
      final maria = await repo.moradorDe('302');
      final r = await repo.reservar(quem: maria, inicio: emDias(2, 9), tipo: TipoMaquina.lavadora);
      await repo.programarFechamento(motivo: 'Obra', inicio: emDias(2, 8), fim: emDias(2, 12));
      expect((await repo.res(r.id)).status, StatusReserva.cancelada);
      final f = (await repo.fechamentosProgramados().first).single;
      await repo.cancelarFechamento(f.id);
      expect(await repo.fechamentosProgramados().first, isEmpty);
      expect((await repo.avisos('302').first).first.titulo, 'A lavanderia não vai mais fechar');
      expect((await repo.res(r.id)).status, StatusReserva.cancelada, reason: 'a reserva não volta sozinha');
      final de = await repo.reservar(quem: maria, inicio: emDias(2, 9), tipo: TipoMaquina.lavadora);
      expect(de.status, StatusReserva.agendada);
      await expectLater(repo.cancelarFechamento(f.id), erro('NAO_PERMITIDO'));
    });

    test('recusa período inválido, motivo vazio e sobreposição', () async {
      final repo = novoRepo();
      await expectLater(repo.programarFechamento(motivo: 'X', inicio: hoje(18), fim: hoje(20)), erro('NAO_PERMITIDO'));
      await expectLater(repo.programarFechamento(motivo: 'X', inicio: emDias(1, 9), fim: emDias(1, 9)), erro('NAO_PERMITIDO'));
      await expectLater(repo.programarFechamento(motivo: ' ', inicio: emDias(1, 9), fim: emDias(1, 10)), erro('NAO_PERMITIDO'));
      await repo.programarFechamento(motivo: 'Obra', inicio: emDias(1, 8), fim: emDias(1, 12));
      await expectLater(repo.programarFechamento(motivo: 'Outra', inicio: emDias(1, 11), fim: emDias(1, 14)), erro('DUPLICADO'));
      await repo.programarFechamento(motivo: 'Encostada', inicio: emDias(1, 12), fim: emDias(1, 14));
      expect((await repo.fechamentosProgramados().first).map((f) => f.motivo), ['Obra', 'Encostada']);
    });

    test('condomínio suspenso pela plataforma não marca fechamento', () async {
      final repo = novoRepo();
      await repo.suspender('Fale com a administração');
      await expectLater(
          repo.programarFechamento(motivo: 'X', inicio: emDias(1, 8), fim: emDias(1, 9)), erro('SUSPENSO'));
    });
  });

  group('N7: cuidar das máquinas', () {
    test('adicionar: entra no fim, com nome único e já reservável', () async {
      final repo = novoRepo();
      final maria = await repo.moradorDe('302');
      final nova = await repo.adicionarMaquina(nome: '  Lavadora   7 ', tipo: TipoMaquina.lavadora);
      expect(nova.nome, 'Lavadora 7');
      expect(nova.nomeCurto, 'Lav 7');
      expect(nova.ordem, 7);
      expect((await repo.maq(nova.id)).status, StatusMaquina.disponivel);
      final r = await repo.reservar(
          quem: maria, inicio: emDias(2, 9), tipo: TipoMaquina.lavadora, maquinaId: nova.id);
      expect(r.maquinaNome, 'Lavadora 7');
      await expectLater(
          repo.adicionarMaquina(nome: 'lavadora 7', tipo: TipoMaquina.secadora), erro('DUPLICADO'));
      await expectLater(
          repo.adicionarMaquina(nome: ' ', tipo: TipoMaquina.secadora), erro('NAO_PERMITIDO'));
      await expectLater(
          repo.adicionarMaquina(nome: 'Secadora 9', tipo: TipoMaquina.secadora, cicloMin: 0), erro('NAO_PERMITIDO'));
    });

    test('renomear muda as reservas em aberto e recusa nome repetido', () async {
      final repo = novoRepo();
      final maria = await repo.moradorDe('302');
      final r = await repo.reservar(
          quem: maria, inicio: emDias(2, 9), tipo: TipoMaquina.lavadora, maquinaId: 'lav3');
      await repo.renomearMaquina('lav3', 'Lavadora azul', nomeCurto: 'Azul');
      final m = await repo.maq('lav3');
      expect((m.nome, m.nomeCurto), ('Lavadora azul', 'Azul'));
      expect((await repo.res(r.id)).maquinaNome, 'Lavadora azul');
      await expectLater(repo.renomearMaquina('lav3', 'LAVADORA 1'), erro('DUPLICADO'));
      await repo.renomearMaquina('lav3', 'Lavadora azul'); // ela mesma pode
    });

    test('desativar trata as reservas futuras; reativar volta ao normal', () async {
      final repo = novoRepo();
      final maria = await repo.moradorDe('302');
      final inicio = await diaVazio(repo);
      final r = await repo.reservar(
          quem: maria, inicio: inicio, tipo: TipoMaquina.lavadora, maquinaId: 'lav3');
      final previsto = await repo.impactoMaquina('lav3', null);
      expect(previsto, greaterThan(0));
      expect(await repo.desativarMaquina('lav3'), previsto);
      expect((await repo.maq('lav3')).status, StatusMaquina.desativada);
      final movida = await repo.res(r.id);
      expect(movida.status, StatusReserva.agendada);
      expect(movida.maquinaId, isNot('lav3'));
      expect((await repo.avisos('302').first).first.corpo, contains('foi desativada'));

      await expectLater(
          repo.reservar(quem: maria, inicio: emDias(2, 9), tipo: TipoMaquina.lavadora, maquinaId: 'lav3'),
          throwsA(anything));
      await expectLater(repo.liberarMaquina('lav3'), erro('NAO_PERMITIDO'));
      await expectLater(repo.bloquearMaquina('lav3', 'x'), erro('NAO_PERMITIDO'));
      await expectLater(repo.colocarManutencao('lav3', 'x', null), erro('NAO_PERMITIDO'));
      await expectLater(repo.desativarMaquina('lav3'), erro('NAO_PERMITIDO'));

      repo.avancarRelogio(const Duration(days: 1));
      expect((await repo.maq('lav3')).status, StatusMaquina.desativada);
      await repo.reativarMaquina('lav3');
      expect((await repo.maq('lav3')).status, StatusMaquina.disponivel);
      await expectLater(repo.reativarMaquina('lav3'), erro('NAO_PERMITIDO'));
    });

    test('desativada sai da conta dos horários', () async {
      final repo = novoRepo();
      final inicio = await diaVazio(repo);
      Future<int> livres() async =>
          (await repo.grade(inicio, TipoMaquina.lavadora).first)[inicio.hour].livres;
      final antes = await livres();
      await repo.desativarMaquina('lav3');
      expect(await livres(), antes - 1);
    });
  });

  group('N8: manutenção com previsão escolhida', () {
    test('a previsão vale só até a data; depois dela a agenda não muda', () async {
      final repo = novoRepo();
      final inicio = await diaVazio(repo);
      final maria = await repo.moradorDe('302');
      final carlos = await repo.moradorDe('204');
      final dentro = await repo.reservar(
          quem: maria, inicio: inicio, tipo: TipoMaquina.lavadora, maquinaId: 'lav3');
      final fora = await repo.reservar(
          quem: carlos, inicio: inicio.add(const Duration(hours: 2)), tipo: TipoMaquina.lavadora, maquinaId: 'lav3');
      final previsao = inicio.add(const Duration(hours: 1));
      final afetadas = await repo.impactoMaquina('lav3', previsao);
      await repo.colocarManutencao('lav3', 'Troca de correia', previsao);
      final m = await repo.maq('lav3');
      expect(m.status, StatusMaquina.manutencao);
      expect(m.indisponivelAte, previsao);
      expect(afetadas, greaterThan(0));
      expect((await repo.res(dentro.id)).maquinaId, isNot('lav3'));
      expect((await repo.res(fora.id)).maquinaId, 'lav3');
      await repo.colocarManutencao('lav3', 'Troca de correia', null); // mudou: sem previsão
      expect((await repo.maq('lav3')).indisponivelAte, isNull);
      expect((await repo.res(fora.id)).maquinaId, isNot('lav3'));
    });

    test('previsão no passado é recusada', () async {
      await expectLater(
          novoRepo().colocarManutencao('lav3', 'x', hoje(10)), erro('NAO_PERMITIDO'));
    });
  });

  group('N10: responder aviso de conduta', () {
    test('só o apartamento avisado vê e responde', () async {
      final repo = novoRepo();
      final o = (await repo.ocorrencias().first)
          .firstWhere((o) => o.aptoProvavel != null && !o.avisoCondutaEnviado);
      final apto = o.aptoProvavel!;
      expect((await repo.avisosConduta(apto).first).any((x) => x.id == o.id), isFalse);
      await repo.enviarAvisoConduta(o.id);
      expect((await repo.avisosConduta(apto).first).any((x) => x.id == o.id), isTrue);

      final certo = await repo.moradorDe(apto);
      final outro = (await repo.moradores().first).firstWhere((m) => m.aptoId != apto);
      await expectLater(
          repo.responderAvisoConduta(o.id, 'Não fui eu', quem: outro), erro('NAO_PERMITIDO'));
      await expectLater(
          repo.responderAvisoConduta(o.id, '  ', quem: certo), erro('NAO_PERMITIDO'));
      await repo.responderAvisoConduta(o.id, ' Desculpe, me atrasei. ', quem: certo);
      final depois = (await repo.ocorrencias().first).firstWhere((x) => x.id == o.id);
      expect(depois.respostaApto, 'Desculpe, me atrasei.');
    });
  });

  group('N11: baixa de roupa pelo síndico', () {
    test('sai da lista, avisa o dono e não repete', () async {
      final repo = novoRepo();
      final roupas = await repo.roupasRetiradas().first;
      final r = roupas.first;
      await repo.darBaixaRoupa(r.id);
      expect((await repo.roupasRetiradas().first).any((x) => x.id == r.id && !x.recolhida), isFalse);
      await expectLater(repo.darBaixaRoupa(r.id), throwsA(anything));
      await expectLater(repo.darBaixaRoupa('x'), erro('NAO_ENCONTRADO'));
    });
  });
}
