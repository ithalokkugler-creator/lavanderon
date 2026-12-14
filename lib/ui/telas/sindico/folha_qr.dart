import 'dart:convert';

import 'package:qr_flutter/qr_flutter.dart';

/// Folha A4 para imprimir: o QR do condomínio na primeira página e os das
/// máquinas, seis por página, com linha para recortar. É uma página HTML à
/// parte porque o app é desenhado num quadro só, do tamanho da tela.
String folhaQrHtml({
  required String condominio,
  required String linkGeral,
  required List<({String nome, String link})> maquinas,
}) {
  final curto = _curto(linkGeral);
  final b = StringBuffer()
    ..write('<!DOCTYPE html><html lang="pt-BR"><head><meta charset="utf-8">'
        '<meta name="viewport" content="width=device-width, initial-scale=1">'
        '<title>QR da lavanderia - ${_html(condominio)}</title><style>$_estilo</style></head><body>'
        '<button class="so-tela" onclick="window.print()">Imprimir</button>'
        '<section class="geral"><h1>Lavanderia</h1><h2>${_html(condominio)}</h2>'
        '${qrSvg(linkGeral)}'
        '<p class="chamada">Aponte a câmera do celular para reservar uma máquina.</p>'
        '<p class="link">${_html(curto)}</p></section>');
  for (var i = 0; i < maquinas.length; i += 6) {
    b.write('<section class="grade">');
    for (final m in maquinas.skip(i).take(6)) {
      b.write('<div class="cartao"><h3${m.nome.length > 22 ? ' class="longo"' : ''}>${_html(m.nome)}</h3>${qrSvg(m.link)}'
          '<p>Aponte a câmera para usar, reservar ou avisar um problema.</p>'
          '<p class="link">${_html(curto)}</p></div>');
    }
    b.write('</section>');
  }
  b.write('</body></html>');
  return b.toString();
}

/// Endereço sem o "https://", que cabe embaixo do QR.
String _curto(String link) => link.replaceFirst(RegExp(r'^https?://'), '');

String _html(String s) => const HtmlEscape(HtmlEscapeMode.element).convert(s);

/// O QR como desenho vetorial: nítido em qualquer tamanho de impressão.
String qrSvg(String dados) {
  final qr = QrImage(QrCode.fromData(data: dados, errorCorrectLevel: QrErrorCorrectLevel.M));
  final n = qr.moduleCount;
  final p = StringBuffer();
  for (var y = 0; y < n; y++) {
    for (var x = 0; x < n; x++) {
      if (!qr.isDark(y, x)) continue;
      var fim = x;
      while (fim + 1 < n && qr.isDark(y, fim + 1)) {
        fim++;
      }
      p.write('M${x + 4} ${y + 4}h${fim - x + 1}v1h-${fim - x + 1}z');
      x = fim;
    }
  }
  // A margem branca de 4 módulos faz parte do QR: sem ela a câmera falha.
  return '<svg class="qr" viewBox="0 0 ${n + 8} ${n + 8}" shape-rendering="crispEdges" role="img" aria-label="QR">'
      '<rect width="100%" height="100%" fill="#fff"/><path d="$p" fill="#000"/></svg>';
}

const _estilo = '''
@page{size:A4;margin:12mm}
*{box-sizing:border-box;margin:0;padding:0}
/* O QR nunca encolhe para dar lugar ao texto. */
.qr{flex:none}
body{font-family:system-ui,-apple-system,"Segoe UI",Roboto,Arial,sans-serif;color:#14213d;text-align:center;-webkit-print-color-adjust:exact;print-color-adjust:exact}
.geral{height:270mm;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:7mm;break-after:page}
.geral h1{font-size:44pt;color:#0d47a1}
.geral h2{font-size:22pt;font-weight:600}
.geral .qr{width:120mm;height:120mm}
.chamada{font-size:18pt;max-width:150mm}
.link{font-size:11pt;color:#5b6b85;word-break:break-all}
.grade{display:grid;grid-template-columns:1fr 1fr;grid-auto-rows:90mm;break-after:page}
.grade:last-of-type{break-after:auto}
.cartao{border:1px dashed #b8c2d3;padding:3mm 4mm;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:1.5mm;overflow:hidden;break-inside:avoid}
.cartao h3{font-size:16pt;line-height:1.1;color:#0d47a1;max-height:2.2em;overflow:hidden}
.cartao h3.longo{font-size:12pt}
.cartao .qr{width:56mm;height:56mm}
.cartao p{font-size:9pt;line-height:1.25}
.cartao .link{font-size:7.5pt}
.so-tela{margin:16px;padding:12px 24px;font-size:16px}
@media print{.so-tela{display:none}}
''';
