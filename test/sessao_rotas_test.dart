import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:lavanderon/app/providers.dart';
import 'package:lavanderon/app/router.dart';
import 'package:lavanderon/core/armazenamento.dart';
import 'package:lavanderon/core/versao.dart';
import 'package:lavanderon/data/demo/demo_lavanderon_repository.dart';
import 'package:lavanderon/domain/models/models.dart';

import 'util_demo.dart';

/// Login lembrado (G9/N1), PIN do tablet (G11/N9), destino depois do login
/// (G13) e versão do app (N15).
void main() {
  setUpAll(() => initializeDateFormatting('pt_BR'));
  setUp(MemoriaSessao.apagar);

  const maria = Morador(id: 'm1', aptoId: '302', nome: 'Maria');
  const sumiu = Morador(id: 'm9', aptoId: '302', nome: 'Saiu', ativo: false);
  Morador? achar(String id) => switch (id) { 'm1' => maria, 'm9' => sumiu, _ => null };

  group('versão do app', () {
    test('é a mesma do pubspec', () {
      final v = RegExp(r'^version:\s*([\d.]+)', multiLine: true)
          .firstMatch(File('pubspec.yaml').readAsStringSync())!
          .group(1);
      expect(versaoApp, v);
    });

    test('compara número a número', () {
      expect(compararVersoes('1.2.0', '1.10.0'), lessThan(0));
      expect(compararVersoes('1.1.0', '1.1'), 0);
      expect(compararVersoes('1.1.0+7', '1.1.0+2'), 0);
      expect(compararVersoes('2', '1.9.9'), greaterThan(0));
      expect(compararVersoes('1.1.0', ''), greaterThan(0));
      expect(compararVersoes('1.1.0', 'última'), greaterThan(0), reason: 'texto errado não trava ninguém');
    });
  });

  group('PIN do tablet', () {
    test('guarda só o resumo, com sal diferente a cada vez', () {
      final a = PinTablet.criar('4821'), b = PinTablet.criar('4821');
      expect(a.confere('4821'), isTrue);
      expect(a.confere('4822'), isFalse);
      expect(a.confere(''), isFalse);
      expect(a.resumo, isNot(b.resumo));
      expect('${a.toMap()}', isNot(contains('4821')));
      expect(PinTablet.fromMap(a.toMap())!.confere('4821'), isTrue);
      expect(PinTablet.fromMap('lixo'), isNull);
    });

    test('são quatro números', () {
      expect(PinTablet.valido('0000'), isTrue);
      for (final p in ['', '123', '12345', '12a4', ' 123']) {
        expect(PinTablet.valido(p), isFalse, reason: '"$p"');
      }
    });
  });

  group('sessão guardada', () {
    test('guarda o mínimo e volta igual', () {
      const MemoriaSessao('vision', epoca: 'e1').guardarMorador(maria);
      final texto = lerLocal('ciclocerto.sessao')!;
      expect(texto, isNot(contains('Maria')));
      final g = MemoriaSessao.ler()!;
      expect((g.condoId, g.moradorId, g.epoca, g.tablet), ('vision', 'm1', 'e1', false));

      const MemoriaSessao('vision').guardarTablet(PinTablet.criar('1234'));
      final t = MemoriaSessao.ler()!;
      expect((t.tablet, t.moradorId), (true, null));
      expect(t.pin!.confere('1234'), isTrue);
      MemoriaSessao.apagar();
      expect(MemoriaSessao.ler(), isNull);
    });

    test('texto estragado não derruba o app', () {
      for (final s in ['', '{', '[]', '{"condo":1}', '{"condo":"a"}']) {
        expect(SessaoGuardada.fromJson(s), isNull, reason: s);
      }
    });

    test('abre direto quando ainda vale', () {
      final i = restaurarSessao(const SessaoGuardada.morador('a', 'm1', epoca: 'e1'),
          condoId: 'a', epoca: 'e1', morador: achar);
      expect((i.entrou, i.morador?.id, i.aviso), (true, 'm1', null));
      final t = restaurarSessao(SessaoGuardada.tablet('a', pin: PinTablet.criar('1234')),
          condoId: 'a', epoca: 'e2', morador: achar);
      expect((t.entrou, t.tablet, t.pin!.confere('1234')), (true, true, true));
      expect(restaurarSessao(null, condoId: 'a', morador: achar).aviso, isNull);
    });

    test('volta para a entrada com explicação quando não vale mais', () {
      InicioSessao r(SessaoGuardada g) =>
          restaurarSessao(g, condoId: 'a', epoca: 'e1', morador: achar);
      for (final g in const [
        SessaoGuardada.morador('a', 'x', epoca: 'e1'), // removido
        SessaoGuardada.morador('a', 'm9', epoca: 'e1'), // inativo
        SessaoGuardada.morador('b', 'm1', epoca: 'e1'), // outro condomínio
        SessaoGuardada.morador('a', 'm1', epoca: 'e0'), // fila refeita
        SessaoGuardada.tablet('b'),
      ]) {
        final i = r(g);
        expect(i.entrou, isFalse, reason: g.toJson());
        expect(i.aviso, isNotEmpty, reason: g.toJson());
      }
    });
  });

  group('sessão no app', () {
    ProviderContainer abrir(DemoLavanderonRepository repo, {bool nuvem = true, InicioSessao inicio = const InicioSessao()}) {
      final c = ProviderContainer(overrides: [
        lavanderonRepositoryProvider.overrideWithValue(repo),
        memoriaSessaoProvider.overrideWithValue(nuvem ? const MemoriaSessao('vision') : null),
        inicioSessaoProvider.overrideWithValue(inicio),
      ]);
      addTearDown(c.dispose);
      c.listen(sessaoProvider, (_, _) {});
      return c;
    }

    test('entrar guarda, sair apaga', () async {
      final repo = novoRepo();
      final c = abrir(repo);
      final m = await repo.moradorDe('302');
      c.read(sessaoProvider.notifier).entrarMorador(m);
      expect(MemoriaSessao.ler()!.moradorId, m.id);
      c.read(sessaoProvider.notifier).sair();
      expect(MemoriaSessao.ler(), isNull);
      expect(c.read(sessaoProvider).morador, isNull);
    });

    test('na demonstração nada é lembrado', () async {
      final repo = novoRepo();
      final c = abrir(repo, nuvem: false);
      c.read(sessaoProvider.notifier).entrarMorador(await repo.moradorDe('302'));
      expect(MemoriaSessao.ler(), isNull);
      c.read(sessaoProvider.notifier).modoTablet(pin: PinTablet.criar('1234'));
      expect(MemoriaSessao.ler(), isNull);
    });

    test('tablet lembrado reabre no painel, com o PIN', () {
      final c = abrir(novoRepo(), inicio: InicioSessao(tablet: true, pin: PinTablet.criar('1234')));
      final s = c.read(sessaoProvider);
      expect(s.perfil, Perfil.tablet);
      expect(s.pinTablet!.confere('1234'), isTrue);
    });

    test('morador removido com o app aberto volta para a entrada', () async {
      final repo = novoRepo();
      final c = abrir(repo);
      final m = await repo.moradorDe('302');
      c.read(sessaoProvider.notifier).entrarMorador(m);
      await repo.removerMorador(m.id);
      await Future<void>.delayed(Duration.zero);
      await c.pump();
      expect(c.read(sessaoProvider).morador, isNull);
      expect(c.read(avisoEntradaProvider), avisoMoradorRemovido);
      expect(MemoriaSessao.ler(), isNull);
    });
  });

  group('G13: para onde cada um vai', () {
    const fora = Sessao();
    const morador = Sessao(morador: maria);
    const tablet = Sessao(perfil: Perfil.tablet);
    const sindico = Sessao(perfil: Perfil.sindico, adminNome: 'Roberto');
    String? ir(String rota, Sessao s, {bool lembrada = false}) =>
        redirecionar(Uri.parse(rota), s, lembrada: lembrada);

    test('o QR da máquina guarda o destino e volta a ele', () {
      final entrada = Uri.parse(ir('/m/maquina/lav3', fora)!);
      expect(entrada.path, '/entrar');
      expect(destinoDaEntrada(entrada), '/m/maquina/lav3');
      final comFiltro = Uri.parse(ir('/m/reservar?tipo=secadora', fora)!);
      expect(destinoDaEntrada(comFiltro), '/m/reservar?tipo=secadora');
      expect(ir('/m/maquina/lav3', morador), isNull);
      expect(ir(entrada.toString(), morador, lembrada: true), '/m/maquina/lav3');
    });

    test('o endereço com que a página abriu vira a primeira tela', () {
      String? r(String s) => rotaDoLink(Uri.parse(s));
      expect(r('https://x.app/c/vision/?k=abc#/m/maquina/lav3'), '/m/maquina/lav3');
      expect(r('https://x.app/c/vision/#/entrar?para=%2Fm%2Fmaquina%2Flav3'), '/entrar?para=%2Fm%2Fmaquina%2Flav3');
      for (final s in ['https://x.app/', 'https://x.app/#/', 'https://x.app/#abc', 'https://x.app/c/v/#/convite/abc']) {
        expect(r(s), isNull, reason: s);
      }
    });

    test('o destino só aceita telas do morador', () {
      for (final p in ['//site.com', 'https://site.com', '/sindico/painel', '/tablet']) {
        expect(destinoDaEntrada(Uri(path: '/entrar', queryParameters: {'para': p})), isNull, reason: p);
      }
    });

    test('quem o aparelho lembra não vê a entrada de novo', () {
      expect(ir('/entrar', morador, lembrada: true), '/m/inicio');
      expect(ir('/entrar', morador), isNull, reason: 'na demonstração a entrada abre sempre');
      expect(ir('/', morador), '/m/inicio');
    });

    test('o tablet só sai do painel pelo menu', () {
      expect(ir('/tablet', tablet), isNull);
      for (final p in ['/', '/entrar', '/m/inicio', '/sindico/painel', '/convite/x']) {
        expect(ir(p, tablet), '/tablet', reason: p);
      }
      expect(ir('/tablet', fora), '/entrar');
    });

    test('áreas fechadas continuam fechadas', () {
      expect(ir('/sindico/painel', morador), '/entrar');
      expect(ir('/sindico/config', sindico), isNull);
      expect(ir('/plataforma/painel', sindico), '/entrar');
    });
  });
}
