import 'dart:async';

import 'package:collection/collection.dart';

import '../../core/formatos.dart';
import '../../core/texto.dart';
import '../../domain/app_erro.dart';
import '../../domain/lavanderon_repository.dart';
import '../../domain/models/models.dart';
import 'derivacao.dart';
import 'estado_demo.dart';
import 'historico_demo.dart';
import 'regras_admin.dart';
import 'regras_moradores.dart';
import 'regras_problemas.dart';
import 'regras_reserva.dart';
import 'relogio_demo.dart';
import 'seed_definicao.dart';
import 'seed_vision.dart';
import 'tick.dart';

/// Stream "vivo": cada ouvinte recebe o valor atual na hora e depois um novo
/// valor a cada gatilho. É um stream broadcast (vários ouvintes).
class _StreamViva<T> extends Stream<T> {
  _StreamViva(this._calc, this._gatilho);
  final T Function() _calc;
  final Stream<void> _gatilho;

  @override
  bool get isBroadcast => true;

  @override
  StreamSubscription<T> listen(
    void Function(T event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    late StreamController<T> c;
    StreamSubscription<void>? sub;
    void emitir() {
      if (c.isClosed) return;
      try {
        c.add(_calc());
      } catch (erro, pilha) {
        c.addError(erro, pilha);
      }
    }

    c = StreamController<T>(
      onListen: () {
        emitir();
        sub = _gatilho.listen((_) => emitir());
      },
      onCancel: () => sub?.cancel(),
    );
    return c.stream.listen(onData,
        onError: onError, onDone: onDone, cancelOnError: cancelOnError);
  }
}

/// Implementação em memória do repositório (o "motor" de regras). Sozinha,
/// é a demonstração com dados fictícios do Condomínio Vision e relógio
/// simulado; dentro da versão nuvem, reaplica a fila de ações.
class DemoLavanderonRepository implements LavanderonRepository {
  /// [autoTick] liga o relógio de 1 s (desligue nos testes e use
  /// [avancarRelogio]). [relogio] permite fixar a hora nos testes.
  /// [definicao] carrega um condomínio cadastrado em vez do Vision de
  /// exemplo; [vazio] começa sem nada, esperando a ação `inicializar`.
  DemoLavanderonRepository({
    RelogioDemo? relogio,
    bool autoTick = true,
    DefinicaoCondominio? definicao,
    bool vazio = false,
  })  : _estado = EstadoDemo(relogio ?? RelogioDemo()),
        _definicao = definicao {
    _d = Derivacao(_estado);
    _reservas = RegrasReserva(_estado, _d);
    _problemas = RegrasProblemas(_estado, _d, _reservas);
    _admin = RegrasAdmin(_estado, _problemas);
    _moradores = RegrasMoradores(_estado);
    _tick = Tick(_estado, _d, _problemas);
    if (definicao != null) {
      popularDeDefinicao(_estado, definicao);
    } else if (vazio) {
      _estado.inicializado = false;
      _estado.ultimoTick = _estado.relogio.inicio;
    } else {
      _popularExemplo();
    }
    _assinatura = _d.assinatura();
    if (autoTick) {
      _timer = Timer.periodic(const Duration(seconds: 1), (_) => _pulso());
    }
  }

  final EstadoDemo _estado;

  /// De onde vieram os dados iniciais (`null` = o Vision de exemplo).
  final DefinicaoCondominio? _definicao;
  late final Derivacao _d;
  late final RegrasReserva _reservas;
  late final RegrasProblemas _problemas;
  late final RegrasAdmin _admin;
  late final RegrasMoradores _moradores;
  late final Tick _tick;
  Timer? _timer;
  String _assinatura = '';

  EstadoDemo get _e => _estado;

  /// O estado inteiro (para as fotos da fila e o cache no aparelho).
  EstadoDemo get estado => _estado;

  void dispose() {
    _timer?.cancel();
    _estado.fechar();
  }

  // ---------------------------------------------------------------- Relógio

  /// Roda a rotina de cada minuto simulado ainda não processado.
  bool _processar() {
    if (!_e.inicializado) return false;
    final alvo = _e.relogio.alvoTick();
    final escopoAnterior = _e.escopoId;
    var mudou = false;
    while (true) {
      final prox = _e.ultimoTick.add(const Duration(minutes: 1));
      if (prox.isAfter(alvo)) break;
      _e.ultimoTick = prox;
      _e.agoraForcado = prox;
      if (idsDeterministicos) {
        _e.escopoId = 't${prox.millisecondsSinceEpoch ~/ 60000}';
      }
      try {
        if (_tick.executar()) mudou = true;
        if (prox.minute == 0) mudou = true;
      } finally {
        _e.agoraForcado = null;
        if (idsDeterministicos) _e.escopoId = escopoAnterior;
      }
    }
    return mudou;
  }

  // ------------------------------------------- Ganchos da versão em nuvem

  /// Ids por escopo (ação/minuto) em vez de um contador global.
  bool idsDeterministicos = false;

  /// Escopo dos ids da próxima ação reprocessada (ex.: "q12").
  set escopoAcao(String? v) => _e.escopoId = v;
  set silenciarAvisos(bool v) => _e.silenciarAvisos = v;
  set pausarNotificacoes(bool v) => _e.pausarNotificacoes = v;
  bool get pausarNotificacoesAtivo => _e.pausarNotificacoes;
  DateTime get ultimoTick => _e.ultimoTick;
  Morador? moradorPorId(String id) =>
      _e.moradores.firstWhereOrNull((m) => m.id == id);

  /// Roda a rotina por minuto até agora, sem esperar o próximo segundo.
  void porEmDia() => _processar();

  /// Força todos os streams a recalcular.
  void notificarTudo() {
    _assinatura = _d.assinatura();
    _e.notificar();
    if (!_e.segundos.isClosed) _e.segundos.add(null);
  }

  void _pulso() {
    final mudou = _processar();
    final ass = _d.assinatura();
    if (mudou || ass != _assinatura) {
      _assinatura = ass;
      _e.notificar();
    }
    if (!_e.segundos.isClosed) _e.segundos.add(null);
  }

  @override
  void avancarRelogio(Duration d) {
    _e.relogio.avancar(d);
    _processar();
    _assinatura = _d.assinatura();
    _e.notificar();
    if (!_e.segundos.isClosed) _e.segundos.add(null);
  }

  void _popularExemplo() {
    popularSeedVision(_e);
    completarHistoricoDemo(_e);
  }

  @override
  void restaurar() {
    _e.limpar();
    _e.relogio.reiniciar();
    final d = _definicao;
    d == null ? _popularExemplo() : popularDeDefinicao(_e, d);
    _assinatura = _d.assinatura();
    _e.notificar();
    if (!_e.segundos.isClosed) _e.segundos.add(null);
  }

  Future<T> _acao<T>(T Function() f) async {
    _processar();
    final r = f();
    _assinatura = _d.assinatura();
    _e.notificar();
    return r;
  }

  Stream<T> _viva<T>(T Function() calc) =>
      _StreamViva<T>(() {
        _processar();
        return calc();
      }, _e.mudancas.stream);

  /// Ação nº 1 de cada época da fila: carrega o cadastro do condomínio.
  Future<void> inicializar(DefinicaoCondominio d) => _acao(() {
        if (_e.inicializado) {
          throw const AppErro('JA_INICIALIZADO',
              'Este condomínio já foi inicializado nesta fila.');
        }
        popularDeDefinicao(_e, d);
      });

  /// Depois de carregar uma foto ou o cache, recalcula as telas.
  void estadoRestaurado() {
    _assinatura = _d.assinatura();
    _e.notificar();
  }

  // ---------------------------------------------------------------- Leitura

  @override
  Stream<DateTime> agora() => _StreamViva<DateTime>(() => _e.agora, _e.segundos.stream);

  @override
  DateTime get agoraAtual => _e.agora;

  @override
  Stream<List<Maquina>> maquinas() => _viva(() => List.unmodifiable(_d.maquinas()));

  @override
  Stream<InfoCondominio> condominio() => _viva(() => _e.info);

  @override
  Stream<List<PedidoAcesso>> pedidosAcesso() =>
      _viva(() => List.unmodifiable(_e.pedidos));

  @override
  Stream<List<Reserva>> reservasDoApto(String aptoId) => _viva(() =>
      List.unmodifiable(_e.reservas.values
          .where((r) => r.aptoId == aptoId)
          .sortedBy<DateTime>((r) => r.inicio)
          .reversed));

  @override
  Stream<List<Reserva>> reservasDoDia(DateTime dia) => _viva(() {
        final d0 = inicioDoDia(dia);
        final d1 = d0.add(const Duration(days: 1));
        return List.unmodifiable(_e.reservas.values
            .where((r) => r.inicio.isBefore(d1) && r.fim.isAfter(d0))
            .sortedBy<DateTime>((r) => r.inicio));
      });

  @override
  Stream<List<SlotGrade>> grade(DateTime dia, TipoMaquina tipo) =>
      _viva(() => List.unmodifiable(_d.grade(dia, tipo)));

  @override
  Stream<List<Ocorrencia>> ocorrencias({String? relatorApto}) =>
      _viva(() => List.unmodifiable(_e.ocorrencias
          .where((o) => relatorApto == null || o.relatorApto == relatorApto)
          .sortedBy<DateTime>((o) => o.criadaEm)
          .reversed));

  @override
  Stream<List<RoupaRetirada>> roupasRetiradas() =>
      _viva(() => List.unmodifiable(_e.roupas
          .where((r) => !r.recolhida)
          .sortedBy<DateTime>((r) => r.desde)
          .reversed));

  @override
  Stream<List<Noticia>> noticias() =>
      _viva(() => List.unmodifiable(_admin.noticiasOrdenadas()));

  @override
  Future<List<Tutorial>> tutoriais() async => List.unmodifiable(_e.tutoriais);

  @override
  Stream<List<Sugestao>> sugestoes() => _viva(() {
        final lista = _e.sugestoes
            .map((s) => s.copyWith(votantes: {...?_e.votos[s.id]}))
            .toList()
          ..sort((a, b) => b.votos.compareTo(a.votos));
        return List<Sugestao>.unmodifiable(lista);
      });

  @override
  Stream<List<Aviso>> avisos(String aptoId) => _viva(() => List.unmodifiable(
      _e.avisos
          .where((a) => a.aptoId == aptoId)
          .sortedBy<DateTime>((a) => a.criadoEm)
          .reversed));

  @override
  Stream<Aviso> novosAvisos() => _e.novosAvisos.stream;

  @override
  Stream<List<Apartamento>> apartamentos() =>
      _viva(() => List.unmodifiable(_e.apartamentos));

  @override
  Stream<List<Morador>> moradores() => _viva(() => List.unmodifiable(_e.moradores));

  @override
  Stream<Fechamento?> fechamentoAtivo() => _viva(() {
        final agora = _e.agora;
        return _e.fechamentos.firstWhereOrNull((f) =>
            f.ativo &&
            !f.inicio.isAfter(agora) &&
            (f.fim == null || f.fim!.isAfter(agora)));
      });

  @override
  Stream<List<Fechamento>> fechamentosProgramados() =>
      _viva(() => List.unmodifiable(_admin.fechamentosProgramados()));

  @override
  Stream<List<Ocorrencia>> avisosConduta(String aptoId) =>
      _viva(() => List.unmodifiable(_e.ocorrencias
          .where((o) => o.avisoCondutaEnviado && o.aptoProvavel == aptoId)
          .sortedBy<DateTime>((o) => o.criadaEm)
          .reversed));

  /// Sem servidor: sempre em dia.
  @override
  Stream<EstadoConexao> conexao() => Stream.value(EstadoConexao.online);

  /// De onde vem o que a plataforma publica para todos (na demonstração, a
  /// plataforma em memória).
  Stream<ConfigPlataforma> Function()? fonteGeral;

  @override
  Stream<ConfigPlataforma> geralPlataforma() =>
      fonteGeral?.call() ?? Stream.value(const ConfigPlataforma());

  @override
  Stream<ConfigRegras> config() => _viva(() => _e.config);

  @override
  Future<Estatisticas> estatisticas() async {
    _processar();
    return _d.estatisticas();
  }

  @override
  Future<InfoRoupaMaquina> infoRoupaMaquina(String maquinaId) async {
    _processar();
    return _d.infoRoupa(maquinaId);
  }

  @override
  Future<List<Maquina>> alternativas({
    required TipoMaquina tipo,
    required DateTime inicio,
    DateTime? fim,
    String? excetoMaquinaId,
    String? excetoReservaId,
  }) async {
    _processar();
    return _d.alternativas(tipo, inicio,
        fim: fim,
        excetoMaquinaId: excetoMaquinaId,
        excetoReserva: excetoReservaId);
  }

  // ------------------------------------------------------------ Entrar

  /// Procura o apartamento na lista do condomínio ("302", "A-101", "a 101"
  /// valem o mesmo). Devolve o id interno.
  String _validarApto(String entrada) =>
      (_e.aptoPorRotulo(entrada) ?? (throw EstadoDemo.aptoInexistente)).id;

  @override
  Future<Morador> entrar(String apto, String nome) async {
    _processar();
    final id = _validarApto(apto);
    final agora = _e.agora;
    final bloqueio = _e.bloqueioLogin[id];
    if (bloqueio != null && bloqueio.isAfter(agora)) {
      throw const AppErro('MUITAS_TENTATIVAS',
          'Muitas tentativas. Tente de novo em 15 minutos.');
    }
    final alvo = normalizarTexto(nome);
    // A tela pede o primeiro nome, mas o síndico pode ter cadastrado "Ana
    // Lúcia" (ou a pessoa digitar o sobrenome): vale se o primeiro nome bate
    // e um dos dois está contido no outro.
    final parecidos = alvo.isEmpty
        ? const <Morador>[]
        : _e.moradores.where((m) {
            if (m.aptoId != id || !m.ativo) return false;
            final a = alvo.split(' '), b = normalizarTexto(m.nome).split(' ');
            return a.first == b.first &&
                (a.every(b.contains) || b.every(a.contains));
          }).toList();
    final achado =
        parecidos.firstWhereOrNull((m) => normalizarTexto(m.nome) == alvo) ??
            (parecidos.length == 1 ? parecidos.single : null);
    if (achado == null && parecidos.length > 1) {
      throw const AppErro('NOME_REPETIDO',
          'Há mais de uma pessoa com esse nome no apartamento. Digite também o sobrenome, como o síndico cadastrou.');
    }
    if (achado == null) {
      final lista = (_e.tentativasLogin[id] ?? [])
          .where((t) => agora.difference(t) < const Duration(minutes: 15))
          .toList()
        ..add(agora);
      _e.tentativasLogin[id] = lista;
      if (lista.length >= 10) {
        _e.bloqueioLogin[id] = agora.add(const Duration(minutes: 15));
        _e.tentativasLogin.remove(id);
      }
      throw const AppErro(
          'LOGIN_INVALIDO', 'Não encontramos esse nome nesse apartamento.');
    }
    _e.tentativasLogin.remove(id);
    return achado;
  }

  @override
  Future<void> pedirAcesso(String apto, String nome, String? obs) =>
      _acao(() => _moradores.pedir(apto, nome, obs));

  // ------------------------------------------------------------- Moradores

  @override
  Future<Morador> cadastrarMorador(String apto, String nome) =>
      _acao(() => _moradores.cadastrar(apto, nome));

  @override
  Future<void> editarMorador(String id, String nome) =>
      _acao(() => _moradores.editar(id, nome));

  @override
  Future<void> removerMorador(String id) =>
      _acao(() => _moradores.remover(id));

  @override
  Future<void> aprovarPedido(String pedidoId) =>
      _acao(() => _moradores.aprovar(pedidoId));

  @override
  Future<void> recusarPedido(String pedidoId) =>
      _acao(() => _moradores.recusar(pedidoId));

  @override
  Future<ResultadoImportacao> importarMoradores(String texto) =>
      _acao(() => _moradores.importar(texto));

  // ------------------------------------------------------ Ações: morador

  @override
  Future<Reserva> reservar({
    required Morador quem,
    required DateTime inicio,
    required TipoMaquina tipo,
    String? maquinaId,
    OrigemAcao origem = OrigemAcao.app,
    int? duracaoMin,
    String? programa,
  }) =>
      _acao(() => _reservas.reservar(
          quem: quem,
          inicio: inicio,
          tipo: tipo,
          maquinaId: maquinaId,
          origem: origem,
          duracaoMin: duracaoMin,
          programa: programa));

  @override
  Future<(Reserva lavagem, Reserva secagem)> reservarCombo({
    required Morador quem,
    required DateTime inicioLavagem,
    String? lavadoraId,
    String? secadoraId,
    OrigemAcao origem = OrigemAcao.app,
    int? duracaoLavagemMin,
    String? programaLavagem,
    int? duracaoSecagemMin,
    String? programaSecagem,
  }) =>
      _acao(() => _reservas.reservarCombo(
          quem: quem,
          inicioLavagem: inicioLavagem,
          lavadoraId: lavadoraId,
          secadoraId: secadoraId,
          origem: origem,
          duracaoLavagemMin: duracaoLavagemMin,
          programaLavagem: programaLavagem,
          duracaoSecagemMin: duracaoSecagemMin,
          programaSecagem: programaSecagem));

  @override
  Future<int> secadorasLivresApos(DateTime inicioLavagem) async {
    _processar();
    return _reservas.secadorasLivresApos(inicioLavagem);
  }

  @override
  Future<Reserva> usarAgora({
    required Morador quem,
    required String maquinaId,
    required int duracaoMin,
    String? programa,
    OrigemAcao origem = OrigemAcao.app,
  }) =>
      _acao(() => _reservas.usarAgora(
          quem: quem,
          maquinaId: maquinaId,
          duracaoMin: duracaoMin,
          programa: programa,
          origem: origem));

  @override
  Future<String?> maquinaParaAntecipar(String reservaId) async {
    _processar();
    return _reservas.maquinaParaAntecipar(reservaId);
  }

  @override
  Future<void> confirmarUso({
    required String reservaId,
    required Morador quem,
    required int duracaoMin,
    String? programa,
    OrigemAcao origem = OrigemAcao.app,
    String? maquinaId,
  }) =>
      _acao(() => _reservas.confirmarUso(
          reservaId: reservaId,
          quem: quem,
          duracaoMin: duracaoMin,
          programa: programa,
          origem: origem,
          maquinaId: maquinaId));

  @override
  Future<void> ajustarCronometro(String reservaId, int deltaMin) =>
      _acao(() => _reservas.ajustarCronometro(reservaId, deltaMin));

  @override
  Future<void> finalizar(String reservaId, Morador quem) =>
      _acao(() => _reservas.finalizar(reservaId, quem));

  @override
  Future<void> cancelar(String reservaId, Morador quem) =>
      _acao(() => _reservas.cancelar(reservaId, quem));

  @override
  Future<Reserva> trocarMaquina({
    required String reservaId,
    required String novaMaquinaId,
    required Morador quem,
  }) =>
      _acao(() => _reservas.trocarMaquina(
          reservaId: reservaId, novaMaquinaId: novaMaquinaId, quem: quem));

  @override
  Future<Reserva> maquinaOcupada({
    required String reservaId,
    required Morador quem,
    required String destinoMaquinaId,
  }) =>
      _acao(() => _problemas.maquinaOcupada(
          reservaId: reservaId, quem: quem, destinoMaquinaId: destinoMaquinaId));

  @override
  Future<void> relatarProblemaMaquina({
    required Morador? quem,
    required String maquinaId,
    required String categoria,
    required bool impedeUso,
    String? descricao,
    OrigemAcao origem = OrigemAcao.app,
  }) =>
      _acao(() => _problemas.relatarProblemaMaquina(
          quem: quem,
          maquinaId: maquinaId,
          categoria: categoria,
          impedeUso: impedeUso,
          descricao: descricao,
          origem: origem));

  @override
  Future<void> relatarProblemaLavanderia({
    required Morador quem,
    required String categoria,
    required bool urgente,
    String? descricao,
  }) =>
      _acao(() => _problemas.relatarProblemaLavanderia(
          quem: quem,
          categoria: categoria,
          urgente: urgente,
          descricao: descricao));

  @override
  Future<RoupaRetirada?> roupaNaMaquina({
    required Morador quem,
    required String maquinaId,
    required bool retirei,
    LocalRoupa? local,
    String? localTexto,
    bool forcarAntecipada = false,
  }) =>
      _acao(() => _problemas.roupaNaMaquina(
          quem: quem,
          maquinaId: maquinaId,
          retirei: retirei,
          local: local,
          localTexto: localTexto,
          forcarAntecipada: forcarAntecipada));

  @override
  Future<void> minhaRoupaFoiRetirada({
    required Morador quem,
    required String maquinaId,
    required LocalRoupa ondeEncontrou,
    String? comentario,
  }) =>
      _acao(() => _problemas.minhaRoupaFoiRetirada(
          quem: quem,
          maquinaId: maquinaId,
          ondeEncontrou: ondeEncontrou,
          comentario: comentario));

  @override
  Future<void> roupaRecolhida(String roupaId, Morador quem) =>
      _acao(() => _problemas.roupaRecolhida(roupaId, quem));

  @override
  Future<void> marcarAvisoLido(String avisoId) =>
      _acao(() => _admin.marcarAvisoLido(avisoId));

  @override
  Future<void> marcarAvisosLidos(Iterable<String> avisoIds) =>
      _acao(() => _admin.marcarAvisosLidos(avisoIds));

  @override
  Future<void> marcarNoticiaLida(String id, Morador quem) =>
      _acao(() => _admin.marcarNoticiaLida(id, quem.id));

  /// Ação antiga da fila, de quando ela não dizia quem leu.
  Future<void> marcarNoticiaLidaAnonima(String id) =>
      _acao(() => _admin.marcarNoticiaLida(id, null));

  @override
  Future<void> criarSugestao({
    required Morador quem,
    required String titulo,
    required String descricao,
    required String categoria,
  }) =>
      _acao(() => _admin.criarSugestao(
          quem: quem, titulo: titulo, descricao: descricao, categoria: categoria));

  @override
  Future<void> votarSugestao(String id, Morador quem) =>
      _acao(() => _admin.votarSugestao(id, quem));

  @override
  Future<void> responderAvisoConduta(String ocorrenciaId, String texto,
          {Morador? quem}) =>
      _acao(() =>
          _admin.responderAvisoConduta(ocorrenciaId, texto, quem: quem));

  // ------------------------------------------------------ Ações: síndico

  @override
  Future<void> bloquearMaquina(String maquinaId, String motivo) =>
      _acao(() => _admin.bloquearMaquina(maquinaId, motivo));

  @override
  Future<void> liberarMaquina(String maquinaId) =>
      _acao(() => _admin.liberarMaquina(maquinaId));

  @override
  Future<void> colocarManutencao(
          String maquinaId, String motivo, DateTime? previsao) =>
      _acao(() => _admin.colocarManutencao(maquinaId, motivo, previsao));

  @override
  Future<void> voltarCirculacao(String maquinaId) =>
      _acao(() => _admin.voltarCirculacao(maquinaId));

  @override
  Future<int> impactoMaquina(String maquinaId, DateTime? ate) async {
    _processar();
    return _problemas.reservasAfetadas(maquinaId, ate).length;
  }

  @override
  Future<Maquina> adicionarMaquina({
    required String nome,
    required TipoMaquina tipo,
    String? nomeCurto,
    int? cicloMin,
  }) =>
      _acao(() => _admin.adicionarMaquina(
          nome: nome, tipo: tipo, nomeCurto: nomeCurto, cicloMin: cicloMin));

  @override
  Future<void> renomearMaquina(String maquinaId, String nome,
          {String? nomeCurto}) =>
      _acao(() =>
          _admin.renomearMaquina(maquinaId, nome, nomeCurto: nomeCurto));

  @override
  Future<int> desativarMaquina(String maquinaId) =>
      _acao(() => _admin.desativarMaquina(maquinaId));

  @override
  Future<void> reativarMaquina(String maquinaId) =>
      _acao(() => _admin.reativarMaquina(maquinaId));

  @override
  Future<void> darBaixaRoupa(String roupaId) =>
      _acao(() => _problemas.darBaixaRoupa(roupaId));

  @override
  Future<void> responderSugestao(String id, StatusSugestao status,
          {String? resposta}) =>
      _acao(() => _admin.responderSugestao(id, status, resposta: resposta));

  @override
  Future<void> atualizarOcorrencia(String id, StatusOcorrencia status,
          {String? resposta}) =>
      _acao(() => _admin.atualizarOcorrencia(id, status, resposta: resposta));

  @override
  Future<void> enviarAvisoConduta(String ocorrenciaId) =>
      _acao(() => _admin.enviarAvisoConduta(ocorrenciaId));

  @override
  Future<void> definirAptoAtivo(String aptoId, bool ativo) =>
      _acao(() => _admin.definirAptoAtivo(aptoId, ativo));

  @override
  Future<void> publicarNoticia({
    required String titulo,
    required String corpo,
    required PrioridadeNoticia prioridade,
    bool fixada = false,
  }) =>
      _acao(() => _admin.publicarNoticia(
          titulo: titulo, corpo: corpo, prioridade: prioridade, fixada: fixada));

  @override
  Future<void> editarNoticia({
    required String id,
    required String titulo,
    required String corpo,
    required PrioridadeNoticia prioridade,
    required bool fixada,
    bool avisarDeNovo = false,
  }) =>
      _acao(() => _admin.editarNoticia(
          id: id,
          titulo: titulo,
          corpo: corpo,
          prioridade: prioridade,
          fixada: fixada,
          avisarDeNovo: avisarDeNovo));

  @override
  Future<void> fixarNoticia(String id, bool fixada) =>
      _acao(() => _admin.fixarNoticia(id, fixada));

  @override
  Future<void> apagarNoticia(String id) => _acao(() => _admin.apagarNoticia(id));

  @override
  Future<void> atualizarConfig(ConfigRegras config) =>
      _acao(() => _admin.atualizarConfig(config));

  @override
  Future<int> fecharLavanderia(String motivo, {DateTime? ate}) =>
      _acao(() => _admin.fecharLavanderia(motivo, ate: ate));

  @override
  Future<void> reabrirLavanderia() => _acao(_admin.reabrirLavanderia);

  @override
  Future<int> programarFechamento({
    required String motivo,
    required DateTime inicio,
    required DateTime fim,
  }) =>
      _acao(() =>
          _admin.programarFechamento(motivo: motivo, inicio: inicio, fim: fim));

  @override
  Future<void> cancelarFechamento(String fechamentoId) =>
      _acao(() => _admin.cancelarFechamento(fechamentoId));

  @override
  Future<void> atualizarConfigPlataforma(ConfigRegras config) =>
      _acao(() => _admin.atualizarConfig(config, plataforma: true));

  @override
  Future<void> atualizarDadosPlataforma(String nome, String nomeCurto) =>
      _acao(() => _admin.atualizarDados(nome, nomeCurto));

  @override
  Future<void> atualizarTravas(TravasRegras travas) =>
      _acao(() => _admin.atualizarTravas(travas));

  @override
  Future<int> suspender(String mensagem) =>
      _acao(() => _admin.suspender(mensagem));

  @override
  Future<void> reativar() => _acao(_admin.reativar);

  @override
  Future<void> cancelarReservaAdmin(String reservaId, String motivo) =>
      _acao(() => _admin.cancelarReservaAdmin(reservaId, motivo));

  @override
  Future<int> impactoFechamento(DateTime? ate, {DateTime? de}) async {
    _processar();
    return _admin.impactoFechamento(ate, de: de);
  }
}
