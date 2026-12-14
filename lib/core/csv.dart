/// Planilha CSV que abre certo no Excel brasileiro: separador ";", linhas em
/// CRLF e a marca UTF-8 (BOM) no começo, para os acentos.
String gerarCsv(List<String> cabecalho, List<List<Object?>> linhas) {
  final b = StringBuffer('﻿');
  for (final l in [cabecalho, ...linhas]) {
    b
      ..write(l.map(celulaCsv).join(';'))
      ..write('\r\n');
  }
  return b.toString();
}

/// Uma célula. Texto que começa com = + - @ (ou tabulação) viraria fórmula na
/// planilha: ganha um apóstrofo na frente e continua sendo só texto.
String celulaCsv(Object? valor) {
  if (valor == null) return '';
  if (valor is num) return valor.toString().replaceAll('.', ',');
  var s = valor.toString();
  if (RegExp(r'^\s*[=+\-@]|^[\t\r]').hasMatch(s)) s = "'$s";
  return RegExp('[;"\r\n]').hasMatch(s) ? '"${s.replaceAll('"', '""')}"' : s;
}
