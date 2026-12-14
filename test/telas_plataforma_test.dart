import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:lavanderon/app/app.dart';
import 'package:lavanderon/app/aviso_roupa.dart';
import 'package:lavanderon/app/providers.dart';
import 'package:lavanderon/app/router.dart';
import 'package:lavanderon/core/navegador_stub.dart';
import 'package:lavanderon/data/demo/demo_lavanderon_repository.dart';
import 'package:lavanderon/data/demo/demo_plataforma_repository.dart';
import 'package:lavanderon/data/demo/relogio_demo.dart';
import 'package:lavanderon/domain/models/models.dart';
import 'package:lavanderon/ui/tema/tema.dart';

import 'util_demo.dart';
import 'util_telas.dart';

const _dono = MembroEquipe(uid: 'dono', nome: 'Você', papel: 'dono', permissoes: Permissoes.todas, plataforma: true);

/// Plataforma (M9, M12, N17, plurais), painel de demonstração (M13) e o aviso
/// de roupa pronta (N5), com o app inteiro montado.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('pt_BR');
    await carregarFonte();
  });

  Future<(ProviderContainer, DemoPlataformaRepository)> abrir(WidgetTester tester, {Size tela = computador, String? rota, double letra = 1}) async {
    tester.view
      ..physicalSize = tela
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = letra;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final plataforma = DemoPlataformaRepository(
      agora: () => inicioTeste,
      fabrica: (d) => DemoLavanderonRepository(
        relogio: RelogioDemo(agoraReal: () => DateTime(2026, 1, 1), inicioSimulado: inicioTeste),
        autoTick: false,
        definicao: d,
      ),
    );
    final c = ProviderContainer(overrides: [plataformaRepositoryProvider.overrideWithValue(plataforma)]);
    addTearDown(c.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(container: c, child: const LavanderonApp()));
    await assentar(tester);
    if (rota != null) {
      c.read(sessaoProvider.notifier).entrarSindico('Você', membro: _dono);
      c.read(routerProvider).go(rota);
      await assentar(tester);
    }
    return (c, plataforma);
  }

  String onde(ProviderContainer c) => c.read(routerProvider).state.uri.path;

  group('D16 e acessibilidade no celular:', () {
    for (final rota in [
      '/plataforma/painel', '/plataforma/condominios', '/plataforma/novo', '/plataforma/condominio/vision', '/plataforma/ferramentas',
      '/plataforma/modelos', '/plataforma/auditoria', '/plataforma/config', '/sindico/equipe',
    ]) {
      testWidgets('$rota: contraste, rótulos, alvos e letra em 1,3x e 2x', (tester) async {
        final semantica = tester.ensureSemantics();
        await abrir(tester, tela: celular, rota: rota);
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(const MinimumTapTargetGuideline(size: Size(Medidas.alvo, Medidas.alvo), link: 'WCAG 2.5.5')));
        semantica.dispose();
        await fecharApp(tester);
        for (final letra in [1.3, 2.0]) {
          await abrir(tester, tela: celular, rota: rota, letra: letra);
          await fecharApp(tester);
        }
      });
    }
  });

  for (final MapEntry(key: aparelho, value: tela) in {'celular': celular, 'computador': computador}.entries) {
    group('cabe na tela do $aparelho:', () {
      for (final rota in [
        '/plataforma/painel', '/plataforma/condominios', '/plataforma/novo', '/plataforma/condominio/vision', '/plataforma/ferramentas',
        '/plataforma/modelos', '/plataforma/auditoria', '/plataforma/config', '/sindico/equipe',
      ]) {
        testWidgets(rota, (tester) async {
          final (c, _) = await abrir(tester, tela: tela, rota: rota);
          expect(onde(c), rota);
          await fecharApp(tester);
        });
      }
    });

    testWidgets('cabe na tela do $aparelho: abas da ficha e passos do cadastro', (tester) async {
      final (c, _) = await abrir(tester, tela: tela, rota: '/plataforma/condominio/vision');
      for (final nome in ['Equipe', 'Regras', 'Situação', 'Histórico', 'Resumo']) {
        await tocar(tester, find.text(nome));
      }
      c.read(routerProvider).go('/plataforma/novo');
      await assentar(tester);
      await tester.enterText(find.byType(TextField).first, 'Condomínio das Araucárias');
      await assentar(tester);
      for (var i = 0; i < 3; i++) {
        await tocar(tester, find.text('Continuar').hitTestable().evaluate().isEmpty ? find.text('Continuar') : find.text('Continuar').hitTestable());
      }
      await fecharApp(tester);
    });

    group('M9 no $aparelho:', () {
      Future<void> aba(WidgetTester tester, String nome) => tocar(tester, find.text(nome));

      testWidgets('código errado explica na janela e não exclui', (tester) async {
        final (c, _) = await abrir(tester, tela: tela, rota: '/plataforma/condominio/aurora');
        await aba(tester, 'Situação');
        await tocar(tester, find.text('Excluir condomínio…'));
        final campo = find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField));
        await tester.enterText(campo, 'outro');
        await tocar(tester, find.widgetWithText(FilledButton, 'Excluir'));
        expect(find.textContaining('O código não confere'), findsOneWidget);
        expect(find.text('outro'), findsOneWidget, reason: 'o que foi digitado continua lá');
        await tester.enterText(campo, 'aurora');
        await tocar(tester, find.widgetWithText(FilledButton, 'Excluir'));
        expect(onde(c), '/plataforma/condominios');
        await fecharApp(tester);
      });

      testWidgets('número fora da faixa e mínimo maior que o máximo', (tester) async {
        await abrir(tester, tela: tela, rota: '/plataforma/condominio/vision');
        await aba(tester, 'Regras');
        Finder campos() => find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField));
        await tocar(tester, find.text('Mudar valor'));
        await tester.enterText(campos(), '999999');
        await tocar(tester, find.text('Salvar'));
        expect(find.textContaining('precisa ser um número de'), findsOneWidget);
        await tocar(tester, find.text('Cancelar'));

        await tocar(tester, find.text('Mudar faixa'));
        if (find.text('Mínimo').evaluate().isEmpty) await tocar(tester, find.textContaining('Sem faixa'));
        await tester.enterText(campos().first, '5');
        await tester.enterText(campos().last, '2');
        await tocar(tester, find.text('Salvar'));
        expect(find.textContaining('O mínimo não pode ser maior'), findsOneWidget);
        await tester.enterText(campos().last, '6');
        await tocar(tester, find.text('Salvar'));
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.text('Faixa atualizada.'), findsOneWidget);
        await fecharApp(tester);
      });

      testWidgets('busca sem acento e modelo sem nome', (tester) async {
        final (c, p) = await abrir(tester, tela: tela, rota: '/plataforma/condominios');
        await tester.runAsync(() => p.atualizarDados('aurora', const DadosCondominio(nome: 'Edifício São João', nomeCurto: 'São João')));
        await assentar(tester);
        await tester.enterText(find.byType(TextField).first, 'edificio sao');
        await assentar(tester);
        expect(find.text('Edifício São João'), findsOneWidget);
        expect(find.textContaining('Vision'), findsNothing);

        c.read(routerProvider).go('/plataforma/modelos');
        await assentar(tester);
        await tocar(tester, find.text('Novo modelo'));
        await tocar(tester, find.text('Criar'));
        expect(find.text('Dê um nome ao modelo.'), findsOneWidget);
        await fecharApp(tester);
      });

      testWidgets('M12: convite com e-mail errado explica com a janela aberta', (tester) async {
        await abrir(tester, tela: tela, rota: '/sindico/equipe');
        await tocar(tester, find.text('Convidar'));
        await tester.enterText(find.widgetWithText(TextField, 'Nome'), 'Beto');
        await tester.enterText(find.widgetWithText(TextField, 'E-mail'), 'beto-sem-arroba');
        await tocar(tester, find.text('Criar convite'));
        expect(find.byType(AlertDialog), findsOneWidget);
        expect(find.text('Beto'), findsOneWidget, reason: 'não perde o que foi digitado');
        await tester.enterText(find.widgetWithText(TextField, 'E-mail'), 'beto@exemplo.com');
        await tocar(tester, find.text('Criar convite'));
        expect(find.text('Criar convite'), findsNothing);
        await fecharApp(tester);
      });
    });
  }

  group('M13: painel de demonstração', () {
    Future<void> painel(WidgetTester tester) => tocar(tester, find.byIcon(Icons.slideshow_rounded));

    testWidgets('"Morador" sai da plataforma e fica no mesmo condomínio', (tester) async {
      final (c, _) = await abrir(tester, rota: '/plataforma/painel');
      c.read(condoAbertoProvider.notifier).abrir('aurora');
      await assentar(tester);
      await painel(tester);
      expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Síndico')).selected, isFalse);
      expect(find.text('Maria · 302'), findsNothing);
      expect(find.text('ROTEIRO SUGERIDO'), findsNothing);
      await tocar(tester, find.widgetWithText(ChoiceChip, 'Morador'));
      expect(onde(c), '/entrar');
      expect(c.read(condoAbertoProvider), 'aurora');
      expect(c.read(sessaoProvider).membro, isNull);
      await fecharApp(tester);
    });

    testWidgets('"Restaurar" refaz o condomínio aberto, e não o Vision', (tester) async {
      final (c, p) = await abrir(tester, rota: '/plataforma/painel');
      c.read(condoAbertoProvider.notifier).abrir('aurora');
      final aurora = p.motor('aurora') as DemoLavanderonRepository;
      await tester.runAsync(() => aurora.bloquearMaquina(aurora.estado.maquinas.keys.first, 'Teste'));
      await assentar(tester);
      await painel(tester);
      await tester.drag(find.text('Painel de demonstração'), const Offset(0, -1500));
      await assentar(tester);
      await tocar(tester, find.text('Restaurar dados do Aurora'));
      expect(c.read(condoAbertoProvider), 'aurora');
      final e = aurora.estado;
      expect(e.nome, 'Residencial Aurora');
      expect(e.maquinas, hasLength(5));
      expect(e.maquinas.values.first.status, StatusMaquina.disponivel);
      await fecharApp(tester);
    });
  });

  group('N5: aviso de roupa pronta', () {
    setUp(() {
      notificacoes.clear();
      paginaEscondida = true;
    });
    tearDown(() => paginaEscondida = false);

    test('toca uma vez, só para quem reservou e só em segundo plano', () async {
      final repo = novoRepo();
      addTearDown(repo.dispose);
      final r = await repo.reservaDe('lav4', hoje(19));
      repo.avancarRelogio(const Duration(minutes: 15));
      final eu = await repo.moradorDe('302');
      final vigia = VigiaRoupa(repo, 'vision', eu);
      final outro = VigiaRoupa(repo, 'vision', await repo.moradorDe('410'));
      addTearDown(vigia.parar);
      addTearDown(outro.parar);
      await repo.confirmarUso(reservaId: r.id, quem: eu, duracaoMin: 45);
      await pumpEventQueue();
      expect(notificacoes, isEmpty);
      for (var i = 0; i < 3; i++) {
        repo.avancarRelogio(const Duration(minutes: 20));
        await pumpEventQueue();
      }
      expect(notificacoes, hasLength(1));
      expect(notificacoes.single.corpo, contains('Lavadora 4'));
    });

    test('desligado, ou no tablet, ninguém vigia', () async {
      final repo = novoRepo();
      final c = ProviderContainer(overrides: [
        lavanderonRepositoryProvider.overrideWithValue(repo),
        plataformaRepositoryProvider.overrideWithValue(null),
        inicioSessaoProvider.overrideWithValue(const InicioSessao(morador: maria)),
      ]);
      addTearDown(c.dispose);
      c.read(avisoRoupaProvider.notifier).definir(false);
      expect(c.read(vigiaRoupaProvider), isNull);
      c.read(avisoRoupaProvider.notifier).definir(true);
      expect(c.read(vigiaRoupaProvider), isNotNull);
      c.read(sessaoProvider.notifier).modoTablet();
      expect(c.read(vigiaRoupaProvider), isNull);
      c.read(avisoRoupaProvider.notifier).definir(false);
    });
  });
}
