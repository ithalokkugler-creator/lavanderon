/// Ações que falharam sem dar para saber se foram gravadas (a internet caiu
/// entre o servidor gravar e a resposta chegar), com o número que usaram na
/// fila. Se a pessoa tocar de novo, o app confere esse número antes de gravar
/// outra vez.
///
/// A lembrança não pode durar demais: depois que a ação perdida aparece na
/// tela, repetir é uma escolha ("+5 min" de novo, reservar outra vez depois de
/// cancelar). Por isso ela some [tolerancia] depois de a ação ser aplicada
/// aqui, ou assim que a pessoa faz outra coisa.
class AcoesSemResposta {
  AcoesSemResposta({DateTime Function()? agora}) : _agora = agora ?? DateTime.now;
  final DateTime Function() _agora;

  /// Tempo para ver que a ação valeu. Quem toca antes disso está só
  /// insistindo por causa da mensagem de erro.
  static const tolerancia = Duration(seconds: 10);

  final Map<String, ({int numero, DateTime? aplicadaEm})> _acoes = {};

  /// [aplicadas] é a última ação já aplicada neste aparelho.
  void guardar(String chave, int numero, {required int aplicadas}) =>
      _acoes[chave] = (numero: numero, aplicadaEm: numero <= aplicadas ? _agora() : null);

  /// A ação nº [numero] chegou pela fila e já está na tela.
  void aplicada(int numero) {
    for (final e in _acoes.entries.toList()) {
      if (e.value.numero == numero) _acoes[e.key] = (numero: numero, aplicadaEm: _agora());
    }
  }

  /// Número que a mesma ação usou da última vez, ou `null` se ela é nova.
  /// Tocar em qualquer coisa esquece as que já apareceram na tela.
  int? retomar(String chave) {
    final a = _acoes.remove(chave);
    _acoes.removeWhere((_, x) => x.aplicadaEm != null);
    if (a == null) return null;
    final em = a.aplicadaEm;
    return em != null && _agora().difference(em) >= tolerancia ? null : a.numero;
  }
}
