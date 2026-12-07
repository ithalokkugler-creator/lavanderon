import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:lavanderon/core/formatos.dart';
import 'package:lavanderon/data/demo/demo_lavanderon_repository.dart';
import 'package:lavanderon/data/demo/foto_estado.dart';
import 'package:lavanderon/data/demo/relogio_demo.dart';
import 'package:lavanderon/data/nuvem/nuvem_lavanderon_repository.dart';
import 'package:lavanderon/domain/models/models.dart';

import 'util_demo.dart';

/// Fase 0 da plataforma multicondomínio: definição no lugar do seed,
/// apartamentos de qualquer formato, hora do condomínio, moradores de
/// verdade, fotos da fila e permissões.
void main() {
  setUpAll(() => initializeDateFormatting('pt_BR'));

  // Hora de parede do condomínio guardada como UTC (convenção da nuvem).
  final ancora = DateTime.utc(2026, 12, 3, 10, 0);

  DefinicaoCondominio aurora({int fuso = -180}) => DefinicaoCondominio(
        nome: 'Residencial Aurora',
        nomeCurto: 'Aurora',
        fusoMinutos: fuso,
        apartamentos: gerarApartamentos(
          blocos: ['A', 'B'],
          andarDe: 1,
          andarAte: 3,
          finalDe: 1,
          finalAte: 2,
          naoExistem: {'B-302'},
        ),
        moradores: [
          Morador(id: 'm1', aptoId: 'A-101', nome: 'Joana'),
        ],
        maquinas: gerarMaquinas(lavadoras: 2, secadoras: 1),
      );

  (DemoLavanderonRepository, RelogioNuvem) aparelho(DateTime t,
      {int fuso = -180}) {
    final r = RelogioNuvem(t, fusoMinutos: fuso)..fixo = t;
    final m = DemoLavanderonRepository(relogio: r, autoTick: false, vazio: true)
      ..idsDeterministicos = true;
    return (m, r);
  }

  group('definição do condomínio (0.2/0.3/0.5)', () {
    test('carrega nome, apartamentos com bloco e máquinas', () async {
      final (m, _) = aparelho(ancora);
      await m.inicializar(aurora());
      final info = await m.condominio().first;
      expect(info.nome, 'Residencial Aurora');
      expect(info.assinatura, 'Lavanderia do Aurora');
      expect(info.temBlocos, isTrue);
      expect(info.demonstracao, isFalse);

      final aptos = await m.apartamentos().first;
      expect(aptos.length, 11, reason: '2 blocos × 3 andares × 2 finais − B-302');
      expect(aptos.map((a) => a.rotulo), contains('A-101'));
      expect(aptos.map((a) => a.rotulo), isNot(contains('B-302')));
      expect(aptos.firstWhere((a) => a.id == 'B-201').bloco, 'B');
      expect(aptos.firstWhere((a) => a.id == 'B-201').andar, 2);

      expect((await m.maquinas().first).map((x) => x.id), ['lav1', 'lav2', 'sec1']);
    });

    test('não inicializa duas vezes', () async {
      final (m, _) = aparelho(ancora);
      await m.inicializar(aurora());
      expect(() => m.inicializar(aurora()), erro('JA_INICIALIZADO'));
    });

    test('a definição vai e volta pelo JSON da ação', () async {
      final d = aurora();
      final volta = DefinicaoCondominio.fromMap(
          jsonDecode(jsonEncode(d.toMap())) as Map<String, dynamic>);
      final (a, _) = aparelho(ancora);
      final (b, _) = aparelho(ancora);
      await a.inicializar(d);
      await b.inicializar(volta);
      expect(jsonEncode(estadoParaMapa(b.estado)),
          jsonEncode(estadoParaMapa(a.estado)));
    });

    test('o rótulo do apartamento aceita jeitos diferentes de digitar', () async {
      final (m, _) = aparelho(ancora);
      await m.inicializar(aurora());
      expect((await m.entrar('a 101', 'Joana')).aptoId, 'A-101');
      expect((await m.entrar('A101', 'joana')).aptoId, 'A-101');
      expect(() => m.entrar('B-302', 'Joana'), erro('APTO_INEXISTENTE'));
    });

    test('lista colada vira apartamentos (casas no andar 0)', () {
      final l = apartamentosDeLista('Casa 1\nCasa 2\nA-302\n\ncasa 1');
      expect(l.map((a) => a.rotulo), ['Casa 1', 'Casa 2', 'A-302']);
      expect(l[0].andar, 0);
      expect(l[2].andar, 3);
      expect(l[2].bloco, 'A');
    });

    test('a demo continua sendo o Vision de exemplo', () async {
      final m = novoRepo();
      final info = await m.condominio().first;
      expect(info.demonstracao, isTrue);
      expect(await m.apartamentos().first, isNotEmpty);
    });
  });

  group('hora do condomínio (0.4)', () {
    test('a hora de parede segue o fuso do condomínio', () {
      final instante = DateTime.utc(2026, 12, 3, 13, 0); // 13h UTC
      expect(RelogioNuvem.parede(instante, -180).hour, 10); // Brasília
      expect(RelogioNuvem.parede(instante, -240).hour, 9); // Manaus
      expect(RelogioNuvem.parede(instante, 0).hour, 13);
    });

    test('dia e 23:59 ficam no mesmo "tipo" de data (UTC na nuvem)', () {
      final t = DateTime.utc(2026, 12, 3, 23, 30);
      expect(inicioDoDia(t), DateTime.utc(2026, 12, 3));
      expect(inicioDoDia(t).isUtc, isTrue);
      expect(dataComo(t, 2026, 12, 3, 23, 59), DateTime.utc(2026, 12, 3, 23, 59));
      final local = DateTime(2026, 12, 3, 23, 30);
      expect(inicioDoDia(local).isUtc, isFalse);
    });

    test('o mesmo condomínio em fusos diferentes reserva na hora de parede', () async {
      for (final fuso in [-180, -240, 0]) {
        final (m, _) = aparelho(ancora, fuso: fuso);
        await m.inicializar(aurora(fuso: fuso));
        final joana = await m.entrar('A-101', 'Joana');
        final r = await m.reservar(
          quem: joana,
          inicio: DateTime.utc(2026, 12, 3, 14),
          tipo: TipoMaquina.lavadora,
        );
        expect(r.inicio, DateTime.utc(2026, 12, 3, 14), reason: 'fuso $fuso');
        final hoje = await m.reservasDoDia(DateTime.utc(2026, 12, 3)).first;
        expect(hoje.map((x) => x.id), contains(r.id));
      }
    });
  });

  group('moradores de verdade (0.7)', () {
    test('cadastrar, editar, remover e não duplicar', () async {
      final (m, _) = aparelho(ancora);
      await m.inicializar(aurora());
      final novo = await m.cadastrarMorador('b 101', 'Pedro');
      expect(novo.aptoId, 'B-101');
      await expectLater(m.cadastrarMorador('B-101', 'pedro'), erro('DUPLICADO'));
      await m.editarMorador(novo.id, 'Pedro Henrique');
      expect((await m.entrar('B-101', 'Pedro Henrique')).id, novo.id);
      await m.removerMorador(novo.id);
      await expectLater(m.entrar('B-101', 'Pedro Henrique'), erro('LOGIN_INVALIDO'));
      expect((await m.entrar('A-101', 'Joana')).aptoId, 'A-101', reason: 'Joana continua');
    });

    test('importar planilha colada (com cabeçalho e linhas ruins)', () async {
      final (m, _) = aparelho(ancora);
      await m.inicializar(aurora());
      final r = await m.importarMoradores(
          'Apartamento;Nome\nA-102;Lúcia\nB 301\tRafael\nZ-999;Ninguém\nA-101;Joana');
      expect(r.adicionados, 2);
      expect(r.ignorados, isNotEmpty);
      expect((await m.entrar('A-102', 'Lucia')).aptoId, 'A-102');
      expect((await m.entrar('B-301', 'Rafael')).aptoId, 'B-301');
    });

    test('pedido de acesso: síndico aprova e a pessoa entra', () async {
      final (m, _) = aparelho(ancora);
      await m.inicializar(aurora());
      await m.pedirAcesso('A-201', 'Bruno', 'moro aqui desde ontem');
      await m.pedirAcesso('A-201', 'Bruno', null); // repetido: ignora
      final pedidos = await m.pedidosAcesso().first;
      expect(pedidos.length, 1);
      expect(() => m.entrar('A-201', 'Bruno'), erro('LOGIN_INVALIDO'));
      await m.aprovarPedido(pedidos.single.id);
      expect(await m.pedidosAcesso().first, isEmpty);
      expect((await m.entrar('A-201', 'Bruno')).aptoId, 'A-201');
    });

    test('pedido recusado some e não cadastra', () async {
      final (m, _) = aparelho(ancora);
      await m.inicializar(aurora());
      await m.pedirAcesso('A-202', 'Clara', null);
      final p = (await m.pedidosAcesso().first).single;
      await m.recusarPedido(p.id);
      expect(await m.pedidosAcesso().first, isEmpty);
      expect(() => m.entrar('A-202', 'Clara'), erro('LOGIN_INVALIDO'));
    });
  });

  group('fila curta (0.8)', () {
    Future<Object?> aplicar(DemoLavanderonRepository m, RelogioNuvem r, int seq,
        DateTime t, Future<Object?> Function() f) async {
      r.fixo = t;
      m.escopoAcao = 'q$seq';
      try {
        return await f();
      } catch (e) {
        return e;
      } finally {
        m.escopoAcao = null;
      }
    }

    /// Ações de um dia de uso, na ordem da fila (a nº 1 é `inicializar`).
    List<(DateTime, Future<Object?> Function(DemoLavanderonRepository))> fila() {
      DateTime h(int hh, [int mm = 0]) => DateTime.utc(2026, 12, 3, hh, mm);
      return [
        (ancora, (m) => m.inicializar(aurora())),
        (h(10, 2), (m) => m.cadastrarMorador('B-101', 'Pedro')),
        (h(10, 5), (m) async => m.reservar(quem: await m.entrar('A-101', 'Joana'), inicio: h(14), tipo: TipoMaquina.lavadora)),
        (h(10, 7), (m) async => m.reservar(quem: await m.entrar('B-101', 'Pedro'), inicio: h(14), tipo: TipoMaquina.lavadora)),
        (h(11, 0), (m) => m.pedirAcesso('A-301', 'Rita', null)),
        (h(12, 30), (m) async => m.reservar(quem: await m.entrar('B-101', 'Pedro'), inicio: h(16), tipo: TipoMaquina.secadora)),
        (h(13, 10), (m) => m.publicarNoticia(titulo: 'Aviso', corpo: 'Lavanderia limpa amanhã', prioridade: PrioridadeNoticia.informativo)),
        (h(15, 0), (m) async => m.reservar(quem: await m.entrar('A-101', 'Joana'), inicio: DateTime.utc(2026, 12, 4, 9), tipo: TipoMaquina.lavadora)),
      ];
    }

    test('a foto vai e volta sem mudar nada', () async {
      final (m, r) = aparelho(ancora);
      final acoes = fila();
      for (var i = 0; i < acoes.length; i++) {
        await aplicar(m, r, i + 1, acoes[i].$1, () => acoes[i].$2(m));
      }
      final mapa = estadoParaMapa(m.estado);
      final foto = FotoCompactada.de(mapa);
      expect(foto.bytes.length, lessThan(jsonEncode(mapa).length));
      expect(foto.partes(100).fold<int>(0, (s, p) => s + p.length), foto.bytes.length);

      final (c, _) = aparelho(ancora);
      estadoDeMapa(c.estado, FotoCompactada.abrir(foto.bytes));
      c.estadoRestaurado();
      expect(FotoCompactada.de(estadoParaMapa(c.estado)).hash, foto.hash);
    });

    test('foto + resto da fila == fila inteira do zero', () async {
      final acoes = fila();
      const corte = 4; // a foto foi tirada depois da ação nº 4

      // Aparelho A: tudo do zero.
      final (a, ra) = aparelho(ancora);
      final saidasA = <String>[];
      for (var i = 0; i < acoes.length; i++) {
        final s = await aplicar(a, ra, i + 1, acoes[i].$1, () => acoes[i].$2(a));
        saidasA.add(s is Reserva ? '${s.id}:${s.maquinaId}' : s.runtimeType.toString());
      }

      // Aparelho B: até o corte, foto, e um aparelho novo C continua dela.
      final (b, rb) = aparelho(ancora);
      for (var i = 0; i < corte; i++) {
        await aplicar(b, rb, i + 1, acoes[i].$1, () => acoes[i].$2(b));
      }
      final foto = FotoCompactada.de(estadoParaMapa(b.estado));
      final (c, rc) = aparelho(acoes[corte - 1].$1);
      estadoDeMapa(c.estado, FotoCompactada.abrir(foto.bytes));
      c.estadoRestaurado();
      final saidasC = <String>[];
      for (var i = corte; i < acoes.length; i++) {
        final s = await aplicar(c, rc, i + 1, acoes[i].$1, () => acoes[i].$2(c));
        saidasC.add(s is Reserva ? '${s.id}:${s.maquinaId}' : s.runtimeType.toString());
      }

      expect(saidasC, saidasA.sublist(corte));
      final fim = DateTime.utc(2026, 12, 3, 18);
      ra.fixo = fim;
      rc.fixo = fim;
      await a.estatisticas();
      await c.estatisticas();
      expect(FotoCompactada.de(estadoParaMapa(c.estado)).hash,
          FotoCompactada.de(estadoParaMapa(a.estado)).hash);
    });

    test('foto de outra versão é recusada (cai na fila inteira)', () {
      final (m, _) = aparelho(ancora);
      expect(() => estadoDeMapa(m.estado, {'v': versaoFoto + 1, 'regras': versaoRegras}),
          throwsFormatException);
    });
  });

  group('permissões da equipe (0.6)', () {
    test('pacotes por papel', () {
      expect(Permissoes.pacote('sindico'), containsAll(Permissoes.sindico));
      expect(Permissoes.pacote('zelador'), isNot(contains(Permissoes.regrasEditar)));
      expect(Permissoes.exigidaPara('atualizarConfig'), Permissoes.regrasEditar);
      expect(Permissoes.exigidaPara('reservar'), '');
    });

    test('membro só pode o que está na lista dele', () {
      final z = MembroEquipe(uid: 'u1', nome: 'Zé', email: 'ze@x', papel: 'zelador',
          permissoes: Permissoes.pacote('zelador'));
      expect(z.pode(Permissoes.regrasEditar), isFalse);
      expect(z.pode(Permissoes.maquinasOperar), isTrue);
    });
  });

  test('relógio da demo continua local (sem UTC)', () {
    final r = RelogioDemo(agoraReal: () => DateTime(2026, 1, 1), inicioSimulado: inicioTeste);
    expect(r.agora().isUtc, isFalse);
  });
}
