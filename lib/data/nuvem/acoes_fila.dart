import '../../domain/app_erro.dart';
import '../../domain/models/models.dart';
import '../demo/demo_lavanderon_repository.dart';
import '../demo/estado_demo.dart';
import '../demo/versao_regras.dart';

/// A fila trouxe uma ação que esta versão do app não conhece: outro aparelho
/// já usa uma versão mais nova. Daqui em diante o estado local está errado.
class AcaoDesconhecida implements Exception {
  const AcaoDesconhecida(this.tipo);
  final String tipo;

  @override
  String toString() => 'AcaoDesconhecida($tipo)';
}

/// Datas vão na fila como milissegundos da hora de parede do condomínio
/// (veja `RelogioNuvem`).
DateTime? dataDaFila(Object? ms) => ms is num
    ? DateTime.fromMillisecondsSinceEpoch(ms.toInt(), isUtc: true)
    : null;
int? dataParaFila(DateTime? d) => d?.millisecondsSinceEpoch;

/// Reaplica no motor [m] uma ação gravada na fila. Precisa ser 100%
/// determinística e aceitar as ações antigas para sempre: campo novo é
/// opcional na leitura.
///
/// Ação nova entra também em `Permissoes.exigidaPara` e na função `exigida`
/// do `firestore.rules` (um teste compara os três).
Future<Object?> aplicarAcao(
    DemoLavanderonRepository m, String tipo, Map<String, dynamic> d) {
  final e = m.estado;
  final v = d[campoRegras];
  final doApp = v is int ? v.clamp(regrasSemVersao, versaoRegras) : regrasSemVersao;
  if (!e.inicializado) {
    e.regras = doApp;
  } else if (doApp > e.regras) {
    // A primeira ação de um app mais novo. O que houve até este instante
    // ainda é contado pelas regras de antes.
    m.porEmDia();
    e.regras = doApp;
  }
  e.regrasDaAcao = doApp;
  try {
    return _executar(m, tipo, d);
  } finally {
    e.regrasDaAcao = null;
  }
}

Future<Object?> _executar(
    DemoLavanderonRepository m, String tipo, Map<String, dynamic> d) {
  // Quem grava direto na fila (fora do app) pode mandar qualquer coisa, e o
  // app publicado não confere tipos sozinho: um número no lugar de um texto
  // entraria no estado e quebraria a tela de todo mundo.
  Never invalida(String campo) => throw AppErro('ACAO_INVALIDA', 'Pedido com dados inválidos ($campo).');
  T valor<T>(String campo) {
    final v = d[campo];
    return v is T ? v : invalida(campo);
  }

  String txt(String campo) => valor<String>(campo);
  String? txtOuNulo(String campo) => valor<String?>(campo);
  int inteiro(String campo) => valor<num>(campo).toInt();
  int? inteiroOuNulo(String campo) => valor<num?>(campo)?.toInt();
  bool sim(String campo) => valor<bool>(campo);
  DateTime data(String campo) => dataDaFila(valor<num>(campo))!;
  DateTime? dataOuNulo(String campo) => dataDaFila(valor<num?>(campo));
  Map<String, dynamic> mapa(String campo) => Map<String, dynamic>.from(valor<Map>(campo));
  T um<T extends Enum>(List<T> valores, String campo) {
    for (final v in valores) {
      if (v.name == d[campo]) return v;
    }
    invalida(campo);
  }

  Morador morador() {
    final id = d['quem'];
    final achado = id is String ? m.moradorPorId(id) : null;
    if (achado == null) {
      throw const AppErro('NAO_ENCONTRADO', 'Morador não encontrado.');
    }
    return achado;
  }

  return switch (tipo) {
    'inicializar' => m.inicializar(DefinicaoCondominio.fromMap(mapa('definicao'))),
    'cadastrarMorador' => m.cadastrarMorador(txt('apto'), txt('nome')),
    'editarMorador' => m.editarMorador(txt('id'), txt('nome')),
    'removerMorador' => m.removerMorador(txt('id')),
    'aprovarPedido' => m.aprovarPedido(txt('id')),
    'recusarPedido' => m.recusarPedido(txt('id')),
    'importarMoradores' => m.importarMoradores(txt('texto')),
    'pedirAcesso' => m.pedirAcesso(txt('apto'), txt('nome'), txtOuNulo('obs')),
    'reservar' => m.reservar(
        quem: morador(),
        inicio: data('inicio'),
        tipo: um(TipoMaquina.values, 'tipo'),
        maquinaId: txtOuNulo('maquinaId'),
        origem: um(OrigemAcao.values, 'origem'),
        duracaoMin: inteiroOuNulo('duracaoMin'),
        programa: txtOuNulo('programa')),
    'reservarCombo' => m.reservarCombo(
        quem: morador(),
        inicioLavagem: data('inicioLavagem'),
        lavadoraId: txtOuNulo('lavadoraId'),
        secadoraId: txtOuNulo('secadoraId'),
        origem: um(OrigemAcao.values, 'origem'),
        duracaoLavagemMin: inteiroOuNulo('duracaoLavagemMin'),
        programaLavagem: txtOuNulo('programaLavagem'),
        duracaoSecagemMin: inteiroOuNulo('duracaoSecagemMin'),
        programaSecagem: txtOuNulo('programaSecagem')),
    'usarAgora' => m.usarAgora(
        quem: morador(),
        maquinaId: txt('maquinaId'),
        duracaoMin: inteiro('duracaoMin'),
        programa: txtOuNulo('programa'),
        origem: um(OrigemAcao.values, 'origem')),
    'confirmarUso' => m.confirmarUso(
        reservaId: txt('reservaId'),
        quem: morador(),
        duracaoMin: inteiro('duracaoMin'),
        programa: txtOuNulo('programa'),
        origem: um(OrigemAcao.values, 'origem'),
        maquinaId: txtOuNulo('maquinaId')),
    'ajustarCronometro' =>
      m.ajustarCronometro(txt('reservaId'), inteiro('deltaMin')),
    'finalizar' => m.finalizar(txt('reservaId'), morador()),
    'cancelar' => m.cancelar(txt('reservaId'), morador()),
    'trocarMaquina' => m.trocarMaquina(
        reservaId: txt('reservaId'),
        novaMaquinaId: txt('novaMaquinaId'),
        quem: morador()),
    'maquinaOcupada' => m.maquinaOcupada(
        reservaId: txt('reservaId'),
        quem: morador(),
        destinoMaquinaId: txt('destinoMaquinaId')),
    'relatarProblemaMaquina' => m.relatarProblemaMaquina(
        quem: d['quem'] == null ? null : morador(),
        maquinaId: txt('maquinaId'),
        categoria: txt('categoria'),
        impedeUso: sim('impedeUso'),
        descricao: txtOuNulo('descricao'),
        origem: um(OrigemAcao.values, 'origem')),
    'relatarProblemaLavanderia' => m.relatarProblemaLavanderia(
        quem: morador(),
        categoria: txt('categoria'),
        urgente: sim('urgente'),
        descricao: txtOuNulo('descricao')),
    'roupaNaMaquina' => m.roupaNaMaquina(
        quem: morador(),
        maquinaId: txt('maquinaId'),
        retirei: sim('retirei'),
        local: d['local'] == null ? null : um(LocalRoupa.values, 'local'),
        localTexto: txtOuNulo('localTexto'),
        forcarAntecipada: sim('forcarAntecipada')),
    'minhaRoupaFoiRetirada' => m.minhaRoupaFoiRetirada(
        quem: morador(),
        maquinaId: txt('maquinaId'),
        ondeEncontrou: um(LocalRoupa.values, 'ondeEncontrou'),
        comentario: txtOuNulo('comentario')),
    'roupaRecolhida' => m.roupaRecolhida(txt('roupaId'), morador()),
    'marcarAvisoLido' => m.marcarAvisoLido(txt('id')),
    // Até a versão 1.0 a ação não dizia quem leu.
    'marcarNoticiaLida' => d['quem'] == null
        ? m.marcarNoticiaLidaAnonima(txt('id'))
        : m.marcarNoticiaLida(txt('id'), morador()),
    'marcarAvisosLidos' =>
      m.marcarAvisosLidos([for (final id in valor<List>('ids')) if (id is String) id]),
    'criarSugestao' => m.criarSugestao(
        quem: morador(),
        titulo: txt('titulo'),
        descricao: txt('descricao'),
        categoria: txt('categoria')),
    'votarSugestao' => m.votarSugestao(txt('id'), morador()),
    'responderAvisoConduta' =>
      m.responderAvisoConduta(txt('id'), txt('texto'),
          quem: d['quem'] == null ? null : morador()),
    'bloquearMaquina' => m.bloquearMaquina(txt('maquinaId'), txt('motivo')),
    'liberarMaquina' => m.liberarMaquina(txt('maquinaId')),
    'colocarManutencao' => m.colocarManutencao(
        txt('maquinaId'), txt('motivo'), dataOuNulo('previsao')),
    'voltarCirculacao' => m.voltarCirculacao(txt('maquinaId')),
    'adicionarMaquina' => m.adicionarMaquina(
        nome: txt('nome'),
        tipo: um(TipoMaquina.values, 'tipo'),
        nomeCurto: txtOuNulo('nomeCurto'),
        cicloMin: inteiroOuNulo('cicloMin')),
    'renomearMaquina' => m.renomearMaquina(txt('maquinaId'), txt('nome'),
        nomeCurto: txtOuNulo('nomeCurto')),
    'desativarMaquina' => m.desativarMaquina(txt('maquinaId')),
    'reativarMaquina' => m.reativarMaquina(txt('maquinaId')),
    'darBaixaRoupa' => m.darBaixaRoupa(txt('roupaId')),
    'responderSugestao' => m.responderSugestao(
        txt('id'), um(StatusSugestao.values, 'status'),
        resposta: txtOuNulo('resposta')),
    'atualizarOcorrencia' => m.atualizarOcorrencia(
        txt('id'), um(StatusOcorrencia.values, 'status'),
        resposta: txtOuNulo('resposta')),
    'enviarAvisoConduta' => m.enviarAvisoConduta(txt('id')),
    'definirAptoAtivo' => m.definirAptoAtivo(txt('aptoId'), sim('ativo')),
    'publicarNoticia' => m.publicarNoticia(
        titulo: txt('titulo'),
        corpo: txt('corpo'),
        prioridade: um(PrioridadeNoticia.values, 'prioridade'),
        fixada: sim('fixada')),
    'editarNoticia' => m.editarNoticia(
        id: txt('id'),
        titulo: txt('titulo'),
        corpo: txt('corpo'),
        prioridade: um(PrioridadeNoticia.values, 'prioridade'),
        fixada: sim('fixada'),
        avisarDeNovo: valor<bool?>('avisarDeNovo') ?? false),
    'fixarNoticia' => m.fixarNoticia(txt('id'), sim('fixada')),
    'apagarNoticia' => m.apagarNoticia(txt('id')),
    'atualizarConfig' => m.atualizarConfig(ConfigRegras.fromMap(mapa('config'))),
    'fecharLavanderia' =>
      m.fecharLavanderia(txt('motivo'), ate: dataOuNulo('ate')),
    'reabrirLavanderia' => m.reabrirLavanderia(),
    'programarFechamento' => m.programarFechamento(
        motivo: txt('motivo'), inicio: data('inicio'), fim: data('fim')),
    'cancelarFechamento' => m.cancelarFechamento(txt('id')),
    'cancelarReservaAdmin' =>
      m.cancelarReservaAdmin(txt('reservaId'), txt('motivo')),
    'plataforma.config' =>
      m.atualizarConfigPlataforma(ConfigRegras.fromMap(mapa('config'))),
    'plataforma.dados' => m.atualizarDadosPlataforma(txt('nome'), txt('nomeCurto')),
    'plataforma.travas' =>
      m.atualizarTravas(TravasRegras.fromMap(mapa('travas'))),
    'plataforma.suspender' => m.suspender(txt('mensagem')),
    'plataforma.reativar' => m.reativar(),
    _ => throw AcaoDesconhecida(tipo),
  };
}

/// Aplica as ações da fila no motor de um aparelho ligado.
///
/// Entre uma ação e outra a rotina por minuto roda pela hora do aparelho. Se
/// ele ficou sem internet (ou está com o relógio adiantado), a rotina passa
/// na frente de ações que só chegam depois: uma reserva confirmada às 19:05
/// já teria virado "não compareceu", e este aparelho ficaria diferente dos
/// outros para sempre. Por isso ele guarda o estado logo depois da última
/// ação e, quando chega uma ação mais antiga que a rotina, volta a ele.
class AplicadorFila {
  AplicadorFila(this.motor);
  final DemoLavanderonRepository motor;
  EstadoGuardado? _base;

  /// Estado logo depois da última ação, igual em todos os aparelhos.
  EstadoGuardado? get base => _base;

  /// Chame depois de carregar uma foto ou o cache, e no fim de cada leva de
  /// ações, antes de a rotina por minuto andar.
  void guardarBase() => _base = motor.estado.guardar();

  /// Aplica a ação nº [seq], gravada em [t]. O relógio do motor já deve
  /// estar parado em [t].
  Future<Object?> aplicar(
      int seq, DateTime t, String tipo, Map<String, dynamic> dados) {
    final base = _base;
    if (base != null && motor.ultimoTick.isAfter(t)) {
      motor.estado.voltarPara(base);
    }
    motor.escopoAcao = 'q$seq';
    try {
      return aplicarAcao(motor, tipo, dados);
    } finally {
      motor.escopoAcao = null;
    }
  }
}
