/// Versão deste app. Igual à `version` do `pubspec.yaml` (um teste confere).
/// Suba as duas antes de publicar; depois a plataforma pode pedir a nova em
/// "Versão mínima" para os aparelhos abertos se atualizarem.
const versaoApp = '1.1.0';

/// Compara "1.2.3" com "1.10.0" número a número. Parte que falta vale zero e
/// texto que não é versão também ("" = "0"), para um valor mal digitado na
/// plataforma nunca travar ninguém.
int compararVersoes(String a, String b) {
  List<int> partes(String s) => [
        for (final p in s.trim().split('+').first.split('.'))
          int.tryParse(p.trim()) ?? 0,
      ];
  final x = partes(a), y = partes(b);
  for (var i = 0; i < x.length || i < y.length; i++) {
    final c = (i < x.length ? x[i] : 0).compareTo(i < y.length ? y[i] : 0);
    if (c != 0) return c;
  }
  return 0;
}
