import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Separador das informações curtas: "Ap 302 · 3º andar".
const separadorPartes = ' · ';

/// Texto feito de partes separadas por [separadorPartes]. Quando não cabe em
/// uma linha, quebra entre as partes e some com o separador: ele nunca sobra
/// no fim nem no começo da linha. Horários ("21:00–22:00") e palavras com
/// hífen ("e-mail") também não partem no meio.
///
/// É um [Text] como outro qualquer para quem usa (e para os testes).
class TextoPartes extends Text {
  const TextoPartes(super.data, {super.key, super.style, super.textAlign, super.maxLines, super.overflow});

  @override
  Widget build(BuildContext context) {
    final padrao = DefaultTextStyle.of(context);
    var estilo = style == null || style!.inherit ? padrao.style.merge(style) : style!;
    if (MediaQuery.boldTextOf(context)) estilo = estilo.merge(const TextStyle(fontWeight: FontWeight.bold));
    return _Partes(
      texto: data!,
      estilo: estilo,
      alinhamento: textAlign ?? padrao.textAlign ?? TextAlign.start,
      direcao: Directionality.of(context),
      escala: MediaQuery.textScalerOf(context),
      linhas: maxLines ?? padrao.maxLines,
      reticencias: (overflow ?? padrao.overflow) == TextOverflow.ellipsis,
    );
  }
}

/// Onde cada linha de [texto] termina, em vez de deixar a quebra por conta do
/// navegador. [cabe] diz se um trecho cabe em uma linha. Com [maximo] linhas, a
/// última leva todo o resto: quem desenha corta com "…".
String quebrarPartes(String texto, bool Function(String) cabe, {int? maximo}) {
  if (cabe(texto)) return texto;
  final linhas = <String>[];
  for (final paragrafo in texto.split('\n')) {
    var linha = '';
    for (final parte in paragrafo.split(separadorPartes)) {
      final junto = linha.isEmpty ? parte : '$linha$separadorPartes$parte';
      if (cabe(junto)) {
        linha = junto;
        continue;
      }
      // A parte inteira cabe na linha de baixo: desce sem o separador.
      if (linha.isNotEmpty && cabe(parte)) {
        linhas.add(linha);
        linha = parte;
        continue;
      }
      // Parte maior que uma linha: segue palavra por palavra.
      var junta = linha.isEmpty ? '' : separadorPartes;
      for (final palavra in parte.split(' ')) {
        if (linha.isEmpty || cabe('$linha$junta$palavra')) {
          linha = '$linha$junta$palavra';
        } else {
          linhas.add(linha);
          linha = palavra;
        }
        junta = ' ';
      }
    }
    linhas.add(linha);
  }
  if (maximo == null || linhas.length <= maximo) return linhas.join('\n');
  // Cada linha é um trecho do texto, na ordem: acha onde a última começa.
  var onde = 0;
  for (final l in linhas.take(maximo - 1)) {
    onde = texto.indexOf(l, onde) + l.length;
  }
  onde = texto.indexOf(linhas[maximo - 1], onde);
  return [...linhas.take(maximo - 1), texto.substring(onde).replaceAll('\n', ' ')].join('\n');
}

class _Partes extends LeafRenderObjectWidget {
  const _Partes({
    required this.texto,
    required this.estilo,
    required this.alinhamento,
    required this.direcao,
    required this.escala,
    required this.linhas,
    required this.reticencias,
  });
  final String texto;
  final TextStyle estilo;
  final TextAlign alinhamento;
  final TextDirection direcao;
  final TextScaler escala;
  final int? linhas;
  final bool reticencias;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderPartes(this);

  @override
  void updateRenderObject(BuildContext context, _RenderPartes renderObject) => renderObject.dados = this;
}

class _RenderPartes extends RenderBox with RelayoutWhenSystemFontsChangeMixin {
  _RenderPartes(this._dados) {
    _aplicar();
  }

  /// Um só mede trechos soltos; o outro é o que aparece na tela.
  final _medida = TextPainter(maxLines: 1);
  final _pintor = TextPainter();

  _Partes _dados;
  set dados(_Partes novo) {
    final v = _dados;
    _dados = novo;
    if (v.texto == novo.texto &&
        v.estilo == novo.estilo &&
        v.alinhamento == novo.alinhamento &&
        v.direcao == novo.direcao &&
        v.escala == novo.escala &&
        v.linhas == novo.linhas &&
        v.reticencias == novo.reticencias) {
      return;
    }
    _aplicar();
    markNeedsLayout();
    markNeedsSemanticsUpdate();
  }

  void _aplicar() {
    _arrumado = null;
    for (final p in [_medida, _pintor]) {
      p
        ..textDirection = _dados.direcao
        ..textScaler = _dados.escala
        ..textAlign = _dados.alinhamento;
    }
    _pintor
      ..maxLines = _dados.linhas
      ..ellipsis = _dados.reticencias ? '…' : null;
  }

  double _largura(String trecho) {
    _medida
      ..text = TextSpan(text: trecho, style: _dados.estilo)
      ..layout();
    return _medida.width;
  }

  /// Larguras da última arrumação: medir de novo só quando elas mudam.
  (double, double)? _arrumado;

  void _arrumar(double minimo, double maximo) {
    if (_arrumado == (minimo, maximo)) return;
    _arrumado = (minimo, maximo);
    final texto = maximo.isFinite ? quebrarPartes(_dados.texto, (t) => !t.contains('\n') && _largura(t) <= maximo, maximo: _dados.linhas) : _dados.texto;
    _pintor
      ..text = TextSpan(text: texto, style: _dados.estilo)
      ..layout(minWidth: minimo, maxWidth: maximo);
  }

  @override
  double computeMinIntrinsicWidth(double height) =>
      _dados.texto.split(RegExp(r'[ \n]')).fold(0, (m, p) => _largura(p) > m ? _medida.width : m);

  @override
  double computeMaxIntrinsicWidth(double height) => _dados.texto.split('\n').fold(0, (m, p) => _largura(p) > m ? _medida.width : m);

  @override
  double computeMinIntrinsicHeight(double width) => computeMaxIntrinsicHeight(width);

  @override
  double computeMaxIntrinsicHeight(double width) {
    _arrumar(0, width);
    return _pintor.height;
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    _arrumar(constraints.minWidth, constraints.maxWidth);
    return constraints.constrain(_pintor.size);
  }

  @override
  double? computeDryBaseline(BoxConstraints constraints, TextBaseline baseline) {
    _arrumar(constraints.minWidth, constraints.maxWidth);
    return _pintor.computeDistanceToActualBaseline(baseline);
  }

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) {
    _arrumar(constraints.minWidth, constraints.maxWidth);
    return _pintor.computeDistanceToActualBaseline(baseline);
  }

  @override
  void performLayout() {
    _arrumar(constraints.minWidth, constraints.maxWidth);
    size = constraints.constrain(_pintor.size);
  }

  @override
  bool hitTestSelf(Offset position) => true;

  @override
  void paint(PaintingContext context, Offset offset) {
    // Uma conta de tamanho feita depois (altura de outra largura) pode ter
    // mexido no texto: volta ao desta medida.
    _arrumar(constraints.minWidth, constraints.maxWidth);
    _pintor.paint(context.canvas, offset);
  }

  @override
  void systemFontsDidChange() {
    super.systemFontsDidChange();
    _arrumado = null;
    _medida.markNeedsLayout();
    _pintor.markNeedsLayout();
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    config
      ..label = _dados.texto
      ..textDirection = _dados.direcao;
  }

  @override
  void dispose() {
    _medida.dispose();
    _pintor.dispose();
    super.dispose();
  }
}
