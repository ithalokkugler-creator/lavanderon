import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:lavanderon/core/navegador.dart' show primeiroPasso, passosParaTras;
import 'package:lavanderon/domain/models/models.dart';
import 'package:lavanderon/app/providers.dart';
import 'package:lavanderon/ui/demo/demo_overlay.dart';
import 'package:lavanderon/ui/widgets/base.dart';

import 'util_demo.dart';
import 'util_telas.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('pt_BR');
    await carregarFonte();
  });

  testWidgets('Início no celular: "SUA PRÓXIMA RESERVA" em uma linha, com o tempo à direita', (tester) async {
    for (final letra in [1.0, 2.0]) {
      await abrirApp(tester, repo: novoRepo(), morador: maria, rota: '/m/inicio', letra: letra);
      final titulo = tester.getRect(find.text('SUA PRÓXIMA RESERVA'));
      final cartao = tester.getRect(find.ancestor(of: find.text('SUA PRÓXIMA RESERVA'), matching: find.byType(CartaoBase)).first);
      final etiqueta = tester.getRect(find.descendant(of: find.byType(TituloComEtiqueta), matching: find.byType(Selo)));
      if (letra == 1) {
        expect(titulo.height, lessThan(22), reason: 'uma linha só');
        expect(etiqueta.center.dy, closeTo(titulo.center.dy, 1));
        expect(cartao.right - etiqueta.right, closeTo(titulo.left - cartao.left, 1), reason: 'mesma margem dos dois lados');
      }
      expect(tester.takeException(), isNull);
      await fecharApp(tester);
    }
  });

  testWidgets('com uma só máquina livre, a folha mostra qual será em vez de perguntar', (tester) async {
    final repo = novoRepo();
    await noMotor(tester, () async {
      final vizinhos = {for (final m in await repo.moradores().first) if (m.aptoId != '302' && m.aptoId != '508') m.aptoId: m}.values.toList();
      for (final (i, n) in [1, 2, 3, 4, 6].indexed) {
        await repo.reservar(quem: vizinhos[i], inicio: emDias(4, 10), tipo: TipoMaquina.lavadora, maquinaId: 'lav$n');
      }
      return true;
    });
    await abrirApp(tester, repo: repo, morador: maria, rota: '/m/reservar', tela: computador);
    await tocar(tester, find.textContaining('seg'));
    await tocar(tester, find.textContaining('10:00–11'));
    expect(find.text('Lavadora 5, a única livre nesse horário'), findsOneWidget);
    expect(find.text('Qual lavadora?'), findsNothing);
    expect(find.text('Qual secadora?'), findsOneWidget, reason: 'secadoras continuam com escolha');
    await tocar(tester, find.textContaining('Reservar lavar'));
    expect(find.textContaining('! Lavadora 5 às 10:00'), findsOneWidget);
    expect(find.textContaining('Reservado para seg, '), findsOneWidget, reason: 'não é hoje: diz o dia');
    await fecharApp(tester);
  });

  testWidgets('agenda no celular: as setas ficam acima do quadro e levam às outras máquinas', (tester) async {
    await abrirApp(tester, repo: novoRepo(), sindico: true, rota: '/sindico/agenda');
    final mais = find.byTooltip('Ver mais máquinas');
    await tester.ensureVisible(mais);
    await assentar(tester);
    final cabecalho = tester.getRect(find.text('Lav 4').first);
    expect(tester.getRect(mais).bottom, lessThanOrEqualTo(cabecalho.top));
    IconButton botao(String dica) => tester.widget(find.ancestor(of: find.byTooltip(dica), matching: find.byType(IconButton)).first);
    expect(botao('Ver as máquinas anteriores').onPressed, isNull, reason: 'está no começo');
    final antes = cabecalho.left;
    await tocar(tester, mais);
    expect(tester.getRect(find.text('Lav 4').first).left, lessThan(antes - 100));
    expect(botao('Ver as máquinas anteriores').onPressed, isNotNull);
    await fecharApp(tester);

    await abrirApp(tester, repo: novoRepo(), sindico: true, rota: '/sindico/agenda', tela: const Size(1440, 900));
    expect(mais, findsNothing, reason: 'todas as máquinas cabem');
    await fecharApp(tester);
  });

  testWidgets('primeira tela com uma folha aberta: voltar fecha a folha em vez de sair', (tester) async {
    final empurrados = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.navigation, (c) async {
      if (c.method == 'routeInformationUpdated' && (c.arguments as Map)['replace'] == false) empurrados.add((c.arguments as Map)['uri'] as String);
      return null;
    });
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.navigation, null);
      primeiroPasso = false;
      passosParaTras = 0;
    });
    await abrirApp(tester, repo: novoRepo(), morador: maria, rota: '/m/inicio');
    Future<void> voltar() async {
      final m = const JSONMethodCodec().encodeMethodCall(const MethodCall('pushRouteInformation', {'location': '/m/inicio', 'state': {'location': '/m/inicio', 'state': {'codec': 'json', 'encoded': 'null'}}}));
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage('flutter/navigation', m, (_) {});
      await assentar(tester);
    }

    empurrados.clear();
    primeiroPasso = true;
    await tocar(tester, find.text('Relatar'));
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(empurrados, ['/m/inicio'], reason: 'o navegador ganha um passo para gastar');
    await voltar();
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('Máquinas agora'), findsOneWidget);
    expect(passosParaTras, 0);

    // Sem nada aberto, o voltar segue para fora do app, sem toque perdido.
    await voltar();
    expect(passosParaTras, 1);

    // Fora da primeira tela o histórico já tem para onde voltar.
    primeiroPasso = false;
    empurrados.clear();
    await tocar(tester, find.text('Relatar'));
    expect(empurrados, isEmpty);
    await fecharApp(tester);
  });

  testWidgets('tablet: "Confirmar reserva" com mais de uma mostra cartões com o dia', (tester) async {
    final c = await abrirApp(tester, repo: novoRepo(), rota: '/tablet', tela: const Size(1024, 768));
    c.read(sessaoProvider.notifier).identificarNoTablet(maria);
    await assentar(tester);
    await tester.tap(find.text('Confirmar reserva'));
    await esperarMotor(tester, () => find.text('Qual reserva?').evaluate().isNotEmpty);
    final opcoes = find.descendant(of: find.byType(AlertDialog), matching: find.byType(CartaoBase));
    expect(opcoes, findsNWidgets(3));
    expect(find.descendant(of: opcoes, matching: find.text('Hoje, 19:00 · pode começar agora')), findsOneWidget);
    expect(find.descendant(of: opcoes, matching: find.text('Amanhã, 10:00 · pode começar agora')), findsOneWidget);
    await tocar(tester, find.text('Amanhã, 10:00 · pode começar agora'));
    await esperarMotor(tester, () => find.textContaining('Sua reserva de amanhã, às 10:00').evaluate().isNotEmpty);
    expect(find.textContaining('Sua reserva de amanhã, às 10:00'), findsOneWidget);
    expect(find.text('45 min'), findsOneWidget);
    await fecharApp(tester);
  });

  testWidgets('aviso na tela: "está pronta" toma o lugar de "pronta em 5 min" e não se repete', (tester) async {
    final repo = novoRepo();
    final c = ProviderContainer(overrides: [
      lavanderonRepositoryProvider.overrideWithValue(repo),
      plataformaRepositoryProvider.overrideWithValue(null),
      inicioSessaoProvider.overrideWithValue(const InicioSessao(morador: maria)),
    ]);
    addTearDown(c.dispose);
    tester.view
      ..physicalSize = celular
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final semantica = tester.ensureSemantics();
    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(builder: (_, child) => DemoOverlay(child: child!), home: const Scaffold()),
    ));
    await noMotor(tester, () async {
      final minha = (await repo.reservasDoApto('302').first).firstWhere((r) => r.status == StatusReserva.agendada && r.inicio == hoje(19));
      await repo.confirmarUso(reservaId: minha.id, quem: maria, duracaoMin: 45, origem: OrigemAcao.app, maquinaId: minha.maquinaId);
      repo.avancarRelogio(const Duration(minutes: 41));
      await Future<void>.delayed(Duration.zero);
      return true;
    });
    await assentar(tester);
    expect(find.textContaining('Sua roupa fica pronta em'), findsOneWidget);
    await noMotor(tester, () async {
      repo.avancarRelogio(const Duration(minutes: 5));
      await Future<void>.delayed(Duration.zero);
      return true;
    });
    await assentar(tester);
    expect(find.textContaining('Sua roupa fica pronta em'), findsNothing);
    expect(find.textContaining('Sua roupa está pronta!'), findsOneWidget, reason: 'só no título');
    expect(find.textContaining('Retire da Lavadora 4.'), findsOneWidget);
    // O leitor de tela via o aviso e o botão da demonstração como um botão só.
    final botao = tester.getSemantics(find.bySemanticsLabel('Abrir o painel de demonstração'));
    expect(botao.rect.width, lessThan(40));
    semantica.dispose();
    await fecharApp(tester);
  });
}
