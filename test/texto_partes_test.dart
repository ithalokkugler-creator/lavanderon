import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lavanderon/ui/widgets/base.dart';

void main() {
  bool Function(String) ate(int n) => (t) => t.length <= n;

  test('o separador some onde a linha quebra', () {
    expect(quebrarPartes('Apartamento 302 · 3º andar', ate(40)), 'Apartamento 302 · 3º andar');
    expect(quebrarPartes('Apartamento 302 · 3º andar', ate(20)), 'Apartamento 302\n3º andar');
    expect(quebrarPartes('Pronta em 12 min · ciclo 45 min · 7 kg', ate(22)), 'Pronta em 12 min\nciclo 45 min · 7 kg');
  });

  test('horário e palavra com hífen não partem no meio', () {
    expect(quebrarPartes('Secar logo depois · 21:00–22:00', ate(25)), 'Secar logo depois\n21:00–22:00');
    expect(quebrarPartes('entram com e-mail e senha', ate(13)), 'entram com\ne-mail e\nsenha');
  });

  test('com limite de linhas, a última leva o resto para terminar em reticências', () {
    const texto = 'A lavanderia fica fechada para a dedetização das áreas comuns · Síndico';
    final r = quebrarPartes(texto, ate(30), maximo: 2).split('\n');
    expect(r, ['A lavanderia fica fechada para', 'a dedetização das áreas comuns · Síndico']);
    expect(quebrarPartes(texto, ate(30), maximo: 1), texto);
  });

  test('parte maior que a linha segue palavra por palavra, sem separador solto', () {
    final r = quebrarPartes('Ap 302 · Um texto bem comprido que ocupa várias linhas · fim', ate(16));
    for (final l in r.split('\n')) {
      expect(l.length, lessThanOrEqualTo(16));
      expect(l.trim(), allOf(isNot(startsWith('·')), isNot(endsWith('·')), isNotEmpty));
    }
    expect(r.replaceAll('\n', ' ').replaceAll(' · ', ' '), 'Ap 302 Um texto bem comprido que ocupa várias linhas fim');
  });

  testWidgets('na tela: uma linha quando cabe, duas quando não, e o leitor de tela lê tudo', (tester) async {
    Future<double> altura(double largura, {double escala = 1}) async {
      await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(escala)),
          child: Align(alignment: Alignment.topLeft, child: SizedBox(width: largura, child: const TextoPartes('Apartamento 302 · 3º andar', style: TextStyle(fontSize: 14)))),
        ),
      ));
      return tester.getSize(find.byType(TextoPartes)).height;
    }

    final uma = await altura(600);
    expect(await altura(300), closeTo(uma * 2, 1));
    expect(await altura(600, escala: 2), greaterThan(uma * 1.9));
    expect(find.text('Apartamento 302 · 3º andar'), findsOneWidget);
    expect(find.bySemanticsLabel('Apartamento 302 · 3º andar'), findsOneWidget);
  });

  testWidgets('funciona dentro de janela, que pergunta a largura natural do texto', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: AlertDialog(content: TextoPartes('Lavadora 1 · Hoje, 21:00–22:00 · ciclo de 45 min e mais um pouco de texto')),
    ));
    expect(tester.takeException(), isNull);
  });

  testWidgets('etiqueta fica na mesma linha do título, encostada à direita, e desce só se faltar lugar', (tester) async {
    Future<void> montar(double escala) => tester.pumpWidget(MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(escala)),
            child: const Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 340,
                child: TituloComEtiqueta(
                  titulo: Text('SUA RESERVA', key: Key('t'), style: TextStyle(fontSize: 12)),
                  etiqueta: Selo(cor: Colors.orange, icone: Icons.schedule_rounded, texto: 'em 20 min'),
                ),
              ),
            ),
          ),
        ));
    await montar(1);
    expect(tester.getRect(find.byType(Selo)).right, 340);
    expect(tester.getRect(find.byType(Selo)).center.dy, closeTo(tester.getRect(find.byKey(const Key('t'))).center.dy, 1));
    await montar(2);
    expect(tester.takeException(), isNull);
    expect(tester.getRect(find.byType(Selo)).top, greaterThan(tester.getRect(find.byKey(const Key('t'))).bottom));
  });
}
