import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:lavanderon/app/app.dart';
import 'package:lavanderon/app/providers.dart';
import 'package:lavanderon/app/router.dart';
import 'package:lavanderon/data/demo/demo_lavanderon_repository.dart';
import 'package:lavanderon/data/demo/demo_plataforma_repository.dart';
import 'package:lavanderon/data/demo/relogio_demo.dart';
import 'package:lavanderon/domain/models/models.dart';

import 'util_demo.dart';
import 'util_telas.dart';

const _dono = MembroEquipe(uid: 'dono', nome: 'Você', papel: 'dono', permissoes: Permissoes.todas, plataforma: true);
const _textos = ['', ' ', '302', '410', 'Maria', '😀👩‍👩‍👧', '"aspas"; =1+1', '-5', '0', '99999', 'á é í ã ç', 'a@b.c', 'ana@teste.com', 'Lorem ipsum dolor sit amet consectetur adipiscing elit sed do eiusmod tempor incididunt ut labore et dolore magna aliqua'];

/// Toques sorteados em todas as áreas, com textos estranhos, toque duplo e
/// teclado aberto: nada pode estourar nem dar erro. As sementes são fixas, e
/// a falha mostra o caminho até ela. Rodada longa:
/// `flutter test test/telas_toques_test.dart --dart-define=SEMENTES=5`
void main() {
  setUpAll(() async {
    await initializeDateFormatting('pt_BR');
    await carregarFonte();
  });
  final rotas = {
    'm': ['/m/inicio', '/m/reservar', '/m/noticias', '/m/tutoriais', '/m/mais', '/m/maquina/lav1', '/m/maquina/lav4', '/m/reservas', '/m/historico', '/m/avisos', '/m/roupas', '/m/ocorrencias', '/m/conduta', '/m/sugestoes'],
    's': [for (final r in ['painel', 'agenda', 'maquinas', 'qr', 'roupas', 'sugestoes', 'ocorrencias', 'apartamentos', 'moradores', 'comunicados', 'estatisticas', 'config', 'equipe']) '/sindico/$r'],
    'p': ['/plataforma/painel', '/plataforma/condominios', '/plataforma/novo', '/plataforma/condominio/vision', '/plataforma/ferramentas', '/plataforma/modelos', '/plataforma/auditoria', '/plataforma/config'],
    't': ['/tablet'],
  };
  const passos = int.fromEnvironment('PASSOS', defaultValue: 8);
  const sementes = int.fromEnvironment('SEMENTES', defaultValue: 1);
  const telas = [(Size(375, 812), 1.0), (Size(320, 568), 2.0), (Size(932, 430), 1.3), (Size(1280, 800), 1.0)];
  for (final (tam, letra) in sementes > 1 ? telas : telas.take(2)) {
    for (final e in rotas.entries) {
      for (final inicial in e.value) {
        for (var sem = 0; sem < sementes * (e.key == 't' ? 6 : 1); sem++) {
          testWidgets('${tam.width.round()} $letra $inicial $sem', (tester) async {
            final r = Random(tam.width.round() * 1000 + inicial.length * 10 + sem);
            final trilha = <String>[inicial];
            final achados = <String>[];
            final antigo = FlutterError.onError;
            void achou(Object x, String pilha) {
              final t = x.toString().split('\n').first;
              if (t.contains('is not hit-testable') || t.contains('zero-size')) return;
              // Defeito do Flutter, sem efeito na tela: toque duplo no lápis do calendário.
              if (pilha.contains('_DatePickerDialogState._handleEntryModeToggle')) return;
              final l = pilha.split('\n').where((x) => x.contains('lavanderon/lib/') || x.contains('package:lavanderon/')).take(4).map((x) => x.trim()).join(' | ');
              achados.add('$t @ ${l.isEmpty ? pilha.split('\n').take(8).join(' | ') : l}\n  ${trilha.join(' > ')}');
            }
            FlutterError.onError = (d) => achou(d.exceptionAsString(), d.toString());
            tester.view
              ..physicalSize = tam
              ..devicePixelRatio = 1;
            addTearDown(tester.view.reset);
            tester.platformDispatcher.textScaleFactorTestValue = letra;
            addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
            final repo = novoRepo();
            final plataforma = DemoPlataformaRepository(
              agora: () => inicioTeste,
              fabrica: (d) => DemoLavanderonRepository(relogio: RelogioDemo(agoraReal: () => DateTime(2026, 1, 1), inicioSimulado: inicioTeste), autoTick: false, definicao: d),
            );
            final c = ProviderContainer(overrides: [
              if (e.key != 'p') lavanderonRepositoryProvider.overrideWithValue(repo),
              plataformaRepositoryProvider.overrideWithValue(plataforma),
              inicioSessaoProvider.overrideWithValue(InicioSessao(morador: e.key == 'm' ? maria : null)),
            ]);
            addTearDown(c.dispose);
            await tester.pumpWidget(UncontrolledProviderScope(container: c, child: const LavanderonApp()));
            await assentar(tester);
            final s = c.read(sessaoProvider.notifier);
            if (e.key == 's') s.entrarSindico('Roberto');
            if (e.key == 'p') s.entrarSindico('Você', membro: _dono);
            if (e.key == 't') s.modoTablet();
            c.read(routerProvider).go(inicial);
            await assentar(tester);
            for (var i = 0; i < passos; i++) {
              // Campos de texto às vezes.
              final campos = find.byType(EditableText).hitTestable().evaluate().toList();
              if (campos.isNotEmpty && r.nextInt(3) == 0) {
                final t = _textos[r.nextInt(_textos.length)];
                trilha.add('digitar "$t"');
                await tester.enterText(find.byWidget(campos[r.nextInt(campos.length)].widget), t);
                // O teclado do celular toma quase metade da tela.
                if (tam.width < 600 && r.nextBool()) tester.view.viewInsets = FakeViewPadding(bottom: tam.height * .42);
                await assentar(tester);
                tester.view.resetViewInsets();
                await tester.pump(const Duration(milliseconds: 50));
                continue;
              }
              if (r.nextInt(6) == 0) {
                final l = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).hitTestable().evaluate().toList();
                if (l.isNotEmpty) {
                  final p = ((l[r.nextInt(l.length)] as StatefulElement).state as ScrollableState).position;
                  if (p.hasContentDimensions) p.jumpTo(r.nextDouble() * p.maxScrollExtent);
                  await tester.pump(const Duration(milliseconds: 100));
                }
                continue;
              }
              final alvos = find.byWidgetPredicate((w) => w is InkResponse && w.onTap != null).hitTestable().evaluate().toList();
              if (alvos.isEmpty) break;
              final a = alvos[r.nextInt(alvos.length)];
              final rot = find.descendant(of: find.byWidget(a.widget), matching: find.byType(RichText)).evaluate().map((x) => (x.widget as RichText).text.toPlainText()).where((t) => t.runes.length > 1).take(2).join('/');
              trilha.add('[$rot]');
              final rect = tester.getRect(find.byWidget(a.widget).first);
              await tester.tapAt(rect.center);
              if (r.nextInt(5) == 0) await tester.tapAt(rect.center); // toque duplo
              await tester.pump(const Duration(milliseconds: 60));
              await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 2)));
              await assentar(tester);
              final x = tester.takeException();
              if (x != null) achou(x, '');
            }
            trilha.add('fechar');
            await fecharApp(tester);
            final x = tester.takeException();
            if (x != null) achou(x, '');
            FlutterError.onError = antigo;
            expect(achados, isEmpty);
          });
        }
      }
    }
  }
}
