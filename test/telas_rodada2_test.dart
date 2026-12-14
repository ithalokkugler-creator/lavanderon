import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:lavanderon/domain/models/models.dart';

import 'util_demo.dart';
import 'util_telas.dart';

/// Problemas achados usando as telas com mais de um aparelho ao mesmo tempo.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('pt_BR');
    await carregarFonte();
  });

  testWidgets('outra pessoa reserva enquanto a folha de reserva está aberta', (tester) async {
    final repo = novoRepo();
    await abrirApp(tester, repo: repo, morador: maria, rota: '/m/reservar', tela: computador);
    await tocar(tester, find.textContaining('seg'));
    await tocar(tester, find.textContaining('10:00–11'));
    final lav = find.widgetWithText(RadioListTile<String?>, 'Lavadora 3');
    await tocar(tester, lav);

    final carlos = (await noMotor(tester, () => repo.moradores().first)).firstWhere((m) => m.nome == 'Carlos');
    await noMotor(tester, () => repo.reservar(quem: carlos, inicio: emDias(4, 10), tipo: TipoMaquina.lavadora, maquinaId: 'lav3'));
    await tocar(tester, find.textContaining('Reservar lavar'));
    expect(find.textContaining('Alguém acabou de reservar a Lavadora 3 nesse horário'), findsOneWidget);
    expect(lav, findsNothing, reason: 'a máquina sai da lista com a folha aberta');

    await tocar(tester, find.widgetWithText(RadioListTile<String?>, 'Lavadora 4'));
    await tocar(tester, find.textContaining('Reservar lavar'));
    expect(find.textContaining(RegExp(r'Reservado.*! Lavadora 4 às 10:00')), findsOneWidget);
    await fecharApp(tester);
  });

  testWidgets('lavanderia fechada: nenhuma máquina aparece livre', (tester) async {
    final repo = novoRepo();
    await noMotor(tester, () async => repo.fecharLavanderia('Dedetização').then((_) => true));
    await abrirApp(tester, repo: repo, morador: maria, rota: '/m/inicio', tela: const Size(375, 2400));
    expect(find.text('Fechada'), findsWidgets);
    expect(find.text('Livre'), findsNothing);
    expect(find.text('0 livres'), findsNWidgets(2));
    await fecharApp(tester);
  });

  testWidgets('"livres agora" conta se o ciclo escolhido cabe', (tester) async {
    final repo = novoRepo();
    repo.avancarRelogio(const Duration(minutes: 25)); // 19:05
    // Lavadoras 2 e 6 livres, as duas com reserva às 20:00.
    await abrirApp(tester, repo: repo, morador: maria, rota: '/m/reservar');
    expect(find.textContaining('é só chegar e usar. O ciclo de 45 min termina às 19:50'), findsOneWidget);
    await tocar(tester, find.textContaining('Pesado'));
    expect(find.textContaining('é só chegar e usar'), findsNothing);
    expect(find.textContaining('mas sem tempo para'), findsOneWidget);
    await fecharApp(tester);
  });

  testWidgets('a lavanderia fecha enquanto a folha de reserva está aberta', (tester) async {
    final repo = novoRepo();
    await abrirApp(tester, repo: repo, morador: maria, rota: '/m/reservar', tela: computador);
    await tocar(tester, find.textContaining('seg'));
    await tocar(tester, find.textContaining('10:00–11'));
    await noMotor(tester, () async {
      await repo.programarFechamento(motivo: 'Dedetização', inicio: emDias(4, 8), fim: emDias(4, 12));
      return true;
    });
    await assentar(tester);
    expect(find.text('Esse horário não está mais livre'), findsOneWidget);
    final botao = tester.widget<FilledButton>(find.descendant(of: find.byType(BottomSheet), matching: find.byType(FilledButton)));
    expect(botao.onPressed, isNull);
    await fecharApp(tester);
  });

  testWidgets('voltar do navegador com a folha aberta fecha só a folha', (tester) async {
    final repo = novoRepo();
    await abrirApp(tester, repo: repo, morador: maria, rota: '/m/reservar', tela: computador);
    Future<void> navegador(String rota) async {
      await tester.binding.handlePushRoute(rota);
      await assentar(tester);
    }

    await tocar(tester, find.textContaining('seg'));
    await tocar(tester, find.textContaining('10:00–11'));
    expect(find.byType(BottomSheet), findsOneWidget);
    // O que o navegador manda ao voltar: o endereço e o estado guardado.
    final volta = const JSONMethodCodec().encodeMethodCall(const MethodCall('pushRouteInformation', {'location': '/m/inicio', 'state': {'location': '/m/inicio', 'state': {'codec': 'json', 'encoded': 'null'}}}));
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage('flutter/navigation', volta, (_) {});
    await assentar(tester);
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.textContaining('10:00–11'), findsOneWidget, reason: 'continua em Reservar');

    // Sem folha, o voltar anda para a tela anterior, como antes.
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage('flutter/navigation', volta, (_) {});
    await assentar(tester);
    expect(find.text('Máquinas agora'), findsOneWidget);

    // Endereço digitado com algo aberto: vai para a tela pedida.
    await navegador('/m/reservar');
    await tocar(tester, find.textContaining('seg'));
    await tocar(tester, find.textContaining('10:00–11'));
    await navegador('/m/inicio');
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('Máquinas agora'), findsOneWidget);
    await fecharApp(tester);
  });

  testWidgets('apartamento suspenso: a reserva não oferece o que daria erro', (tester) async {
    final repo = novoRepo();
    await noMotor(tester, () async {
      await repo.definirAptoAtivo('302', false);
      return true;
    });
    await abrirApp(tester, repo: repo, morador: maria, rota: '/m/inicio');
    expect(find.text('Seu acesso está suspenso'), findsOneWidget);
    expect(find.text('Começar agora'), findsNothing);
    expect(find.text('Confirmar uso'), findsNothing);
    await fecharApp(tester);
  });
}
