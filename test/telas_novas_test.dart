import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:lavanderon/app/providers.dart';
import 'package:lavanderon/app/router.dart';
import 'package:lavanderon/core/navegador_stub.dart';
import 'package:lavanderon/core/navegador_tipos.dart';
import 'package:lavanderon/domain/models/models.dart';
import 'package:lavanderon/ui/widgets/base.dart';

import 'util_demo.dart';
import 'util_telas.dart';

/// Alguém da equipe com só estas permissões.
MembroEquipe _equipe(Set<String> p) => MembroEquipe(uid: 'u1', nome: 'Beto', papel: 'zelador', permissoes: p);

/// As telas novas da Parte 2 no celular (375) e no computador (1280), com uma
/// fonte de verdade: nada pode passar da borda, e cada função é usada como a
/// pessoa usaria.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('pt_BR');
    await carregarFonte();
  });

  const tamanhos = {'celular': celular, 'computador': computador};

  /// Rola a página inteira: o que está fora da tela também precisa caber.
  Future<void> rolarTudo(WidgetTester tester) async {
    final rolagens = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down);
    if (rolagens.evaluate().isEmpty) return;
    for (var i = 0; i < 12; i++) {
      await tester.drag(rolagens.first, const Offset(0, -600), warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  for (final tela in const [Size(1180, 820), Size(800, 1280)]) {
    testWidgets('cabe no tablet da parede (${tela.width.round()} x ${tela.height.round()})', (tester) async {
      final c = await abrirApp(tester, repo: novoRepo(), tela: tela);
      c.read(sessaoProvider.notifier).modoTablet();
      c.read(routerProvider).go('/tablet');
      await assentar(tester);
      expect(find.text('ABERTA'), findsOneWidget);
      expect(find.textContaining('24 h'), findsNothing);
      await rolarTudo(tester);
      await fecharApp(tester);
    });
  }

  for (final MapEntry(key: aparelho, value: tela) in tamanhos.entries) {
    group('cabe na tela do $aparelho:', () {
      for (final rota in [
        '/m/inicio', '/m/reservar', '/m/noticias', '/m/tutoriais', '/m/mais', '/m/maquina/lav4', '/m/reservas', '/m/historico',
        '/m/avisos', '/m/roupas', '/m/ocorrencias', '/m/conduta', '/m/sugestoes',
      ]) {
        testWidgets(rota, (tester) async {
          final c = await abrirApp(tester, repo: novoRepo(), tela: tela, morador: maria, rota: rota);
          expect(c.read(routerProvider).state.uri.path, rota);
          await rolarTudo(tester);
          await fecharApp(tester);
        });
      }
      for (final rota in [
        '/sindico/painel', '/sindico/agenda', '/sindico/maquinas', '/sindico/qr', '/sindico/roupas', '/sindico/sugestoes',
        '/sindico/ocorrencias', '/sindico/apartamentos', '/sindico/moradores', '/sindico/comunicados', '/sindico/estatisticas', '/sindico/config',
      ]) {
        testWidgets(rota, (tester) async {
          final c = await abrirApp(tester, repo: novoRepo(), tela: tela, sindico: true, rota: rota);
          expect(c.read(routerProvider).state.uri.path, rota);
          await rolarTudo(tester);
          await fecharApp(tester);
        });
      }
    });

    group('usar no $aparelho:', () {
      setUp(() {
        arquivosBaixados.clear();
        paginasImpressas.clear();
        linksAbertos.clear();
      });

      testWidgets('N2: síndico responde a sugestão e o morador vê', (tester) async {
        final repo = novoRepo();
        await abrirApp(tester, repo: repo, tela: tela, sindico: true, rota: '/sindico/sugestoes');
        await tocar(tester, find.text('Colocar um varal dentro da lavanderia'));
        await tocar(tester, find.widgetWithText(ChoiceChip, 'Planejada').last);
        await tester.enterText(find.byType(TextField).last, 'Compramos o varal, chega em dezembro.');
        await assentar(tester);
        await tocar(tester, find.text('Salvar e avisar o morador'));
        expect(find.textContaining('Resposta salva'), findsOneWidget);
        expect(find.textContaining('Compramos o varal'), findsOneWidget);
        await fecharApp(tester);
        await abrirApp(tester, repo: repo, tela: tela, morador: maria, rota: '/m/sugestoes');
        expect(find.textContaining('Compramos o varal'), findsOneWidget);
        await fecharApp(tester);
      });

      testWidgets('N3: marcar fechamento, o morador vê, e cancelar', (tester) async {
        final repo = novoRepo();
        await abrirApp(tester, repo: repo, tela: tela, sindico: true, rota: '/sindico/painel');
        await tocar(tester, find.text('Marcar fechamento'));
        expect(find.textContaining('sem penalidade'), findsOneWidget, reason: 'prévia antes de confirmar');
        final confirmar = find.widgetWithText(FilledButton, 'Marcar fechamento');
        await tocar(tester, confirmar);
        expect(find.textContaining('Escreva o motivo'), findsOneWidget);
        await tester.enterText(find.byType(TextField).last, 'Troca do piso');
        await tocar(tester, confirmar);
        expect(find.textContaining('Fechamento marcado.'), findsOneWidget);
        expect(find.text('Próximos fechamentos'), findsOneWidget);
        await fecharApp(tester);

        await abrirApp(tester, repo: repo, tela: tela, morador: maria, rota: '/m/inicio');
        expect(find.textContaining('Vai fechar: '), findsOneWidget);
        expect(find.text('Troca do piso'), findsOneWidget);
        await tocar(tester, find.text('Reservar').last);
        await tocar(tester, find.text('Amanhã'));
        expect(find.text('Fechada'), findsWidgets);
        await fecharApp(tester);

        await abrirApp(tester, repo: repo, tela: tela, sindico: true, rota: '/sindico/painel');
        await tocar(tester, find.widgetWithText(TextButton, 'Cancelar'));
        await tocar(tester, find.text('Cancelar fechamento'));
        expect(find.textContaining('Fechamento cancelado'), findsOneWidget);
        expect(find.text('Próximos fechamentos'), findsNothing);
        await fecharApp(tester);
      });

      testWidgets('N4: adicionar a reserva à agenda', (tester) async {
        final repo = novoRepo();
        final r = await noMotor(tester, () => repo.reservaDe('lav4', hoje(19)));
        await abrirApp(tester, repo: repo, tela: tela, morador: maria, rota: '/m/reserva/${r.id}');
        await tocar(tester, find.text('Adicionar à agenda'));
        await esperarMotor(tester, () => arquivosBaixados.isNotEmpty);
        expect(arquivosBaixados.single.nome, 'lavanderia-2026-11-26-19h00.ics');
        expect(arquivosBaixados.single.conteudo, contains('SUMMARY:Lavar roupa: Lavadora 4\r\n'));
        await fecharApp(tester);
      });

      testWidgets('N5: ligar o aviso em Mais, com a explicação certa', (tester) async {
        addTearDown(() => permissaoNotificacao = PermissaoNotificacao.semSuporte);
        permissaoNotificacao = PermissaoNotificacao.negada;
        await abrirApp(tester, repo: novoRepo(), tela: tela, morador: maria, rota: '/m/mais');
        final opcao = find.text('Avisar quando minha roupa ficar pronta');
        expect(find.textContaining('estão bloqueadas'), findsNothing, reason: 'desligado não mostra problema');
        await tocar(tester, opcao);
        expect(find.textContaining('estão bloqueadas neste navegador'), findsOneWidget);
        await tocar(tester, opcao);
        expect(find.textContaining('estão bloqueadas neste navegador'), findsNothing);
        await fecharApp(tester);
      });

      testWidgets('N6: exportar a planilha, e só com permissão', (tester) async {
        final repo = novoRepo();
        await abrirApp(tester, repo: repo, tela: tela, sindico: true, rota: '/sindico/estatisticas');
        await tocar(tester, find.textContaining('Exportar'));
        await tocar(tester, find.widgetWithText(ChoiceChip, 'Últimos 30 dias'));
        await tocar(tester, find.text('Baixar CSV'));
        await esperarMotor(tester, () => arquivosBaixados.isNotEmpty);
        expect(arquivosBaixados.single.nome, 'reservas-vision-2026-10-28-a-2026-11-26.csv');
        expect(arquivosBaixados.single.conteudo, contains(';302;Maria;'));
        expect(find.textContaining('Planilha baixada com'), findsOneWidget);
        await fecharApp(tester);

        await abrirApp(tester, repo: repo, tela: tela, sindico: true, membro: _equipe({Permissoes.estatisticasVer}), rota: '/sindico/estatisticas');
        expect(find.textContaining('Exportar'), findsNothing);
        await fecharApp(tester);
      });

      testWidgets('N7: adicionar, renomear, desativar e reativar', (tester) async {
        final repo = novoRepo();
        await abrirApp(tester, repo: repo, tela: tela, sindico: true, rota: '/sindico/maquinas');
        await tocar(tester, find.text('Adicionar máquina'));
        await tester.enterText(find.byType(TextField).last, 'Lavadora 1');
        await tocar(tester, find.text('Adicionar'));
        expect(find.byType(AlertDialog), findsOneWidget, reason: 'nome repetido: a janela explica e não fecha');
        await tester.enterText(find.byType(TextField).last, 'Lavadora do fundo');
        await tocar(tester, find.text('Adicionar'));
        expect(find.textContaining('Lavadora do fundo adicionada'), findsOneWidget);

        await tocar(tester, find.text('Lavadora do fundo'));
        await tocar(tester, find.text('Renomear'));
        await tester.enterText(find.byType(TextField).last, 'Lavadora 7');
        await tocar(tester, find.text('Salvar'));
        expect(find.text('Lavadora 7'), findsOneWidget);

        await tocar(tester, find.text('Lavadora 7'));
        await tocar(tester, find.text('Desativar máquina'));
        expect(find.text('Nenhuma reserva afetada'), findsOneWidget);
        await tocar(tester, find.text('Desativar'));
        expect(find.text('Desativadas'), findsOneWidget);

        await tocar(tester, find.text('Lavadora 7'));
        await tocar(tester, find.text('Reativar máquina'));
        expect(find.text('Desativadas'), findsNothing);
        await fecharApp(tester);
      });

      testWidgets('N7: sem estrutura.editar não aparece o cadastro', (tester) async {
        await abrirApp(tester, repo: novoRepo(), tela: tela, sindico: true, membro: _equipe({Permissoes.maquinasOperar}), rota: '/sindico/maquinas');
        expect(find.text('Adicionar máquina'), findsNothing);
        await tocar(tester, find.text('Lavadora 1'));
        expect(find.text('Colocar em manutenção'), findsOneWidget);
        expect(find.text('Renomear'), findsNothing);
        expect(find.text('Desativar máquina'), findsNothing);
        await fecharApp(tester);
      });

      testWidgets('N8: manutenção com previsão escolhida ou sem previsão', (tester) async {
        final repo = novoRepo();
        await abrirApp(tester, repo: repo, tela: tela, sindico: true, rota: '/sindico/maquinas');
        await tocar(tester, find.text('Lavadora 1'));
        await tocar(tester, find.text('Colocar em manutenção'));
        expect(find.textContaining('reservas afetadas').evaluate().length + find.textContaining('reserva afetada').evaluate().length, 1);
        await tocar(tester, find.text('Em 7 dias'));
        await tester.enterText(find.byType(TextField).last, 'Barulho no motor');
        await tocar(tester, find.widgetWithText(FilledButton, 'Colocar em manutenção'));
        expect(find.textContaining('Barulho no motor · previsão'), findsOneWidget);

        await tocar(tester, find.text('Lavadora 1'));
        await tocar(tester, find.text('Mudar previsão da manutenção'));
        await tocar(tester, find.text('Sem previsão'));
        await tocar(tester, find.text('Salvar'));
        expect(find.textContaining('Barulho no motor · sem previsão'), findsOneWidget);
        await fecharApp(tester);
      });

      testWidgets('N10: o morador responde ao aviso de conduta e o síndico vê', (tester) async {
        final repo = novoRepo();
        final eu = await noMotor(tester, () => repo.moradorDe('316'));
        await abrirApp(tester, repo: repo, tela: tela, morador: eu, rota: '/m/inicio');
        await tocar(tester, find.text('Responder'));
        expect(find.text('Roupa de outro morador retirada antes do prazo'), findsOneWidget);
        expect(find.textContaining('108'), findsNothing, reason: 'nunca mostra quem está do outro lado');
        await tocar(tester, find.text('Responder ao síndico'));
        expect(find.textContaining('Escreva a sua resposta'), findsOneWidget);
        await tester.enterText(find.byType(TextField).last, 'Achei que o ciclo já tinha acabado.');
        await tocar(tester, find.text('Responder ao síndico'));
        expect(find.textContaining('Sua resposta: Achei que o ciclo'), findsOneWidget);
        await fecharApp(tester);

        await abrirApp(tester, repo: repo, tela: tela, sindico: true, rota: '/sindico/ocorrencias');
        expect(find.textContaining('Achei que o ciclo já tinha acabado'), findsOneWidget);
        await fecharApp(tester);
      });

      testWidgets('N11: dar baixa numa roupa retirada', (tester) async {
        await abrirApp(tester, repo: novoRepo(), tela: tela, sindico: true, rota: '/sindico/roupas');
        expect(find.text('Parece ser do Ap 205'), findsOneWidget);
        await tocar(tester, find.text('Dar baixa'));
        await tocar(tester, find.widgetWithText(FilledButton, 'Dar baixa'));
        expect(find.text('Nenhuma roupa esperando'), findsOneWidget);
        await fecharApp(tester);
      });

      testWidgets('N12: folha de QR com uma máquina por cartão', (tester) async {
        await abrirApp(tester, repo: novoRepo(), tela: tela, sindico: true, rota: '/sindico/qr');
        await tocar(tester, find.text('Imprimir'));
        expect('class="cartao"'.allMatches(paginasImpressas.single).length, 12);
        expect(paginasImpressas.single, contains('Lavadora 1'));
        await fecharApp(tester);
      });

      testWidgets('N13 e N14: limites e "sua reserva" em Reservar', (tester) async {
        await abrirApp(tester, repo: novoRepo(), tela: tela, morador: maria, rota: '/m/reservar');
        expect(find.textContaining(RegExp(r'\d de \d+ lavage(m|ns).*nesta semana')), findsOneWidget);
        // O horário já está na linha (19:00–20:00): a reserva não o repete.
        final linha = find.ancestor(of: find.text('Sua reserva: Lavadora 4'), matching: find.byType(CartaoBase)).first;
        expect(find.descendant(of: linha, matching: find.text('19:00–20:00')), findsOneWidget);
        await fecharApp(tester);
      });

      testWidgets('N12 e N14: quem abre a máquina da própria reserva já pode começar', (tester) async {
        await abrirApp(tester, repo: novoRepo(), tela: tela, morador: maria, rota: '/m/maquina/lav4');
        expect(find.text('19:00 · Você'), findsOneWidget);
        expect(find.text('Começar agora'), findsOneWidget);
        await fecharApp(tester);
        await abrirApp(tester, repo: novoRepo(), tela: tela, morador: maria, rota: '/m/maquina/lav2');
        expect(find.text('Começar agora'), findsNothing);
        await fecharApp(tester);
      });

      testWidgets('N17: contato do suporte no app do síndico', (tester) async {
        const geral = ConfigPlataforma(whatsappSuporte: '(11) 90000-0000', emailSuporte: 'suporte@exemplo.test');
        await abrirApp(tester, repo: novoRepo(), tela: tela, sindico: true, rota: '/sindico/painel', mais: [geralPlataformaProvider.overrideWith((ref) => Stream.value(geral))]);
        if (tela == celular) await tocar(tester, find.byTooltip('Menu'));
        await tocar(tester, find.text('Falar com o suporte'));
        expect(find.text('suporte@exemplo.test'), findsOneWidget);
        await tocar(tester, find.byTooltip('Abrir'));
        expect(linksAbertos, ['https://wa.me/5511900000000']);
        await fecharApp(tester);
      });

      testWidgets('M1: voltar vai para a tela de origem', (tester) async {
        final c = await abrirApp(tester, repo: novoRepo(), tela: tela, morador: maria, rota: '/m/mais');
        String onde() => c.read(routerProvider).state.uri.toString();
        await tocar(tester, find.text('Histórico'));
        expect(onde(), '/m/historico');
        await tocar(tester, find.byTooltip('Voltar'));
        expect(onde(), '/m/mais');
        await fecharApp(tester);
      });

      testWidgets('M1: quem entrou direto por um link volta para o Início', (tester) async {
        final c = await abrirApp(tester, repo: novoRepo(), tela: tela, morador: maria, rota: '/m/maquina/lav2');
        await tocar(tester, find.byTooltip('Voltar'));
        expect(c.read(routerProvider).state.uri.toString(), '/m/inicio');
        await fecharApp(tester);
      });
    });
  }
}
