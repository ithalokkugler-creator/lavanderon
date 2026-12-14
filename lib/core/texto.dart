/// Normaliza texto para comparação: minúsculas, sem acentos e sem espaços
/// extras ("  JOÃO   Pedro " -> "joao pedro"). Usado no login (RN-25).
String normalizarTexto(String s) {
  const de = 'àáâãäåèéêëìíîïòóôõöùúûüçñýÿ';
  const para = 'aaaaaaeeeeiiiiooooouuuucnyy';
  final b = StringBuffer();
  for (final ch in s.toLowerCase().runes) {
    final c = String.fromCharCode(ch);
    final i = de.indexOf(c);
    b.write(i >= 0 ? para[i] : c);
  }
  return b.toString().trim().replaceAll(RegExp(r'\s+'), ' ');
}

/// Quantidade com o texto no singular ou no plural certo: `qtd(1, 'reserva')`
/// → "1 reserva", `qtd(3, 'reserva')` → "3 reservas". Quando o plural não é só
/// um "s" a mais (ou quando a frase toda muda), passe os dois textos:
/// `qtd(n, 'linha não entrou', 'linhas não entraram')`.
///
/// É a única função de plural do projeto: nada de "reserva(s)" nas telas.
String qtd(int n, String um, [String? varios]) =>
    '$n ${n == 1 ? um : varios ?? '${um}s'}';
