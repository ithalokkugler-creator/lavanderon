import 'condominio.dart';
import 'config.dart';
import 'permissoes.dart';

/// Modelos da Área da Plataforma (seção 3 e item 1.1 da preparação): o
/// nível acima dos condomínios, usado pelo dono e pelo suporte da
/// CicloCerto. Nada aqui importa o Flutter.

enum SituacaoCondominio {
  /// Funcionando.
  ativo,

  /// Suspenso pela plataforma (ex.: sem pagamento): a lavanderia fica
  /// fechada com a mensagem da CicloCerto; nada se perde.
  suspenso;

  String get rotulo => switch (this) {
        ativo => 'Ativo',
        suspenso => 'Suspenso',
      };
}

/// Um condomínio na lista da plataforma, com números para o painel.
class ResumoCondominio {
  const ResumoCondominio({
    required this.id,
    required this.nome,
    required this.nomeCurto,
    required this.situacao,
    this.mensagemSuspensao,
    required this.criadoEm,
    required this.chave,
    this.apartamentos = 0,
    this.moradores = 0,
    this.lavadoras = 0,
    this.secadoras = 0,
    this.ocorrenciasAbertas = 0,
    this.pedidosAcesso = 0,
    this.reservasHoje = 0,
    this.equipe = 0,
    this.convitesPendentes = 0,
    this.personalizadas = const {},
    this.demonstracao = false,
    this.carregando = false,
  });

  /// Ainda abrindo (números, situação e equipe chegam em seguida).
  final bool carregando;

  /// Código do condomínio ("aurora"); vai no link `…/c/aurora`.
  final String id;
  final String nome;
  final String nomeCurto;
  final SituacaoCondominio situacao;
  final String? mensagemSuspensao;
  final DateTime criadoEm;

  /// Chave de acesso dos aparelhos (vai no link e no QR).
  final String chave;
  final int apartamentos;
  final int moradores;
  final int lavadoras;
  final int secadoras;
  final int ocorrenciasAbertas;
  final int pedidosAcesso;
  final int reservasHoje;

  /// Membros ativos da equipe (síndico, zelador...).
  final int equipe;
  final int convitesPendentes;

  /// Regras que o síndico personalizou.
  final Set<String> personalizadas;
  final bool demonstracao;

  bool get suspenso => situacao == SituacaoCondominio.suspenso;
  bool get semEquipe => equipe == 0;

  /// O mesmo resumo, marcado como ainda carregando.
  ResumoCondominio comCarregando() => ResumoCondominio(
        id: id,
        nome: nome,
        nomeCurto: nomeCurto,
        situacao: situacao,
        mensagemSuspensao: mensagemSuspensao,
        criadoEm: criadoEm,
        chave: chave,
        apartamentos: apartamentos,
        moradores: moradores,
        lavadoras: lavadoras,
        secadoras: secadoras,
        ocorrenciasAbertas: ocorrenciasAbertas,
        pedidosAcesso: pedidosAcesso,
        reservasHoje: reservasHoje,
        equipe: equipe,
        convitesPendentes: convitesPendentes,
        personalizadas: personalizadas,
        demonstracao: demonstracao,
        carregando: true,
      );
}

/// Tudo o que o assistente "Novo condomínio" junta.
class NovoCondominio {
  const NovoCondominio({
    required this.codigo,
    required this.definicao,
    this.sindico,
  });

  /// Código desejado ("aurora"). Só letras minúsculas, números e hífen.
  final String codigo;
  final DefinicaoCondominio definicao;

  /// Convite para o síndico, criado junto (opcional).
  final NovoConvite? sindico;
}

/// Dados de cadastro que a plataforma pode mudar depois de criado.
class DadosCondominio {
  const DadosCondominio({
    required this.nome,
    required this.nomeCurto,
  });
  final String nome;
  final String nomeCurto;
}

/// Pessoa da equipe de um condomínio (`condominios/{c}/membros/{uid}`).
class MembroCondominio {
  const MembroCondominio({
    required this.uid,
    required this.nome,
    required this.email,
    required this.papel,
    required this.permissoes,
    this.ativo = true,
    required this.desde,
  });

  final String uid;
  final String nome;
  final String email;
  final String papel;
  final Set<String> permissoes;
  final bool ativo;
  final DateTime desde;

  String get papelLegivel => rotuloPapel(papel);

  MembroCondominio copyWith({Set<String>? permissoes, bool? ativo, String? papel}) =>
      MembroCondominio(
        uid: uid,
        nome: nome,
        email: email,
        papel: papel ?? this.papel,
        permissoes: permissoes ?? this.permissoes,
        ativo: ativo ?? this.ativo,
        desde: desde,
      );
}

String rotuloPapel(String papel) => switch (papel) {
      'sindico' => 'Síndico',
      'subsindico' => 'Subsíndico',
      'zelador' => 'Zelador',
      'conselho' => 'Conselho',
      _ => papel,
    };

const papeisEquipe = ['sindico', 'subsindico', 'zelador', 'conselho'];

/// Pedido para convidar alguém para a equipe.
class NovoConvite {
  const NovoConvite({
    required this.email,
    required this.nome,
    required this.papel,
    this.escolhidas,
  });

  final String email;
  final String nome;
  final String papel;

  /// Permissões escolhidas uma a uma; `null` = o pacote do papel.
  final Set<String>? escolhidas;

  Set<String> get permissoes => escolhidas ?? Permissoes.pacote(papel);
}

/// Convite gravado (`condominios/{c}/convites/{token}`). Vale 7 dias e uma
/// vez só; o e-mail de quem aceita precisa ser o mesmo.
class Convite {
  const Convite({
    required this.token,
    required this.condoId,
    required this.email,
    required this.nome,
    required this.papel,
    required this.permissoes,
    required this.criadoEm,
    required this.expiraEm,
    required this.criadoPor,
    this.usadoEm,
    this.cancelado = false,
  });

  final String token;
  final String condoId;
  final String email;
  final String nome;
  final String papel;
  final Set<String> permissoes;
  final DateTime criadoEm;
  final DateTime expiraEm;
  final String criadoPor;
  final DateTime? usadoEm;
  final bool cancelado;

  static const validade = Duration(days: 7);

  bool pendente(DateTime agora) =>
      usadoEm == null && !cancelado && agora.isBefore(expiraEm);

  String situacao(DateTime agora) => cancelado
      ? 'Cancelado'
      : usadoEm != null
          ? 'Aceito'
          : agora.isBefore(expiraEm)
              ? 'Aguardando'
              : 'Vencido';

  Convite copyWith({DateTime? usadoEm, bool? cancelado}) => Convite(
        token: token,
        condoId: condoId,
        email: email,
        nome: nome,
        papel: papel,
        permissoes: permissoes,
        criadoEm: criadoEm,
        expiraEm: expiraEm,
        criadoPor: criadoPor,
        usadoEm: usadoEm ?? this.usadoEm,
        cancelado: cancelado ?? this.cancelado,
      );
}

// ------------------------------------------------------ Tarefas em massa

enum TipoTarefa {
  /// Muda o valor de uma regra.
  regra,

  /// Muda a faixa que o síndico pode usar numa regra.
  trava,

  /// Publica o mesmo comunicado em vários condomínios.
  comunicado;

  String get rotulo => switch (this) {
        regra => 'Mudar uma regra',
        trava => 'Mudar a faixa do síndico',
        comunicado => 'Publicar comunicado',
      };
}

enum EscopoTarefa {
  /// Todos os condomínios ativos.
  todos,

  /// Só quem ainda usa o valor padrão (o síndico não personalizou).
  padrao,

  /// Os condomínios escolhidos.
  selecionados;

  String get rotulo => switch (this) {
        todos => 'Todos',
        padrao => 'Só quem usa o padrão',
        selecionados => 'Escolher',
      };
}

/// O que uma tarefa em massa vai fazer (antes de executar).
class PedidoTarefa {
  const PedidoTarefa({
    required this.tipo,
    this.campo,
    this.valor,
    this.faixa,
    this.titulo,
    this.corpo,
    this.escopo = EscopoTarefa.todos,
    this.condominios = const {},
  });

  final TipoTarefa tipo;

  /// Chave de `camposRegras` (regra e trava).
  final String? campo;

  /// Novo valor (regra).
  final int? valor;

  /// Nova faixa (trava).
  final FaixaRegra? faixa;

  /// Comunicado.
  final String? titulo;
  final String? corpo;
  final EscopoTarefa escopo;

  /// Condomínios escolhidos (escopo `selecionados`).
  final Set<String> condominios;

  CampoRegra? get campoRegra => campo == null ? null : CampoRegra.porChave(campo!);

  /// "Tolerância para confirmar = 20 min".
  String get descricao => switch (tipo) {
        TipoTarefa.regra =>
          '${campoRegra?.rotulo ?? campo} = ${campoRegra?.formatar(valor ?? 0) ?? valor}',
        TipoTarefa.trava => faixa!.travada
            ? '${campoRegra?.rotulo ?? campo}: travada pela CicloCerto'
            : '${campoRegra?.rotulo ?? campo}: síndico escolhe de ${campoRegra?.formatar(faixa!.min)} a ${campoRegra?.formatar(faixa!.max)}',
        TipoTarefa.comunicado => 'Comunicado "${titulo ?? ''}"',
      };
}

enum SituacaoItem {
  /// Vai mudar / mudou.
  muda,

  /// Já está com esse valor.
  igual,

  /// O síndico escolheu outro valor e o escopo é "só quem usa o padrão".
  mantem,

  /// Ficou de fora (suspenso ou não escolhido).
  fora,

  /// Deu erro ao aplicar.
  erro,

  /// Voltou ao valor de antes (desfazer).
  desfeito;

  String get rotulo => switch (this) {
        muda => 'Muda',
        igual => 'Já está assim',
        mantem => 'Mantém o valor do síndico',
        fora => 'Fora',
        erro => 'Erro',
        desfeito => 'Desfeito',
      };
}

/// Um condomínio dentro de uma tarefa (prévia ou relatório).
class ItemTarefa {
  const ItemTarefa({
    required this.condoId,
    required this.nome,
    required this.situacao,
    this.antes,
    this.depois,
    this.mensagem,
    this.aplicado = false,
  });

  final String condoId;
  final String nome;
  final SituacaoItem situacao;

  /// Valor de antes e de depois, já formatados ("15 min").
  final String? antes;
  final String? depois;
  final String? mensagem;

  /// A mudança foi gravada (entra no desfazer).
  final bool aplicado;

  ItemTarefa copyWith({SituacaoItem? situacao, String? mensagem, bool? aplicado}) =>
      ItemTarefa(
        condoId: condoId,
        nome: nome,
        situacao: situacao ?? this.situacao,
        antes: antes,
        depois: depois,
        mensagem: mensagem ?? this.mensagem,
        aplicado: aplicado ?? this.aplicado,
      );
}

class PreviaTarefa {
  const PreviaTarefa(this.pedido, this.itens);
  final PedidoTarefa pedido;
  final List<ItemTarefa> itens;

  int get mudam => itens.where((i) => i.situacao == SituacaoItem.muda).length;
  int contar(SituacaoItem s) => itens.where((i) => i.situacao == s).length;
}

enum AndamentoTarefa { executando, concluida, desfeita }

/// Tarefa já executada: relatório e desfazer.
class TarefaEmMassa {
  const TarefaEmMassa({
    required this.id,
    required this.pedido,
    required this.itens,
    required this.andamento,
    required this.criadaEm,
    required this.autor,
  });

  final String id;
  final PedidoTarefa pedido;
  final List<ItemTarefa> itens;
  final AndamentoTarefa andamento;
  final DateTime criadaEm;
  final String autor;

  int get aplicados => itens.where((i) => i.aplicado).length;
  int get previstos => itens.where((i) => i.situacao == SituacaoItem.muda || i.aplicado || i.situacao == SituacaoItem.erro || i.situacao == SituacaoItem.desfeito).length;
  int get erros => itens.where((i) => i.situacao == SituacaoItem.erro).length;

  /// Comunicados não têm desfazer (cada síndico apaga, se quiser).
  bool get podeDesfazer =>
      andamento == AndamentoTarefa.concluida &&
      pedido.tipo != TipoTarefa.comunicado &&
      aplicados > 0;
}

// --------------------------------------------------------------- Modelos

/// Valores prontos para criar condomínios (regras e faixas do síndico).
class ModeloRegras {
  const ModeloRegras({
    required this.id,
    required this.nome,
    this.descricao = '',
    this.config = const ConfigRegras(),
    this.travas = TravasRegras.padrao,
    this.padrao = false,
  });

  final String id;
  final String nome;
  final String descricao;
  final ConfigRegras config;
  final TravasRegras travas;

  /// O modelo sugerido no "Novo condomínio".
  final bool padrao;
}

// ------------------------------------------------------------- Auditoria

/// Uma linha do registro de tudo o que a plataforma fez
/// (`plataforma/geral/auditoria`). Nunca é editada nem apagada.
class RegistroAuditoria {
  const RegistroAuditoria({
    required this.id,
    required this.quando,
    required this.autor,
    required this.acao,
    required this.detalhe,
    this.condoId,
  });

  final String id;
  final DateTime quando;
  final String autor;

  /// "condominio.criar", "suporte.entrar", "tarefa.executar"...
  final String acao;
  final String detalhe;
  final String? condoId;
}

// ---------------------------------------------------------- Configuração

class ConfigPlataforma {
  const ConfigPlataforma({
    this.enderecoSite = 'https://ciclocerto-vision.web.app',
    this.whatsappSuporte = '',
    this.emailSuporte = '',
    this.versaoMinima = '1.0.0',
    this.avisoGeral = '',
  });

  /// Documento `plataforma/geral`. Campo que falta ou está vazio fica com o
  /// valor padrão.
  static ConfigPlataforma fromMap(Map? m) {
    const p = ConfigPlataforma();
    String texto(String k, String padrao) {
      final v = m?[k];
      return v is String && v.trim().isNotEmpty ? v.trim() : padrao;
    }

    return ConfigPlataforma(
      enderecoSite: texto('enderecoSite', p.enderecoSite),
      whatsappSuporte: texto('whatsappSuporte', p.whatsappSuporte),
      emailSuporte: texto('emailSuporte', p.emailSuporte),
      versaoMinima: texto('versaoMinima', p.versaoMinima),
      avisoGeral: texto('avisoGeral', p.avisoGeral),
    );
  }

  /// Endereço do app, base dos links e QR ("https://…web.app").
  final String enderecoSite;
  final String whatsappSuporte;
  final String emailSuporte;

  /// Aparelhos com versão menor mostram "Há uma versão nova" e recarregam
  /// quando a pessoa toca (veja `versaoApp`).
  final String versaoMinima;

  /// Aviso mostrado em todos os condomínios (vazio = nenhum).
  final String avisoGeral;

  String linkCondominio(String condoId, String chave) =>
      '${_semBarra(enderecoSite)}/c/$condoId?k=$chave';

  String linkConvite(String condoId, String token) =>
      '${_semBarra(enderecoSite)}/c/$condoId/#/convite/$token';

  static String _semBarra(String s) =>
      s.endsWith('/') ? s.substring(0, s.length - 1) : s;

  ConfigPlataforma copyWith({
    String? enderecoSite,
    String? whatsappSuporte,
    String? emailSuporte,
    String? versaoMinima,
    String? avisoGeral,
  }) =>
      ConfigPlataforma(
        enderecoSite: enderecoSite ?? this.enderecoSite,
        whatsappSuporte: whatsappSuporte ?? this.whatsappSuporte,
        emailSuporte: emailSuporte ?? this.emailSuporte,
        versaoMinima: versaoMinima ?? this.versaoMinima,
        avisoGeral: avisoGeral ?? this.avisoGeral,
      );
}

/// "Residencial Aurora" → "residencial-aurora" (sugestão de código).
String sugerirCodigo(String nome) {
  const de = 'áàâãäéèêëíìîïóòôõöúùûüçñ';
  const para = 'aaaaaeeeeiiiiooooouuuucn';
  final b = StringBuffer();
  for (final ch in nome.toLowerCase().split('')) {
    final i = de.indexOf(ch);
    b.write(i >= 0 ? para[i] : ch);
  }
  return b
      .toString()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
}

/// Código válido: 3 a 30 letras minúsculas, números ou hífen.
bool codigoValido(String c) => RegExp(r'^[a-z0-9][a-z0-9-]{1,28}[a-z0-9]$').hasMatch(c);
