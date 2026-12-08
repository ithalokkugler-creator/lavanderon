import 'codec.dart';
import 'config.dart';
import 'conteudo.dart';
import 'maquina.dart';
import 'pessoas.dart';

/// Faixa que a plataforma permite ao síndico numa regra (seção 4.5).
class FaixaRegra {
  const FaixaRegra(this.min, this.max, {this.travada = false});
  final int min;
  final int max;

  /// Regra fixada pela plataforma: o síndico não muda.
  final bool travada;

  bool permite(int v) => !travada && v >= min && v <= max;

  Mapa toMap() => {'min': min, 'max': max, if (travada) 'travada': true};
  static FaixaRegra fromMap(Map m) => FaixaRegra(
        (m['min'] as num).toInt(),
        (m['max'] as num).toInt(),
        travada: m['travada'] as bool? ?? false,
      );
}

/// Travas das regras de um condomínio. Chave = nome do campo em
/// `ConfigRegras.toMap()` ("toleranciaMin"). Regra sem trava = só o limite
/// técnico do código (`camposRegras`). O motor confere as travas quando o
/// síndico muda uma regra; a plataforma passa por cima (só o limite técnico).
class TravasRegras {
  const TravasRegras([this.faixas = const {}]);
  final Map<String, FaixaRegra> faixas;

  FaixaRegra? de(String chave) => faixas[chave];

  /// Cópia com a faixa de [chave] trocada ([faixa] `null` = sem trava).
  TravasRegras com(String chave, FaixaRegra? faixa) => TravasRegras({
        for (final e in faixas.entries)
          if (e.key != chave) e.key: e.value,
        chave: ?faixa,
      });

  /// Travas sugeridas na seção 4.5 da preparação.
  static const padrao = TravasRegras({
    'slotMin': FaixaRegra(60, 60, travada: true),
    'antecedenciaDias': FaixaRegra(1, 14),
    'lavagensDia': FaixaRegra(1, 4),
    'secagensDia': FaixaRegra(1, 4),
    'lavagensSemana': FaixaRegra(1, 14),
    'secagensSemana': FaixaRegra(1, 14),
    'futurasMax': FaixaRegra(1, 10),
    'duracaoMaxMin': FaixaRegra(60, 180),
    'checkinAntesMin': FaixaRegra(0, 30),
    'toleranciaMin': FaixaRegra(10, 30),
    'prazoRetiradaMin': FaixaRegra(5, 30),
  });

  Mapa toMap() => {for (final e in faixas.entries) e.key: e.value.toMap()};
  static TravasRegras fromMap(Object? m) => m is Map
      ? TravasRegras({
          for (final e in m.entries)
            e.key as String: FaixaRegra.fromMap(e.value as Map),
        })
      : const TravasRegras();
}

/// Funções que a plataforma liga e desliga por condomínio.
abstract final class Recursos {
  static const combo = 'combo';
  static const tablet = 'tablet';
  static const sugestoes = 'sugestoes';
  static const roupaRetirada = 'roupaRetirada';
  static const pedidosAcesso = 'pedidosAcesso';

  static const padrao = {
    combo: true,
    tablet: true,
    sugestoes: true,
    roupaRetirada: true,
    pedidosAcesso: true,
  };
}

/// Tudo o que um condomínio precisa para começar (seção 7.2). Vai inteiro
/// dentro da ação nº 1 da fila (`inicializar`).
class DefinicaoCondominio {
  const DefinicaoCondominio({
    required this.nome,
    required this.nomeCurto,
    this.fusoMinutos = -180,
    required this.apartamentos,
    this.moradores = const [],
    required this.maquinas,
    this.config = const ConfigRegras(),
    this.travas = TravasRegras.padrao,
    this.recursos = Recursos.padrao,
    this.noticias = const [],
    this.tutoriais = const [],
    this.exemplo,
  });

  /// "Residencial Aurora"
  final String nome;

  /// "Aurora" → "Lavanderia do Aurora"
  final String nomeCurto;

  /// Diferença para o UTC, em minutos (-180 = Brasília, -240 = Manaus).
  final int fusoMinutos;
  final List<Apartamento> apartamentos;
  final List<Morador> moradores;
  final List<Maquina> maquinas;
  final ConfigRegras config;
  final TravasRegras travas;
  final Map<String, bool> recursos;
  final List<Noticia> noticias;
  final List<Tutorial> tutoriais;

  /// Dados de demonstração em vez de um cadastro real ("vision" = o Vision
  /// fictício com Maria, Carlos…). Usado em pilotos e apresentações.
  final String? exemplo;

  Mapa toMap() => {
        'nome': nome,
        'nomeCurto': nomeCurto,
        'fusoMinutos': fusoMinutos,
        'apartamentos': [for (final a in apartamentos) apartamentoParaMapa(a)],
        'moradores': [for (final m in moradores) moradorParaMapa(m)],
        'maquinas': [for (final m in maquinas) maquinaParaMapa(m)],
        'config': config.toMap(),
        'travas': travas.toMap(),
        'recursos': recursos,
        'noticias': [for (final n in noticias) noticiaParaMapa(n)],
        'tutoriais': [for (final t in tutoriais) tutorialParaMapa(t)],
        if (exemplo != null) 'exemplo': exemplo,
      };

  static DefinicaoCondominio fromMap(Map m) {
    List<T> lista<T>(String k, T Function(Mapa) f) => [
          for (final x in (m[k] as List? ?? const []))
            f(Map<String, dynamic>.from(x as Map)),
        ];
    return DefinicaoCondominio(
      nome: m['nome'] as String? ?? '',
      nomeCurto: m['nomeCurto'] as String? ?? m['nome'] as String? ?? '',
      fusoMinutos: (m['fusoMinutos'] as num?)?.toInt() ?? -180,
      apartamentos: lista('apartamentos', apartamentoDeMapa),
      moradores: lista('moradores', moradorDeMapa),
      maquinas: lista('maquinas', maquinaDeMapa),
      config: configDeMapa(m['config']),
      travas: TravasRegras.fromMap(m['travas']),
      recursos: {
        ...Recursos.padrao,
        if (m['recursos'] is Map)
          for (final e in (m['recursos'] as Map).entries)
            e.key as String: e.value as bool,
      },
      noticias: lista('noticias', noticiaDeMapa),
      tutoriais: lista('tutoriais', tutorialDeMapa),
      exemplo: m['exemplo'] as String?,
    );
  }
}

/// O que as telas precisam saber do condomínio aberto.
class InfoCondominio {
  const InfoCondominio({
    required this.nome,
    required this.nomeCurto,
    this.fusoMinutos = -180,
    this.temBlocos = false,
    this.recursos = Recursos.padrao,
    this.travas = const TravasRegras(),
    this.personalizadas = const {},
    this.demonstracao = false,
    this.suspensao,
  });

  /// Regras que o síndico mudou (as outras seguem o padrão da plataforma;
  /// tarefas em massa podem pular as personalizadas).
  final Set<String> personalizadas;

  /// Mensagem da CicloCerto quando o condomínio está suspenso.
  final String? suspensao;

  /// Condomínio com dados fictícios (demonstração ou piloto de exemplo).
  final bool demonstracao;

  final String nome;
  final String nomeCurto;
  final int fusoMinutos;

  /// Algum apartamento tem bloco: a entrada aceita letras.
  final bool temBlocos;
  final Map<String, bool> recursos;
  final TravasRegras travas;

  bool recurso(String r) => recursos[r] ?? true;

  /// "Lavanderia do Vision"
  String get assinatura => 'Lavanderia do $nomeCurto';
}

// ----------------------------------------------------- Apartamentos

/// "A-101", "a 101", "A101" e "a101" valem o mesmo: minúsculas, sem
/// espaços, hífens nem pontos. Zeros à esquerda do número também caem.
String normalizarRotulo(String s) {
  var t = s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  if (RegExp(r'^\d+$').hasMatch(t)) t = t.replaceFirst(RegExp(r'^0+(?=\d)'), '');
  return t;
}

/// Monta os apartamentos de "andares × finais" (seção 5.4).
/// [blocos] vazio = prédio sem blocos (rótulo "302"); com blocos, "A-302".
/// [naoExistem] = rótulos que não existem (ex.: "119", "A-120").
List<Apartamento> gerarApartamentos({
  List<String> blocos = const [],
  required int andarDe,
  required int andarAte,
  required int finalDe,
  required int finalAte,
  Set<String> naoExistem = const {},
}) {
  final fora = naoExistem.map(normalizarRotulo).toSet();
  final lista = <Apartamento>[];
  var ordem = 0;
  for (final b in blocos.isEmpty ? <String?>[null] : blocos) {
    for (var andar = andarDe; andar <= andarAte; andar++) {
      for (var f = finalDe; f <= finalAte; f++) {
        final numero = '$andar${f.toString().padLeft(2, '0')}';
        final rotulo = b == null ? numero : '$b-$numero';
        if (fora.contains(normalizarRotulo(rotulo))) continue;
        lista.add(Apartamento(
          id: rotulo,
          andar: andar,
          bloco: b,
          ordem: ++ordem,
        ));
      }
    }
  }
  return lista;
}

/// Um apartamento por linha, como na planilha ("A-101", "Casa 7").
/// O andar sai do número quando der (101 → 1º andar; casas ficam no 0).
List<Apartamento> apartamentosDeLista(String texto) {
  final vistos = <String>{};
  final lista = <Apartamento>[];
  var ordem = 0;
  for (final linha in texto.split(RegExp(r'[\r\n]+'))) {
    final rotulo = linha.trim();
    if (rotulo.isEmpty || !vistos.add(normalizarRotulo(rotulo))) continue;
    final bloco = RegExp(r'^([A-Za-z]{1,3})[\s\-]+\d').firstMatch(rotulo)?.group(1);
    final numero = RegExp(r'(\d+)$').firstMatch(rotulo)?.group(1);
    final andar = numero != null && numero.length >= 3
        ? int.parse(numero) ~/ 100
        : 0;
    lista.add(Apartamento(
      id: rotulo,
      andar: andar,
      bloco: bloco?.toUpperCase(),
      ordem: ++ordem,
    ));
  }
  return lista;
}

/// Lavadoras e secadoras com os nomes padrão ("Lavadora 1"…).
List<Maquina> gerarMaquinas({
  required int lavadoras,
  required int secadoras,
  int cicloLavadoraMin = 45,
  int cicloSecadoraMin = 60,
}) =>
    [
      for (var i = 1; i <= lavadoras; i++)
        Maquina(
          id: 'lav$i',
          nome: 'Lavadora $i',
          nomeCurto: 'Lav $i',
          tipo: TipoMaquina.lavadora,
          ordem: i,
          cicloMin: cicloLavadoraMin,
        ),
      for (var i = 1; i <= secadoras; i++)
        Maquina(
          id: 'sec$i',
          nome: 'Secadora $i',
          nomeCurto: 'Sec $i',
          tipo: TipoMaquina.secadora,
          ordem: lavadoras + i,
          cicloMin: cicloSecadoraMin,
        ),
    ];
