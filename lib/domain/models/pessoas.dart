enum Perfil { morador, tablet, sindico }

class Apartamento {
  const Apartamento({
    required this.id,
    required this.andar,
    this.existe = true,
    this.ativo = true,
    this.moradoresNomes = const [],
    this.bloco,
    String? rotulo,
    this.ordem = 0,
  }) : _rotulo = rotulo; // ignore: prefer_initializing_formals

  /// Identificador interno. Nos condomínios criados pela plataforma é igual
  /// ao rótulo ("A-101", "Casa 7"); no Vision é o número ("302").
  final String id;
  final int andar;

  /// Nem todo número 101–620 existe (ex.: 119, 120).
  final bool existe;

  /// `false` = suspenso (não paga): só consulta o app (RN-19).
  final bool ativo;
  final List<String> moradoresNomes;

  /// Bloco ou torre ("A"), quando o condomínio tem mais de um.
  final String? bloco;

  final String? _rotulo;

  /// Como o morador vê e digita o apartamento ("302", "A-101", "Casa 7").
  String get rotulo => _rotulo ?? id;

  /// Posição nas listas (o assistente gera em ordem de bloco, andar, final).
  final int ordem;

  /// Final do apartamento (os dois últimos dígitos), quando dá para saber.
  int? get finalNumero {
    final m = RegExp(r'(\d+)$').firstMatch(rotulo);
    if (m == null) return null;
    final n = int.parse(m.group(1)!);
    return m.group(1)!.length >= 3 ? n % 100 : n;
  }

  Apartamento copyWith({
    bool? existe,
    bool? ativo,
    List<String>? moradoresNomes,
  }) =>
      Apartamento(
        id: id,
        andar: andar,
        existe: existe ?? this.existe,
        ativo: ativo ?? this.ativo,
        moradoresNomes: moradoresNomes ?? this.moradoresNomes,
        bloco: bloco,
        rotulo: _rotulo,
        ordem: ordem,
      );
}

class Morador {
  const Morador({
    required this.id,
    required this.aptoId,
    required this.nome,
    this.ativo = true,
  });

  final String id;
  final String aptoId;
  final String nome;
  final bool ativo;

  Morador copyWith({String? nome, bool? ativo}) => Morador(
        id: id,
        aptoId: aptoId,
        nome: nome ?? this.nome,
        ativo: ativo ?? this.ativo,
      );
}

/// Pedido de acesso feito na tela de entrada ("não tenho cadastro").
class PedidoAcesso {
  const PedidoAcesso({
    required this.id,
    required this.aptoId,
    required this.nome,
    this.obs,
    required this.em,
  });

  final String id;
  final String aptoId;
  final String nome;
  final String? obs;
  final DateTime em;
}

/// Resultado de "colar a planilha" de moradores.
class ResultadoImportacao {
  const ResultadoImportacao({required this.adicionados, required this.ignorados});

  final int adicionados;

  /// Linhas não importadas, com o motivo ("linha 3: apartamento 999 não existe").
  final List<String> ignorados;
}
