import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:lavanderon/app/providers.dart';
import 'package:lavanderon/app/router.dart';
import 'package:lavanderon/data/demo/seed_conteudo.dart';
import 'package:lavanderon/domain/models/models.dart';
import 'package:lavanderon/ui/telas/morador/inicio_tela.dart';
import 'package:lavanderon/ui/tema/tema.dart';
import 'package:lavanderon/ui/widgets/base.dart';
import 'package:lavanderon/ui/widgets/kpi.dart';
import 'package:lavanderon/ui/widgets/maquina_widgets.dart';
import 'package:lavanderon/ui/widgets/mensagens.dart';

import 'util_demo.dart';
import 'util_telas.dart';

/// Layout e acabamento (seção 3 da auditoria, D1 a D16).
void main() {
  setUpAll(() async {
    await initializeDateFormatting('pt_BR');
    await carregarFonte();
  });

  Maquina maquina(int i, {TipoMaquina tipo = TipoMaquina.lavadora}) =>
      Maquina(id: '${tipo.name}$i', nome: '${tipo.rotulo} $i', nomeCurto: 'L$i', tipo: tipo, ordem: i, cicloMin: 45);

  group('D2 e D13: colunas dos cartões de máquina', () {
    test('a última linha nunca fica com uma sobra maior que a necessária', () {
      // (máquinas, quantas colunas cabem) → colunas.
      const casos = {
        (4, 2): 2, (4, 3): 2, (4, 4): 4, (4, 6): 4,
        (5, 2): 2, (5, 3): 3, (5, 4): 3, (5, 6): 5,
        (6, 2): 2, (6, 3): 3, (6, 4): 3, (6, 5): 3, (6, 6): 6,
        (7, 2): 2, (7, 4): 4, (7, 5): 4, (7, 6): 4,
        (8, 2): 2, (8, 4): 4, (8, 5): 4, (8, 6): 4,
        (10, 2): 2, (10, 4): 4, (10, 5): 5, (10, 6): 5,
        (1, 4): 2, (3, 1): 1,
      };
      for (final MapEntry(key: (n, cabem), value: esperado) in casos.entries) {
        expect(colunasPara(n, cabem), esperado, reason: '$n máquinas, cabem $cabem colunas');
      }
    });

    for (final largura in const [343.0, 700.0, 1100.0]) {
      for (final n in const [4, 5, 6, 7, 8, 10]) {
        testWidgets('$n máquinas em ${largura.round()} px: linhas com a mesma altura e sem vazio embaixo', (tester) async {
          tester.view
            ..physicalSize = Size(largura, 1600)
            ..devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          await tester.pumpWidget(MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: GradeMaquinas(maquinas: [for (var i = 1; i <= n; i++) maquina(i)], agora: inicioTeste, onTap: (_) {}),
              ),
            ),
          ));
          final caixas = [for (final e in find.byType(CartaoMaquina).evaluate()) tester.getRect(find.byWidget(e.widget))];
          expect(caixas.length, n);
          for (final c in caixas) {
            expect(caixas.where((x) => x.top == c.top && x.height != c.height), isEmpty);
            // Antes eram 168 px fixos, com metade em branco.
            expect(c.height, lessThan(130));
          }
          // No celular, a máquina que sobra usa a linha toda.
          if (largura < 400 && n.isOdd) expect(caixas.last.width, greaterThan(caixas.first.width * 1.9));
        });
      }
    }

    testWidgets('a situação é a maior letra do cartão e vem com ícone', (tester) async {
      await abrirApp(tester, repo: novoRepo(), morador: maria, rota: '/m/inicio');
      final cartao = find.byType(CartaoMaquina).first;
      double letra(String t) => tester.widget<Text>(find.descendant(of: cartao, matching: find.textContaining(t))).style!.fontSize!;
      expect(letra('Em uso'), greaterThan(letra('Lavadora 1') + 3));
      expect(letra('Em uso'), greaterThan(letra('Pronta') + 3));
      final livre = find.byType(CartaoMaquina).at(1);
      expect(find.descendant(of: livre, matching: find.byIcon(Icons.check_circle_rounded)), findsOneWidget);
      await fecharApp(tester);
    });
  });

  group('D8: painel do tablet', () {
    Future<void> abrirTablet(WidgetTester tester, Size tela) async {
      final c = await abrirApp(tester, repo: novoRepo(), tela: tela);
      c.read(sessaoProvider.notifier).modoTablet();
      c.read(routerProvider).go('/tablet');
      await assentar(tester);
    }

    for (final tela in const [Size(1024, 768), Size(1280, 800), Size(768, 1024)]) {
      testWidgets('12 máquinas, ações e relógio sem rolar em ${tela.width.round()}×${tela.height.round()}', (tester) async {
        await abrirTablet(tester, tela);
        final cartoes = find.byType(CartaoMaquina).evaluate().toList();
        expect(cartoes.length, 12);
        final acoes = tester.getRect(find.text('Usar máquina agora')).top;
        for (final e in cartoes) {
          expect(tester.getRect(find.byWidget(e.widget)).bottom, lessThan(acoes - 8));
        }
        for (final t in ['Usar máquina agora', 'Confirmar reserva', 'Reservar', 'Roupa na máquina', 'Relatar problema', 'Tutoriais e notícias', '18:40']) {
          final r = tester.getRect(find.text(t));
          expect(r.bottom <= tela.height && r.top >= 0, isTrue, reason: t);
        }
        // Legível a distância: a situação nunca fica menor que 20.
        final livre = tester.widget<Text>(find.descendant(of: find.byType(CartaoMaquina), matching: find.text('Livre')).first);
        expect(livre.style!.fontSize, greaterThanOrEqualTo(23));
        await fecharApp(tester);
      });
    }

    testWidgets('continua sem rolar com alguém identificado', (tester) async {
      await abrirTablet(tester, const Size(1024, 768));
      final c = ProviderScope.containerOf(tester.element(find.byType(CartaoMaquina).first), listen: false);
      c.read(sessaoProvider.notifier).identificarNoTablet(maria);
      await assentar(tester);
      expect(find.textContaining('Usando como: Maria'), findsOneWidget);
      final acoes = tester.getRect(find.text('Usar máquina agora')).top;
      expect(tester.getRect(find.byType(CartaoMaquina).last).bottom, lessThan(acoes - 8));
      await fecharApp(tester);
    });
  });

  group('D9: a mensagem não cobre botões', () {
    void nadaCoberto(WidgetTester tester, String texto) {
      final msg = tester.getRect(find.ancestor(of: find.text(texto), matching: find.byType(Material)).first);
      final botoes = find.byWidgetPredicate((w) => w is ButtonStyleButton || w is NavigationDestination || (w is CartaoBase && w.onTap != null) || (w is InkWell && w.onTap != null));
      for (final e in botoes.evaluate()) {
        if (find.ancestor(of: find.byWidget(e.widget), matching: find.byType(FaixaMensagem)).evaluate().isNotEmpty) continue;
        final lista = find.ancestor(of: find.byWidget(e.widget), matching: find.byType(Scrollable));
        var r = tester.getRect(find.byWidget(e.widget));
        // O que rolou para fora da lista não está na tela.
        if (lista.evaluate().isNotEmpty) r = r.intersect(tester.getRect(lista.last));
        if (r.width <= 0 || r.height <= 0) continue;
        expect(r.overlaps(msg), isFalse, reason: '${e.widget} em $r, mensagem em $msg');
      }
    }

    const texto = 'Reservado! Lavadora 2, hoje, 19:00–20:00. Confirme o uso até 19:15.';
    for (final tela in const [Size(320, 568), celular, Size(667, 375), computador]) {
      testWidgets('app em ${tela.width.round()}×${tela.height.round()}', (tester) async {
        await abrirApp(tester, repo: novoRepo(), tela: tela, morador: maria, rota: '/m/inicio');
        mostrarSucesso(tester.element(find.text('Máquinas agora')), texto);
        await assentar(tester);
        nadaCoberto(tester, texto);
        await tester.pump(const Duration(seconds: 5));
        await assentar(tester);
        expect(find.text(texto), findsNothing);
        await fecharApp(tester);
      });
    }

    for (final tela in const [Size(1024, 768), Size(768, 1024)]) {
      testWidgets('tablet em ${tela.width.round()}×${tela.height.round()}: nada sai do lugar', (tester) async {
        final c = await abrirApp(tester, repo: novoRepo(), tela: tela);
        c.read(sessaoProvider.notifier).modoTablet();
        c.read(routerProvider).go('/tablet');
        await assentar(tester);
        final antes = tester.getRect(find.byType(CartaoMaquina).last);
        mostrarSucesso(tester.element(find.byType(CartaoMaquina).first), texto);
        await assentar(tester);
        nadaCoberto(tester, texto);
        expect(tester.getRect(find.byType(CartaoMaquina).last), antes);
        expect(find.text('18:40'), findsOneWidget, reason: 'o relógio continua à vista');
        await fecharApp(tester);
      });
    }
  });

  testWidgets('D1: "Relatar" fica no cabeçalho, fora dos cartões', (tester) async {
    for (final tela in const [Size(320, 568), celular, computador]) {
      await abrirApp(tester, repo: novoRepo(), tela: tela, morador: maria, rota: '/m/inicio');
      expect(find.byType(FloatingActionButton), findsNothing);
      final botao = tela.width < 350 ? find.byTooltip('Relatar') : find.text('Relatar');
      expect(find.ancestor(of: botao, matching: find.byType(AppBar)), findsOneWidget);
      await tester.tap(botao);
      await assentar(tester);
      expect(find.text('Problema em uma máquina'), findsOneWidget);
      await fecharApp(tester);
    }
  });

  group('D14: celular deitado e telas mínimas, sem corte', () {
    for (final tela in const [Size(932, 430), Size(667, 375), Size(320, 568), Size(768, 1024), Size(1024, 768), Size(1440, 900)]) {
      final nome = '${tela.width.round()}×${tela.height.round()}';
      testWidgets('entrada, Início, Reservar e folha em $nome', (tester) async {
        await abrirApp(tester, repo: novoRepo(), tela: tela);
        for (final modo in ['Morador', 'Síndico', 'Tablet']) {
          await tocar(tester, find.text(modo));
          // O rótulo inteiro à vista ("Morador" era cortado).
          final r = tester.getRect(find.text(modo));
          expect(r.left >= 0 && r.right <= tela.width && r.width > 30, isTrue);
        }
        await fecharApp(tester);

        final c = await abrirApp(tester, repo: novoRepo(), tela: tela, morador: maria, rota: '/m/inicio');
        await tocar(tester, find.text('Começar agora'));
        await esperarMotor(tester, () => find.textContaining('Começar · ').evaluate().isNotEmpty);
        // O botão da folha está sempre à vista, sem rolar.
        final comecar = tester.getRect(find.textContaining('Começar · '));
        expect(comecar.bottom, lessThanOrEqualTo(tela.height));
        Navigator.of(tester.element(find.textContaining('Começar · '))).pop();
        await assentar(tester);
        c.read(routerProvider).go('/m/reservar');
        await assentar(tester);
        await tocar(tester, find.text('20:00–21:00'));
        final reservar = tester.getRect(find.textContaining('Reservar').last);
        expect(reservar.bottom, lessThanOrEqualTo(tela.height));
        await fecharApp(tester);
      });
    }

    testWidgets('deitado, o menu fica ao lado e sobra altura para o conteúdo', (tester) async {
      await abrirApp(tester, repo: novoRepo(), tela: const Size(667, 375), morador: maria, rota: '/m/inicio');
      expect(find.byType(NavigationBar), findsNothing);
      for (final aba in ['Reservar', 'Notícias', 'Tutoriais', 'Mais']) {
        expect(tester.getRect(find.text(aba).first).bottom, lessThan(375));
      }
      await fecharApp(tester);
    });
  });

  testWidgets('B: "Máquinas agora" aparece sem rolar no celular, com próxima reserva e aviso urgente', (tester) async {
    await abrirApp(tester, repo: novoRepo(), morador: maria, rota: '/m/inicio');
    expect(find.text('Editar agendamento ou relatar problema'), findsOneWidget);
    final rodape = tester.getRect(find.byType(NavigationBar)).top;
    expect(tester.getRect(find.byType(CartaoMaquina).first).bottom, lessThan(rodape));
    await fecharApp(tester);
  });

  testWidgets('B: títulos e cartões começam na mesma margem', (tester) async {
    for (final tela in const [celular, Size(768, 1024)]) {
      for (final (rota, titulo) in [('/m/noticias', 'Notícias'), ('/m/reservar', 'Reservar'), ('/m/mais', 'Mais'), ('/m/tutoriais', 'Tutoriais')]) {
        await abrirApp(tester, repo: novoRepo(), tela: tela, morador: maria, rota: rota);
        final x = tester.getRect(find.descendant(of: find.byType(AppBar), matching: find.text(titulo))).left;
        expect(tester.getRect(find.byType(CartaoBase).first).left, x, reason: '$rota em ${tela.width}');
        await fecharApp(tester);
      }
    }
  });

  testWidgets('D4: no celular, as ocorrências vêm antes das máquinas no painel do síndico', (tester) async {
    await abrirApp(tester, repo: novoRepo(), sindico: true, rota: '/sindico/painel');
    final ocorrencias = tester.getRect(find.text('Ocorrências abertas')).top;
    await tester.scrollUntilVisible(find.text('Máquinas agora'), 200, scrollable: find.byType(Scrollable).last);
    expect(ocorrencias, lessThan(celular.height), reason: 'visível sem rolar');
    await fecharApp(tester);
  });

  testWidgets('D3: os filtros de Ocorrências ficam numa linha só no celular', (tester) async {
    await abrirApp(tester, repo: novoRepo(), sindico: true, rota: '/sindico/ocorrencias');
    final topos = {for (final e in find.byType(ChoiceChip).evaluate()) tester.getRect(find.byWidget(e.widget)).top};
    expect(topos.length, 1);
    await fecharApp(tester);
  });

  testWidgets('D5: cancelar e reservar direto de "Minhas reservas"', (tester) async {
    final c = await abrirApp(tester, repo: novoRepo(), morador: maria, rota: '/m/reservas');
    final antes = find.text('Cancelar reserva').evaluate().length;
    expect(antes, greaterThan(0));
    await tocar(tester, find.text('Cancelar reserva'));
    expect(find.text('Cancelar reserva?'), findsOneWidget);
    await tocar(tester, find.widgetWithText(FilledButton, 'Cancelar reserva'));
    await esperarMotor(tester, () => find.text('Cancelar reserva').evaluate().length < antes);
    expect(find.text('Cancelar reserva').evaluate().length, lessThan(antes));
    await tocar(tester, find.text('Fazer nova reserva'));
    expect(c.read(routerProvider).state.uri.path, '/m/reservar');
    await fecharApp(tester);
  });

  testWidgets('D12: números do painel com a mesma altura na linha', (tester) async {
    for (final rota in ['/sindico/painel', '/sindico/estatisticas']) {
      for (final tela in const [celular, computador]) {
        await abrirApp(tester, repo: novoRepo(), tela: tela, sindico: true, rota: rota);
        final cartoes = find.descendant(of: find.byType(GradeKpis), matching: find.byType(CartaoBase));
        final caixas = [for (final e in cartoes.evaluate()) tester.getRect(find.byWidget(e.widget))];
        expect(caixas.length, 4);
        for (final c in caixas) {
          expect(caixas.where((x) => x.top == c.top && x.height != c.height), isEmpty);
        }
        await fecharApp(tester);
      }
    }
  });

  testWidgets('C: a mesma conta de ocorrências abertas no painel, no menu e nas estatísticas', (tester) async {
    final repo = novoRepo();
    final abertas = (await noMotor(tester, () => repo.ocorrencias().first)).where((o) => o.aberta).length;
    final c = await abrirApp(tester, repo: repo, tela: computador, sindico: true, rota: '/sindico/estatisticas');
    expect(find.descendant(of: find.byType(GradeKpis), matching: find.text('$abertas')), findsOneWidget);
    c.read(routerProvider).go('/sindico/ocorrencias');
    await assentar(tester);
    expect(find.text('Abertas ($abertas)'), findsOneWidget);
    expect(find.descendant(of: find.widgetWithText(ListTile, 'Ocorrências'), matching: find.text('$abertas')), findsOneWidget);
    await fecharApp(tester);
  });

  testWidgets('E: um segundo a mais não refaz a tela; um minuto refaz', (tester) async {
    final relogio = StreamController<DateTime>.broadcast();
    addTearDown(relogio.close);
    await abrirApp(tester, repo: novoRepo(), morador: maria, rota: '/m/inicio', mais: [agoraProvider.overrideWith((ref) => relogio.stream)]);
    relogio.add(inicioTeste);
    await assentar(tester);
    var refeitas = 0;
    debugOnRebuildDirtyWidget = (e, _) {
      if (e.widget is InicioTela) refeitas++;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    relogio.add(inicioTeste.add(const Duration(seconds: 1)));
    await assentar(tester);
    expect(refeitas, 0);
    relogio.add(inicioTeste.add(const Duration(minutes: 1)));
    await assentar(tester);
    debugOnRebuildDirtyWidget = null;
    expect(refeitas, greaterThan(0));
    expect(find.textContaining('18:41'), findsWidgets);
    await fecharApp(tester);
  });

  testWidgets('D: na entrada, a tecla Tab segue a ordem da tela e o Enter entra', (tester) async {
    final c = await abrirApp(tester, repo: novoRepo(), tela: computador);
    final campos = find.byType(TextField);
    await tester.tap(campos.at(0));
    await tester.enterText(campos.at(0), '302');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(tester.widget<EditableText>(find.byType(EditableText).at(1)).focusNode.hasFocus, isTrue);
    await tester.enterText(campos.at(1), 'Maria');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    final foco = primaryFocus!.context!;
    expect(find.descendant(of: find.byType(BotaoAcao).first, matching: find.byElementPredicate((e) => e == foco)), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await esperarMotor(tester, () => c.read(sessaoProvider).morador != null);
    expect(c.read(sessaoProvider).morador?.nome, 'Maria');
    await fecharApp(tester);
  });

  test('C: o sábado da dedetização é sempre o próximo, nunca hoje', () {
    String data(int d, int m, int a) => sabadoDaDedetizacao(DateTime(a, m, d, 18, 40));
    expect(data(12, 12, 2026), '19/12', reason: 'sábado: o da outra semana');
    expect(data(11, 12, 2026), '12/12', reason: 'sexta: amanhã');
    expect(data(13, 12, 2026), '19/12', reason: 'domingo');
    expect(data(30, 12, 2026), '02/01', reason: 'virada do ano');
    final n = noticiasVision(DateTime(2026, 12, 12, 18, 40)).first;
    expect(n.id, 'n1');
    expect(n.titulo, 'Dedetização no sábado, 19/12');
  });

  test('D16: a tela da marca some quando o app aparece', () {
    final html = File('web/index.html').readAsStringSync();
    expect(html, contains("addEventListener('flutter-first-frame'"));
    // Mesmo fundo do app: a troca não pisca.
    final fundo = Cores.fundo.toARGB32().toRadixString(16).substring(2).toUpperCase();
    expect('background: #$fundo'.allMatches(html).length, 2);
  });
}
