/// Situação dos dados que o app está mostrando (faixa no alto das telas).
///
/// Na demonstração é sempre [online]: não há servidor para perder.
class EstadoConexao {
  const EstadoConexao({
    this.semConexaoDesde,
    this.semAcesso = false,
    this.desatualizado = false,
  });

  /// Recebendo as mudanças na hora.
  static const online = EstadoConexao();

  /// Hora do condomínio em que as atualizações pararam de chegar (os dados
  /// na tela são desse momento). `null` = conectado.
  final DateTime? semConexaoDesde;

  /// O servidor recusou este aparelho (ex.: a chave de acesso foi trocada).
  final bool semAcesso;

  /// O app aberto é mais antigo que o sistema: apareceu uma ação que ele
  /// não conhece ou a plataforma pede uma versão maior.
  final bool desatualizado;

  bool get conectado => semConexaoDesde == null && !semAcesso;
  bool get emDia => conectado && !desatualizado;

  EstadoConexao copyWith({
    DateTime? semConexaoDesde,
    bool? semAcesso,
    bool? desatualizado,
  }) =>
      EstadoConexao(
        semConexaoDesde: semConexaoDesde ?? this.semConexaoDesde,
        semAcesso: semAcesso ?? this.semAcesso,
        desatualizado: desatualizado ?? this.desatualizado,
      );

  /// O mesmo estado, de novo conectado.
  EstadoConexao reconectado() => EstadoConexao(desatualizado: desatualizado);

  @override
  bool operator ==(Object other) =>
      other is EstadoConexao &&
      other.semConexaoDesde == semConexaoDesde &&
      other.semAcesso == semAcesso &&
      other.desatualizado == desatualizado;

  @override
  int get hashCode => Object.hash(semConexaoDesde, semAcesso, desatualizado);

  @override
  String toString() => 'EstadoConexao(semConexaoDesde: $semConexaoDesde, '
      'semAcesso: $semAcesso, desatualizado: $desatualizado)';
}
