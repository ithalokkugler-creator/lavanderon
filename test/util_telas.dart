import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:lavanderon/app/providers.dart';
import 'package:lavanderon/app/router.dart';
import 'package:lavanderon/data/demo/demo_lavanderon_repository.dart';
import 'package:lavanderon/domain/models/models.dart';
import 'package:lavanderon/ui/tema/tema.dart';
import 'package:lavanderon/ui/widgets/mensagens.dart';

const celular = Size(375, 812);
const computador = Size(1280, 900);

const maria = Morador(id: 'm302-1', aptoId: '302', nome: 'Maria');

/// A fonte do app (Nunito) vem da internet e a padrão dos testes desenha
/// quadrados bem mais largos que letras: com ela, "não cabe" não quer dizer
/// nada. Aqui a Roboto, que vem com o Flutter, entra no lugar da Nunito.
Future<void> carregarFonte() async {
  final engine = File(Platform.resolvedExecutable).parent;
  final pasta = Directory('${engine.path}/../../material_fonts');
  Future<ByteData> ler(String nome) async => ByteData.sublistView(await File('${pasta.path}/roboto-$nome.ttf').readAsBytes());
  for (final (familia, arquivo) in [
    ('Nunito_regular', 'regular'),
    ('Nunito_500', 'medium'),
    ('Nunito_600', 'bold'),
    ('Nunito_700', 'bold'),
    ('Nunito_800', 'bold'),
    ('Nunito_900', 'black'),
    ('Roboto', 'regular'),
  ]) {
    final f = FontLoader(familia)..addFont(ler(arquivo));
    // O texto da tela pede negrito dentro da família "regular".
    if (arquivo == 'regular') f.addFont(ler('bold'));
    await f.load();
  }
}

/// Abre o app de verdade (rotas, telas e tema) num tamanho de tela. Conteúdo
/// que não cabe derruba o teste.
Future<ProviderContainer> abrirApp(
  WidgetTester tester, {
  required DemoLavanderonRepository repo,
  Size tela = celular,
  Morador? morador,
  MembroEquipe? membro,
  bool sindico = false,
  String? rota,
  List<Override> mais = const [],

  /// Letra do aparelho: 1 é o normal, 2 é o dobro.
  double letra = 1,
}) async {
  tester.view
    ..physicalSize = tela
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  tester.platformDispatcher.textScaleFactorTestValue = letra;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final c = ProviderContainer(overrides: [
    lavanderonRepositoryProvider.overrideWithValue(repo),
    plataformaRepositoryProvider.overrideWithValue(null),
    inicioSessaoProvider.overrideWithValue(InicioSessao(morador: morador)),
    ...mais,
  ]);
  addTearDown(c.dispose);
  if (sindico) c.read(sessaoProvider.notifier).entrarSindico('Roberto', membro: membro);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: c,
    child: MaterialApp.router(
      theme: temaLavanderon(),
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
  await assentar(tester);
  return c;
}

/// Deixa animações curtas e consultas terminarem (a tela tem um relógio que
/// nunca para: `pumpAndSettle` não serve).
Future<void> assentar(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Rola até [f] ficar visível e toca nele.
Future<void> tocar(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f.first);
  await assentar(tester);
  await tester.tap(f.first);
  await assentar(tester);
}

Future<void> fecharApp(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 10));
}

/// Consulta ao motor fora do relógio parado do teste (um `stream.first`
/// dentro dele nunca termina).
Future<T> noMotor<T extends Object>(WidgetTester tester, Future<T> Function() f) async => (await tester.runAsync(f))!;

/// Deixa um botão que consulta o motor (`stream.first`) terminar.
Future<void> esperarMotor(WidgetTester tester, bool Function() pronto) async {
  for (var i = 0; i < 200 && !pronto(); i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1)));
    await tester.pump();
  }
  await assentar(tester);
}
