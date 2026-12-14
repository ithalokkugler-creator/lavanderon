import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:lavanderon/app/providers.dart';
import 'package:lavanderon/app/router.dart';
import 'package:lavanderon/data/demo/demo_lavanderon_repository.dart';
import 'package:lavanderon/domain/app_erro.dart';
import 'package:lavanderon/domain/models/models.dart';
import 'package:lavanderon/ui/telas/entrada_tela.dart';
import 'package:lavanderon/ui/telas/nao_encontrado_tela.dart';
import 'package:lavanderon/ui/telas/tablet/tablet_tela.dart';
import 'package:lavanderon/ui/widgets/base.dart';
import 'package:lavanderon/ui/widgets/faixa_estado.dart';
import 'package:lavanderon/ui/widgets/mensagens.dart';

import 'util_demo.dart';

/// Correções de tela da auditoria: G1, G3, G4, G7, G8, G10 a G14.
void main() {
  setUpAll(() => initializeDateFormatting('pt_BR'));

  /// Abre o app de verdade (rotas e telas) num tamanho de tela.
  Future<ProviderContainer> abrir(
    WidgetTester tester, {
    DemoLavanderonRepository? repo,
    Size tela = const Size(1280, 900),
    InicioSessao inicio = const InicioSessao(),
    String? rota,
    Stream<EstadoConexao>? conexao,
    ConfigPlataforma? geral,
  }) async {
    tester.view
      ..physicalSize = tela
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // A fonte dos testes é quadrada, bem mais larga que a do app: sobra de
    // texto aqui não quer dizer nada.
    final original = FlutterError.onError;
    FlutterError.onError = (d) {
      if (!d.exceptionAsString().contains('overflowed')) original?.call(d);
    };
    addTearDown(() => FlutterError.onError = original);

    final c = ProviderContainer(overrides: [
      lavanderonRepositoryProvider.overrideWithValue(repo ?? novoRepo()),
      plataformaRepositoryProvider.overrideWithValue(null),
      inicioSessaoProvider.overrideWithValue(inicio),
      if (conexao != null) conexaoProvider.overrideWith((ref) => conexao),
      if (geral != null) geralPlataformaProvider.overrideWith((ref) => Stream.value(geral)),
    ]);
    addTearDown(c.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp.router(
        routerConfig: c.read(routerProvider),
        locale: const Locale('pt', 'BR'),
        supportedLocales: const [Locale('pt', 'BR')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder: (_, child) => CentralMensagens(child: child!),
      ),
    ));
    await tester.pump();
    if (rota != null) {
      c.read(routerProvider).go(rota);
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 400));
    return c;
  }

  /// Desmonta tudo (o tablet tem um relógio que não para).
  Future<void> fechar(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  }

  /// Consulta ao motor fora do relógio parado do teste (um `stream.first`
  /// dentro dele nunca termina).
  Future<T> ler<T extends Object>(WidgetTester tester, Future<T> Function() f) async =>
      (await tester.runAsync(f))!;

  /// Segundos passando um a um, como no aparelho.
  Future<void> esperar(WidgetTester tester, int segundos) async {
    for (var i = 0; i < segundos; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    await tester.pump(const Duration(milliseconds: 400));
  }

  group('G7: BotaoAcao', () {
    Future<void> montar(WidgetTester tester, Future<bool> Function() f) => tester.pumpWidget(MaterialApp(
        home: Scaffold(body: BotaoAcao(rotulo: 'Bloquear', sucesso: 'Bloqueada.', onPressed: f))));

    testWidgets('quem desistiu não vê mensagem de sucesso', (tester) async {
      await montar(tester, () async => false);
      await tester.tap(find.text('Bloquear'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Bloqueada.'), findsNothing);
      expect(find.text('Bloquear'), findsOneWidget, reason: 'o botão volta ao normal');
    });

    testWidgets('quem fez vê', (tester) async {
      await montar(tester, () async => true);
      await tester.tap(find.text('Bloquear'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Bloqueada.'), findsOneWidget);
      await fechar(tester);
    });

    testWidgets('dentro de um diálogo, o erro aparece junto do botão', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (c) => TextButton(
              onPressed: () => showDialog<void>(
                context: c,
                builder: (_) => AlertDialog(content: BotaoAcao(rotulo: 'Salvar', onPressed: () async => throw const AppErro('X', 'Faltou o nome.'))),
              ),
              child: const Text('abrir'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Salvar'));
      await tester.pumpAndSettle();
      expect(find.descendant(of: find.byType(AlertDialog), matching: find.text('Faltou o nome.')), findsOneWidget);
    });
  });

  group('G12 e G13: entrada', () {
    testWidgets('Enter com dado errado mostra o erro, como o botão', (tester) async {
      await abrir(tester);
      await tester.enterText(find.widgetWithText(TextField, 'Número do apartamento'), '302');
      await tester.enterText(find.widgetWithText(TextField, 'Seu primeiro nome'), 'Ninguém');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      // A mensagem tem lugar próprio na tela (D9), não é mais um SnackBar.
      expect(find.descendant(of: find.byType(FaixaMensagem), matching: find.byIcon(Icons.error_outline_rounded)), findsOneWidget);
      expect(find.byType(EntradaTela), findsOneWidget);
      await fechar(tester);
    });

    testWidgets('o QR da máquina abre a máquina depois do login', (tester) async {
      final c = await abrir(tester, rota: '/m/maquina/lav3');
      expect(find.byType(EntradaTela), findsOneWidget);
      expect(find.text('Entre para continuar'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'Número do apartamento'), '302');
      await tester.enterText(find.widgetWithText(TextField, 'Seu primeiro nome'), 'Maria');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(c.read(routerProvider).state.uri.path, '/m/maquina/lav3');
      await fechar(tester);
    });

    testWidgets('endereço e máquina que não existem têm página em português', (tester) async {
      final repo = novoRepo();
      final maria = await ler(tester, () => repo.moradorDe('302'));
      final c = await abrir(tester, repo: repo, inicio: InicioSessao(morador: maria), rota: '/nada/aqui');
      expect(find.byType(PaginaNaoEncontrada), findsOneWidget);
      c.read(routerProvider).go('/m/maquina/lav99');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Esta máquina não existe mais'), findsOneWidget);
      await fechar(tester);
    });
  });

  group('tablet', () {
    Future<(ProviderContainer, DemoLavanderonRepository)> painel(WidgetTester tester, {String? apto, PinTablet? pin}) async {
      final repo = novoRepo();
      final c = await abrir(tester, repo: repo, inicio: InicioSessao(tablet: true, pin: pin), rota: '/tablet');
      expect(find.byType(TabletTela), findsOneWidget);
      if (apto != null) {
        c.read(sessaoProvider.notifier).identificarNoTablet(await ler(tester, () => repo.moradorDe(apto)));
        await tester.pump();
      }
      return (c, repo);
    }

    testWidgets('G1: o fim da sessão fecha a janela aberta e nada sai no nome de quem foi', (tester) async {
      final (c, repo) = await painel(tester, apto: '302');
      final antes = (await ler(tester, () => repo.reservasDoApto('302').first)).length;
      await tester.tap(find.text('Usar máquina agora'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Qual máquina você vai usar?'), findsOneWidget);
      await esperar(tester, 62);
      expect(c.read(sessaoProvider).moradorTablet, isNull);
      expect(find.text('Qual máquina você vai usar?'), findsNothing);
      expect(find.byType(Dialog), findsNothing);
      expect((await ler(tester, () => repo.reservasDoApto('302').first)).length, antes);
      await fechar(tester);
    });

    testWidgets('G3: "Continuar" renova o tempo sem trocar de pessoa', (tester) async {
      final (c, _) = await painel(tester, apto: '302');
      final eu = c.read(sessaoProvider).moradorTablet!.id;
      expect(find.text('Trocar pessoa'), findsOneWidget);
      await esperar(tester, 53);
      expect(find.text('Trocar pessoa'), findsOneWidget);
      await tester.tap(find.text('Continuar'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Continuar'), findsNothing);
      await esperar(tester, 30);
      expect(c.read(sessaoProvider).moradorTablet?.id, eu);
      await fechar(tester);
    });

    testWidgets('G4: tocar numa janela e digitar contam como uso', (tester) async {
      final (c, _) = await painel(tester, apto: '302');
      await tester.tap(find.text('Usar máquina agora'));
      await tester.pump(const Duration(milliseconds: 400));
      await esperar(tester, 40);
      await tester.tap(find.text('Qual máquina você vai usar?')); // dentro do diálogo
      await esperar(tester, 40);
      expect(c.read(sessaoProvider).moradorTablet, isNotNull);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await esperar(tester, 40);
      expect(c.read(sessaoProvider).moradorTablet, isNotNull);
      await fechar(tester);
    });

    testWidgets('G4: sem ninguém identificado, uma tela esquecida volta ao painel', (tester) async {
      await painel(tester);
      await tester.tap(find.text('Tutoriais e notícias'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('Usar máquina agora'), findsNothing);
      await esperar(tester, 60);
      expect(find.text('Usar máquina agora'), findsNothing, reason: 'ainda dá tempo de ler');
      await esperar(tester, 20);
      expect(find.text('Usar máquina agora'), findsOneWidget);
      await fechar(tester);
    });

    testWidgets('G8: apartamento suspenso aparece igual aos outros', (tester) async {
      final (c, repo) = await painel(tester);
      final suspenso = (await ler(tester, () => repo.apartamentos().first)).firstWhere((a) => a.existe && !a.ativo);
      await tester.tap(find.text('Usar máquina agora'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('suspenso'), findsNothing);
      // Identificado: aviso discreto e nada acontece.
      Navigator.of(tester.element(find.byType(Dialog).first)).pop();
      await tester.pump(const Duration(milliseconds: 400));
      c.read(sessaoProvider.notifier).identificarNoTablet(await ler(tester, () => repo.moradorDe(suspenso.id)));
      await tester.pump();
      await tester.tap(find.text('Usar máquina agora'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Fale com o síndico'), findsOneWidget);
      expect(find.text('Qual máquina você vai usar?'), findsNothing);
      await fechar(tester);
    });

    Future<void> pedirSaida(WidgetTester tester) async {
      await tester.tap(find.byTooltip('Opções do tablet'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('Sair do modo tablet (síndico)'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('G11: sem PIN, sair pede confirmação', (tester) async {
      final (c, _) = await painel(tester);
      await pedirSaida(tester);
      expect(c.read(sessaoProvider).perfil, Perfil.tablet);
      await tester.tap(find.text('Continuar no painel'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(TabletTela), findsOneWidget);
      await pedirSaida(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Sair do modo tablet'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(EntradaTela), findsOneWidget);
      await fechar(tester);
    });

    testWidgets('G11: com PIN, só o certo libera e cinco erros travam', (tester) async {
      final (c, _) = await painel(tester, pin: PinTablet.criar('4821'));
      await pedirSaida(tester);
      final campo = find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField));
      Future<void> tentar(String pin) async {
        await tester.enterText(campo, pin);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
      }

      await tentar('0000');
      expect(find.text('PIN errado.'), findsOneWidget);
      await tentar('4821');
      await tester.pump(const Duration(milliseconds: 400));
      expect(c.read(sessaoProvider).perfil, isNot(Perfil.tablet));
      expect(find.byType(EntradaTela), findsOneWidget);

      c.read(sessaoProvider.notifier).modoTablet(pin: PinTablet.criar('4821'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await pedirSaida(tester);
      for (var i = 0; i < 5; i++) {
        await tentar('111$i');
      }
      expect(find.textContaining('Muitas tentativas'), findsOneWidget);
      expect(tester.widget<TextField>(campo).enabled, isFalse);
      // Saída de emergência: entrar como síndico.
      await tester.tap(find.text('Esqueci o PIN'));
      await tester.pump();
      await tester.tap(find.text('Entrar como síndico'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(EntradaTela), findsOneWidget);
      await fechar(tester);
    });
  });

  testWidgets('G10: no celular, o botão de confirmar a reserva fica à vista', (tester) async {
    final repo = novoRepo();
    final maria = await ler(tester, () => repo.moradorDe('302'));
    await abrir(tester, repo: repo, tela: const Size(375, 667), inicio: InicioSessao(morador: maria), rota: '/m/reservar');
    await tester.pump(const Duration(milliseconds: 400));
    final livre = find.textContaining('livres');
    await tester.ensureVisible(livre.last);
    await tester.pump();
    await tester.tap(livre.last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(FolhaComRodape), findsOneWidget);
    final botao = find.descendant(of: find.byType(FolhaComRodape), matching: find.byType(BotaoAcao));
    final r = tester.getRect(botao);
    expect(r.bottom, lessThanOrEqualTo(667));
    expect(r.top, greaterThan(400), reason: 'no pé da folha');
    // Nada por cima dele (a barra do app ficava na frente).
    await tester.tap(botao);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(FolhaComRodape), findsNothing);
    await fechar(tester);
  });

  group('G14 e N15: faixa do alto', () {
    Future<void> montar(WidgetTester tester, EstadoConexao e, {String aviso = ''}) async {
      final repo = novoRepo();
      await abrir(tester,
          repo: repo,
          inicio: InicioSessao(morador: await ler(tester, () => repo.moradorDe('302'))),
          rota: '/m/inicio',
          conexao: Stream.value(e),
          geral: ConfigPlataforma(avisoGeral: aviso));
    }

    testWidgets('em dia, nada aparece', (tester) async {
      await montar(tester, EstadoConexao.online);
      expect(find.textContaining('Sem conexão'), findsNothing);
      expect(find.textContaining('versão nova'), findsNothing);
      await fechar(tester);
    });

    testWidgets('sem conexão diz de que hora são os dados', (tester) async {
      await montar(tester, EstadoConexao(semConexaoDesde: hoje(18, 40)));
      expect(find.text('Sem conexão, mostrando dados de 18:40'), findsOneWidget);
      await fechar(tester);
    });

    testWidgets('app antigo oferece atualizar', (tester) async {
      await montar(tester, const EstadoConexao(desatualizado: true));
      expect(find.text('Há uma versão nova, toque para atualizar'), findsOneWidget);
      await fechar(tester);
    });

    testWidgets('o aviso geral aparece e dá para fechar', (tester) async {
      await montar(tester, EstadoConexao.online, aviso: 'Manutenção no domingo às 8h.');
      expect(find.text('Manutenção no domingo às 8h.'), findsOneWidget);
      await tester.tap(find.byTooltip('Fechar aviso'));
      await tester.pump();
      expect(find.text('Manutenção no domingo às 8h.'), findsNothing);
      await fechar(tester);
    });

    test('dados de outro dia dizem o dia', () {
      expect(textoConexao(EstadoConexao(semConexaoDesde: emDias(-1, 18, 40)), hoje(9)),
          'Sem conexão, mostrando dados de ontem, 18:40');
    });
  });
}
