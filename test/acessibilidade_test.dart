import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:lavanderon/app/providers.dart';
import 'package:lavanderon/app/router.dart';
import 'package:lavanderon/ui/tema/tema.dart';

import 'util_demo.dart';
import 'util_telas.dart';

/// Contraste AA: 4,5:1 para texto normal.
double contraste(Color a, Color b) {
  final (x, y) = (a.computeLuminance(), b.computeLuminance());
  return x > y ? (x + 0.05) / (y + 0.05) : (y + 0.05) / (x + 0.05);
}

const _morador = [
  '/m/inicio', '/m/reservar', '/m/noticias', '/m/tutoriais', '/m/mais', '/m/maquina/lav4', '/m/reservas', '/m/historico',
  '/m/avisos', '/m/roupas', '/m/ocorrencias', '/m/conduta', '/m/sugestoes',
];
const _sindico = [
  '/sindico/painel', '/sindico/agenda', '/sindico/maquinas', '/sindico/qr', '/sindico/roupas', '/sindico/sugestoes',
  '/sindico/ocorrencias', '/sindico/apartamentos', '/sindico/moradores', '/sindico/comunicados', '/sindico/estatisticas', '/sindico/config',
];

/// Acessibilidade (D16 e bloco D): contraste, letra grande e toque.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('pt_BR');
    await carregarFonte();
  });

  group('contraste AA das cores do tema', () {
    const textos = {
      'texto': Cores.texto, 'textoSuave': Cores.textoSuave, 'textoFraco': Cores.textoFraco, 'marca': Cores.marca, 'marcaClara': Cores.marcaClara,
      'aguaEscura': Cores.aguaEscura, 'livre': Cores.livre, 'reservada': Cores.reservada, 'emUso': Cores.emUso, 'pronta': Cores.pronta,
      'semRegistro': Cores.semRegistro, 'problema': Cores.problema, 'indisponivel': Cores.indisponivel,
    };
    test('textos sobre branco, sobre o fundo do app e sobre os fundos claros', () {
      for (final MapEntry(key: nome, value: cor) in textos.entries) {
        for (final fundo in [Colors.white, Cores.fundo, Cores.fundoDe(cor), Cores.fundoDe(Cores.marca)]) {
          expect(contraste(cor, fundo), greaterThanOrEqualTo(4.5), reason: '$nome sobre $fundo');
        }
      }
    });

    test('branco e azul-claro sobre os fundos fortes', () {
      for (final fundo in [
        Cores.marca, Cores.livre, Cores.reservada, Cores.emUso, Cores.pronta, Cores.semRegistro, Cores.problema, Cores.indisponivel,
        ...Cores.degradeMarca.colors, ...Cores.degradeUso.colors, ...Cores.degradePronta.colors,
      ]) {
        expect(contraste(Colors.white, fundo), greaterThanOrEqualTo(4.5), reason: '$fundo');
      }
      for (final fundo in [...Cores.degradeMarca.colors, ...Cores.degradeUso.colors]) {
        expect(contraste(Cores.claroSuave, fundo), greaterThanOrEqualTo(4.5), reason: '$fundo');
      }
    });
  });

  group('na tela:', () {
    const alvo = MinimumTapTargetGuideline(size: Size(Medidas.alvo, Medidas.alvo), link: 'WCAG 2.5.5');

    Future<void> conferir(WidgetTester tester) async {
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(alvo));
    }

    for (final rota in ['/entrar', ..._morador, ..._sindico]) {
      testWidgets('contraste, rótulos e alvos em $rota', (tester) async {
        final semantica = tester.ensureSemantics();
        final sindico = rota.startsWith('/sindico');
        await abrirApp(tester, repo: novoRepo(), morador: rota.startsWith('/m/') ? maria : null, sindico: sindico, rota: rota);
        await conferir(tester);
        semantica.dispose();
        await fecharApp(tester);
      });
    }

    testWidgets('o leitor de tela fala o nome inteiro da marca', (tester) async {
      final semantica = tester.ensureSemantics();
      await abrirApp(tester, repo: novoRepo(), rota: '/entrar');
      expect(find.bySemanticsLabel(RegExp(r'^CicloCerto')), findsWidgets);
      expect(find.bySemanticsLabel(RegExp(r'CicloCert$', multiLine: true)), findsNothing);
      semantica.dispose();
      await fecharApp(tester);
    });

    testWidgets('contraste, rótulos e alvos no painel do tablet', (tester) async {
      final semantica = tester.ensureSemantics();
      final c = await abrirApp(tester, repo: novoRepo(), tela: const Size(1024, 768));
      c.read(sessaoProvider.notifier).modoTablet();
      c.read(routerProvider).go('/tablet');
      await assentar(tester);
      await conferir(tester);
      semantica.dispose();
      await fecharApp(tester);
    });
  });

  for (final letra in const [1.3, 2.0]) {
    group('letra do aparelho em ${letra}x cabe em:', () {
      for (final rota in ['/entrar', ..._morador, ..._sindico]) {
        testWidgets(rota, (tester) async {
          await abrirApp(tester, repo: novoRepo(), morador: rota.startsWith('/m/') ? maria : null, sindico: rota.startsWith('/sindico'), rota: rota, letra: letra);
          final rolagens = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down);
          for (var i = 0; i < 12 && rolagens.evaluate().isNotEmpty; i++) {
            await tester.drag(rolagens.first, const Offset(0, -600), warnIfMissed: false);
            await tester.pump(const Duration(milliseconds: 60));
          }
          await fecharApp(tester);
        });
      }

      testWidgets('tablet', (tester) async {
        final c = await abrirApp(tester, repo: novoRepo(), tela: const Size(1024, 768), letra: letra);
        c.read(sessaoProvider.notifier).modoTablet();
        c.read(routerProvider).go('/tablet');
        await assentar(tester);
        await fecharApp(tester);
      });
    });
  }
}
