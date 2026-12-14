import 'maquina.dart';
import 'unset.dart';

enum PrioridadeNoticia { informativo, importante, urgente }

class Noticia {
  const Noticia({
    required this.id,
    required this.titulo,
    required this.resumo,
    required this.corpo,
    this.prioridade = PrioridadeNoticia.informativo,
    required this.publicadaEm,
    this.fixada = false,
    this.autor = 'Síndico',
    this.leitores = const {},
    this.leiturasAnonimas = 0,
    this.lidaPorTodos = false,
    this.editadaEm,
  });

  /// Última edição pelo síndico (null = nunca editado).
  final DateTime? editadaEm;

  final String id;
  final String titulo;
  final String resumo;

  /// Parágrafos separados por linha em branco; linhas "- " são itens de lista
  /// e linhas "## " são subtítulos.
  final String corpo;
  final PrioridadeNoticia prioridade;
  final DateTime publicadaEm;
  final bool fixada;
  final String autor;

  /// Ids dos moradores que já abriram o comunicado.
  final Set<String> leitores;

  /// Leituras antigas, de quando a ação ainda não dizia quem leu.
  final int leiturasAnonimas;

  /// Até a versão 1.0, quem abria primeiro marcava como lida para todos.
  /// Esses comunicados continuam assim: depois de atualizar o app, um urgente
  /// de semanas atrás não volta ao alto da tela de todo mundo.
  final bool lidaPorTodos;

  /// Quantas pessoas leram.
  int get leituras => leiturasAnonimas + leitores.length;

  /// "Lida" depende de quem está vendo: o alerta some só para quem abriu.
  bool lidaPor(String? moradorId) =>
      moradorId != null && (lidaPorTodos || leitores.contains(moradorId));

  Noticia copyWith({
    String? titulo,
    String? resumo,
    String? corpo,
    PrioridadeNoticia? prioridade,
    bool? fixada,
    Set<String>? leitores,
    int? leiturasAnonimas,
    bool? lidaPorTodos,
    DateTime? editadaEm,
  }) =>
      Noticia(
        editadaEm: editadaEm ?? this.editadaEm,
        id: id,
        titulo: titulo ?? this.titulo,
        resumo: resumo ?? this.resumo,
        corpo: corpo ?? this.corpo,
        prioridade: prioridade ?? this.prioridade,
        publicadaEm: publicadaEm,
        fixada: fixada ?? this.fixada,
        autor: autor,
        leitores: leitores ?? this.leitores,
        leiturasAnonimas: leiturasAnonimas ?? this.leiturasAnonimas,
        lidaPorTodos: lidaPorTodos ?? this.lidaPorTodos,
      );
}

class PassoTutorial {
  const PassoTutorial({required this.titulo, required this.texto, this.dica});
  final String titulo;
  final String texto;
  final String? dica;
}

class Tutorial {
  const Tutorial({
    required this.id,
    required this.titulo,
    required this.resumo,
    required this.categoria,
    this.tipoMaquina,
    required this.minutos,
    required this.passos,
  });

  final String id;
  final String titulo;
  final String resumo;
  final String categoria;
  final TipoMaquina? tipoMaquina;

  /// Tempo estimado de leitura.
  final int minutos;
  final List<PassoTutorial> passos;
}

enum StatusSugestao {
  recebida('Recebida'),
  emAvaliacao('Em avaliação'),
  planejada('Planejada'),
  implementada('Implementada'),
  recusada('Recusada');

  const StatusSugestao(this.rotulo);
  final String rotulo;
}

class Sugestao {
  const Sugestao({
    required this.id,
    required this.titulo,
    required this.descricao,
    required this.categoria,
    this.status = StatusSugestao.recebida,
    this.votos = 0,
    this.votantes = const {},
    this.resposta,
    required this.aptoAutor,
    required this.criadaEm,
  });

  final String id;
  final String titulo;
  final String descricao;
  final String categoria;
  final StatusSugestao status;
  final int votos;

  /// Ids dos moradores que votaram (preenchido na leitura).
  final Set<String> votantes;
  final String? resposta;
  final String aptoAutor;
  final DateTime criadaEm;

  /// O voto depende de quem está vendo.
  bool votadaPor(String? moradorId) =>
      moradorId != null && votantes.contains(moradorId);

  Sugestao copyWith({
    StatusSugestao? status,
    int? votos,
    Set<String>? votantes,
    Object? resposta = kUnset,
  }) =>
      Sugestao(
        id: id,
        titulo: titulo,
        descricao: descricao,
        categoria: categoria,
        status: status ?? this.status,
        votos: votos ?? this.votos,
        votantes: votantes ?? this.votantes,
        resposta: escolher<String>(resposta, this.resposta),
        aptoAutor: aptoAutor,
        criadaEm: criadaEm,
      );
}
