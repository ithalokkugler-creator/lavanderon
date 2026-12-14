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

/// As combinações que mais apertam; com as seis telas e as três letras do
/// projeto o resultado é o mesmo, mas leva quatro vezes mais.
const _telas = [(Size(320, 568), 1.0), (Size(320, 568), 2.0), (Size(375, 812), 1.3), (Size(932, 430), 1.3), (Size(768, 1024), 2.0), (Size(1440, 900), 2.0)];

/// Toda tela, do começo ao fim da rolagem, em tela pequena e com letra grande:
/// nada estoura e nenhum endereço (nem o que não existe) dá erro.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('pt_BR');
    await carregarFonte();
  });
  final rotas = {
    'fora': ['/entrar', '/nao/existe', '/convite/abc'],
    'm': [
      '/m/inicio', '/m/reservar', '/m/reservar?tipo=secadora', '/m/noticias', '/m/tutoriais', '/m/mais', '/m/maquina/lav1', '/m/maquina/lav2', '/m/maquina/lav5', '/m/maquina/sec5', '/m/maquina/naoexiste',
      '/m/reserva/naoexiste', '/m/noticia/naoexiste', '/m/tutorial/naoexiste', '/m/reservas', '/m/historico', '/m/avisos', '/m/roupas', '/m/ocorrencias', '/m/conduta', '/m/sugestoes', 'RESERVA', 'NOTICIA', 'TUTORIAL',
    ],
    's': [for (final r in ['painel', 'agenda', 'maquinas', 'qr', 'roupas', 'sugestoes', 'ocorrencias', 'apartamentos', 'moradores', 'comunicados', 'estatisticas', 'config', 'equipe']) '/sindico/$r'],
    'p': ['/plataforma/painel', '/plataforma/condominios', '/plataforma/novo', '/plataforma/condominio/vision', '/plataforma/condominio/naoexiste', '/plataforma/ferramentas', '/plataforma/modelos', '/plataforma/auditoria', '/plataforma/config'],
    't': ['/tablet'],
  };

  for (final (tam, letra) in _telas) {
      for (final e in rotas.entries) {
        testWidgets('${tam.width.round()}x${tam.height.round()} letra $letra ${e.key}', (tester) async {
          final achados = <String>{};
          var rota = 'abrir';
          final antigo = FlutterError.onError;
          FlutterError.onError = (d) => achados.add('$rota: ${d.exceptionAsString().split('\n').first}');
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
          for (final r in e.value) {
            rota = r;
            if (r == 'RESERVA') rota = '/m/reserva/${(await noMotor(tester, () => repo.reservasDoApto('302').first)).first.id}';
            if (r == 'NOTICIA') rota = '/m/noticia/${(await noMotor(tester, () => repo.noticias().first)).first.id}';
            if (r == 'TUTORIAL') rota = '/m/tutorial/${(await noMotor(tester, () => repo.tutoriais())).first.id}';
            c.read(routerProvider).go(rota);
            await assentar(tester);
            // Rola até o fim: as listas só constroem o que aparece.
            for (var i = 0; i < 14; i++) {
              final l = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down);
              if (l.evaluate().isEmpty) break;
              var andou = false;
              for (final el in l.evaluate().toList()) {
                final st = (el as StatefulElement).state as ScrollableState;
                final p = st.position;
                if (!p.hasContentDimensions || p.extentAfter < 2) continue;
                p.jumpTo((p.pixels + p.viewportDimension * .8).clamp(0.0, p.maxScrollExtent));
                andou = true;
              }
              if (!andou) break;
              await tester.pump(const Duration(milliseconds: 60));
            }
          }
          rota = 'fechar';
          await fecharApp(tester);
          FlutterError.onError = antigo;
          expect(achados, isEmpty);
        });
      }
  }
}
