import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../../domain/app_erro.dart';
import '../../domain/lavanderon_repository.dart';
import '../../domain/models/models.dart';
import '../demo/demo_lavanderon_repository.dart';
import '../demo/relogio_demo.dart';

/// Relógio real. Enquanto o histórico é reprocessado, fica "preso" no
/// instante de cada ação. A rotina por minuto anda com 30 s de atraso para
/// que ações de outros aparelhos cheguem antes do minuto ser processado.
class RelogioNuvem extends RelogioDemo {
  RelogioNuvem(DateTime ancora) : super(inicioSimulado: ancora);

  DateTime? fixo;

  @override
  DateTime agora() => fixo ?? DateTime.now();

  @override
  DateTime alvoTick() =>
      fixo ?? DateTime.now().subtract(const Duration(seconds: 30));

  @override
  void avancar(Duration d) {}

  @override
  void reiniciar() {}
}

/// Versão compartilhada entre aparelhos, que roda no plano GRATUITO do
/// Firebase (só Firestore + Hosting + login anônimo, sem Cloud Functions).
///
/// Como funciona: as regras de negócio são as mesmas da demonstração
/// (`DemoLavanderonRepository`). Cada ação (reservar, cancelar…) vira um
/// registro numerado em ordem no Firestore, gravado numa transação. Todos os
/// aparelhos reaplicam as mesmas ações na mesma ordem e chegam ao mesmo
/// estado. Se duas pessoas pedirem a mesma máquina ao mesmo tempo, a ação que
/// ficou em segundo lugar falha em todos os aparelhos, igualmente.
///
/// Firestore:
///   nuvem/vision                       {epoca, ancora, seq}
///   nuvem/vision/epocas/{epoca}/acoes  {seq, t, tipo, dados, cliente}
///
/// Limitação conhecida: a validação roda no aparelho, então quem tiver acesso
/// técnico poderia gravar ações à mão. Serve para piloto/demonstração; para
/// produção, a mesma lógica vai para Cloud Functions (plano Blaze).
class NuvemLavanderonRepository implements LavanderonRepository {
  NuvemLavanderonRepository._(this._db, this._epoca, DateTime ancora)
      : _relogio = RelogioNuvem(ancora) {
    _relogio.fixo = ancora;
    _m = DemoLavanderonRepository(relogio: _relogio)
      ..idsDeterministicos = true;
    _ultimoT = ancora;
  }

  static final _rand = Random.secure();
  static String _idAleatorio(int n) => List.generate(
      n, (_) => 'abcdefghijkmnpqrstuvwxyz23456789'[_rand.nextInt(32)]).join();

  /// Conecta, cria o estado inicial se for o primeiro acesso e baixa o
  /// histórico. Completa quando o estado local está em dia.
  static Future<NuvemLavanderonRepository> abrir(FirebaseFirestore db) async {
    final ref = db.collection('nuvem').doc('vision');
    final meta = await db.runTransaction((tx) async {
      final s = await tx.get(ref);
      if (s.exists) return s.data()!;
      final novo = <String, dynamic>{
        'epoca': _idAleatorio(10),
        'ancora': DateTime.now().millisecondsSinceEpoch,
        'seq': 0,
      };
      tx.set(ref, novo);
      return novo;
    });
    final repo = NuvemLavanderonRepository._(
      db,
      meta['epoca'] as String,
      DateTime.fromMillisecondsSinceEpoch(meta['ancora'] as int),
    );
    await repo._ligar();
    return repo;
  }

  final FirebaseFirestore _db;
  final String _epoca;
  final RelogioNuvem _relogio;
  late final DemoLavanderonRepository _m;
  final String _cliente = _idAleatorio(12);

  DocumentReference<Map<String, dynamic>> get _metaRef =>
      _db.collection('nuvem').doc('vision');
  CollectionReference<Map<String, dynamic>> get _acoesRef =>
      _metaRef.collection('epocas').doc(_epoca).collection('acoes');

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _subAcoes;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _subMeta;

  /// Ações recebidas e ainda não aplicadas (fora de ordem), por número.
  final Map<int, Map<String, dynamic>> _pendentes = {};
  int _aplicadas = 0;
  late DateTime _ultimoT;

  /// Resultado das MINHAS ações já aplicadas (sucesso ou AppErro).
  final Map<int, Future<Object?>> _saidas = {};
  final Map<int, Completer<Future<Object?>>> _esperando = {};

  String? _meuMoradorId;
  final _reiniciado = StreamController<void>.broadcast();

  /// Dispara quando alguém reinicia o piloto (o app deve recarregar).
  Stream<void> get reiniciado => _reiniciado.stream;

  Future<void> _ligar() async {
    final pronto = Completer<void>();
    _m.silenciarAvisos = true;
    _m.pausarNotificacoes = true;
    _subAcoes = _acoesRef.orderBy('seq').snapshots().listen((snap) {
      for (final ch in snap.docChanges) {
        if (ch.type == DocumentChangeType.removed) continue;
        final d = ch.doc.data();
        if (d == null) continue;
        final seq = d['seq'] as int;
        if (seq > _aplicadas) _pendentes[seq] = d;
      }
      _aplicarPendentes();
      if (!pronto.isCompleted && !snap.metadata.isFromCache) {
        _relogio.fixo = null;
        _m.silenciarAvisos = false;
        _m.pausarNotificacoes = false;
        _m.notificarTudo();
        pronto.complete();
      }
    }, onError: (Object e, StackTrace s) {
      if (!pronto.isCompleted) pronto.completeError(e, s);
    });
    _subMeta = _metaRef.snapshots().listen((s) {
      final ep = s.data()?['epoca'];
      if (ep != null && ep != _epoca) _reiniciado.add(null);
    });
    await pronto.future;
  }

  void _aplicarPendentes() {
    var algum = false;
    final vivo = !_m.pausarNotificacoesAtivo;
    if (vivo) _m.pausarNotificacoes = true;
    while (_pendentes.containsKey(_aplicadas + 1)) {
      final seq = _aplicadas + 1;
      final d = _pendentes.remove(seq)!;
      _aplicadas = seq;
      algum = true;
      final ts = d['t'];
      var t = ts is Timestamp ? ts.toDate() : _ultimoT;
      if (t.isBefore(_ultimoT)) t = _ultimoT;
      _ultimoT = t;

      final fixoAntes = _relogio.fixo;
      _relogio.fixo = t;
      _m.escopoAcao = 'q$seq';
      Future<Object?> saida;
      try {
        saida = _aplicar(d['tipo'] as String,
            Map<String, dynamic>.from(d['dados'] as Map? ?? const {}));
      } catch (e, s) {
        saida = Future.error(e, s);
      } finally {
        _m.escopoAcao = null;
        _relogio.fixo = fixoAntes;
      }
      // Evita "erro não tratado" das ações dos outros.
      saida.then<void>((_) {}, onError: (_) {});
      if (d['cliente'] == _cliente) {
        final c = _esperando.remove(seq);
        if (c != null) {
          c.complete(saida);
        } else {
          _saidas[seq] = saida;
        }
      }
    }
    _m.moradorAtualId = _meuMoradorId;
    if (vivo) {
      _m.pausarNotificacoes = false;
      if (algum) _m.notificarTudo();
    }
  }

  /// Grava a ação na fila global e espera ela ser aplicada aqui.
  Future<T> _enviar<T>(String tipo, Map<String, dynamic> dados) async {
    final int seq;
    try {
      seq = await _db.runTransaction((tx) async {
        final s = await tx.get(_metaRef);
        final m = s.data();
        if (m == null || m['epoca'] != _epoca) {
          throw const AppErro('REINICIADO',
              'O sistema foi reiniciado. Recarregue a página.');
        }
        final n = (m['seq'] as int) + 1;
        tx.update(_metaRef, {'seq': n});
        tx.set(_acoesRef.doc(n.toString().padLeft(9, '0')), {
          'seq': n,
          't': FieldValue.serverTimestamp(),
          'tipo': tipo,
          'dados': dados,
          'cliente': _cliente,
        });
        return n;
      });
    } on AppErro {
      rethrow;
    } on FirebaseException catch (e) {
      throw AppErro('SEM_CONEXAO',
          'Não foi possível falar com o servidor (${e.code}). Verifique a internet e tente de novo.');
    }
    final pronta = _saidas.remove(seq);
    final saida = pronta ??
        await _esperando.putIfAbsent(seq, Completer<Future<Object?>>.new).future;
    return (await saida) as T;
  }

  Morador _morador(Object? id) {
    final m = id is String ? _m.moradorPorId(id) : null;
    if (m == null) {
      throw const AppErro('NAO_ENCONTRADO', 'Morador não encontrado.');
    }
    return m;
  }

  static DateTime? _data(Object? ms) =>
      ms is int ? DateTime.fromMillisecondsSinceEpoch(ms) : null;
  static int? _ms(DateTime? d) => d?.millisecondsSinceEpoch;

  /// Reaplica uma ação gravada. Deve ser 100% determinística.
  Future<Object?> _aplicar(String tipo, Map<String, dynamic> d) {
    final m = _m;
    return switch (tipo) {
      'pedirAcesso' => m.pedirAcesso(d['apto'], d['nome'], d['obs']),
      'reservar' => m.reservar(
          quem: _morador(d['quem']),
          inicio: _data(d['inicio'])!,
          tipo: TipoMaquina.values.byName(d['tipo']),
          maquinaId: d['maquinaId'],
          origem: OrigemAcao.values.byName(d['origem']),
          duracaoMin: d['duracaoMin'],
          programa: d['programa']),
      'reservarCombo' => m.reservarCombo(
          quem: _morador(d['quem']),
          inicioLavagem: _data(d['inicioLavagem'])!,
          lavadoraId: d['lavadoraId'],
          secadoraId: d['secadoraId'],
          origem: OrigemAcao.values.byName(d['origem']),
          duracaoLavagemMin: d['duracaoLavagemMin'],
          programaLavagem: d['programaLavagem'],
          duracaoSecagemMin: d['duracaoSecagemMin'],
          programaSecagem: d['programaSecagem']),
      'usarAgora' => m.usarAgora(
          quem: _morador(d['quem']),
          maquinaId: d['maquinaId'],
          duracaoMin: d['duracaoMin'],
          programa: d['programa'],
          origem: OrigemAcao.values.byName(d['origem'])),
      'confirmarUso' => m.confirmarUso(
          reservaId: d['reservaId'],
          quem: _morador(d['quem']),
          duracaoMin: d['duracaoMin'],
          programa: d['programa'],
          origem: OrigemAcao.values.byName(d['origem']),
          maquinaId: d['maquinaId']),
      'ajustarCronometro' =>
        m.ajustarCronometro(d['reservaId'], d['deltaMin']),
      'finalizar' => m.finalizar(d['reservaId'], _morador(d['quem'])),
      'cancelar' => m.cancelar(d['reservaId'], _morador(d['quem'])),
      'trocarMaquina' => m.trocarMaquina(
          reservaId: d['reservaId'],
          novaMaquinaId: d['novaMaquinaId'],
          quem: _morador(d['quem'])),
      'maquinaOcupada' => m.maquinaOcupada(
          reservaId: d['reservaId'],
          quem: _morador(d['quem']),
          destinoMaquinaId: d['destinoMaquinaId']),
      'relatarProblemaMaquina' => m.relatarProblemaMaquina(
          quem: d['quem'] == null ? null : _morador(d['quem']),
          maquinaId: d['maquinaId'],
          categoria: d['categoria'],
          impedeUso: d['impedeUso'],
          descricao: d['descricao'],
          origem: OrigemAcao.values.byName(d['origem'])),
      'relatarProblemaLavanderia' => m.relatarProblemaLavanderia(
          quem: _morador(d['quem']),
          categoria: d['categoria'],
          urgente: d['urgente'],
          descricao: d['descricao']),
      'roupaNaMaquina' => m.roupaNaMaquina(
          quem: _morador(d['quem']),
          maquinaId: d['maquinaId'],
          retirei: d['retirei'],
          local: d['local'] == null ? null : LocalRoupa.values.byName(d['local']),
          localTexto: d['localTexto'],
          forcarAntecipada: d['forcarAntecipada']),
      'minhaRoupaFoiRetirada' => m.minhaRoupaFoiRetirada(
          quem: _morador(d['quem']),
          maquinaId: d['maquinaId'],
          ondeEncontrou: LocalRoupa.values.byName(d['ondeEncontrou']),
          comentario: d['comentario']),
      'roupaRecolhida' => m.roupaRecolhida(d['roupaId'], _morador(d['quem'])),
      'marcarAvisoLido' => m.marcarAvisoLido(d['id']),
      'marcarNoticiaLida' => m.marcarNoticiaLida(d['id']),
      'criarSugestao' => m.criarSugestao(
          quem: _morador(d['quem']),
          titulo: d['titulo'],
          descricao: d['descricao'],
          categoria: d['categoria']),
      'votarSugestao' => m.votarSugestao(d['id'], _morador(d['quem'])),
      'responderAvisoConduta' =>
        m.responderAvisoConduta(d['id'], d['texto']),
      'bloquearMaquina' => m.bloquearMaquina(d['maquinaId'], d['motivo']),
      'liberarMaquina' => m.liberarMaquina(d['maquinaId']),
      'colocarManutencao' => m.colocarManutencao(
          d['maquinaId'], d['motivo'], _data(d['previsao'])),
      'voltarCirculacao' => m.voltarCirculacao(d['maquinaId']),
      'atualizarOcorrencia' => m.atualizarOcorrencia(
          d['id'], StatusOcorrencia.values.byName(d['status']),
          resposta: d['resposta']),
      'enviarAvisoConduta' => m.enviarAvisoConduta(d['id']),
      'definirAptoAtivo' => m.definirAptoAtivo(d['aptoId'], d['ativo']),
      'publicarNoticia' => m.publicarNoticia(
          titulo: d['titulo'],
          corpo: d['corpo'],
          prioridade: PrioridadeNoticia.values.byName(d['prioridade']),
          fixada: d['fixada']),
      'editarNoticia' => m.editarNoticia(
          id: d['id'],
          titulo: d['titulo'],
          corpo: d['corpo'],
          prioridade: PrioridadeNoticia.values.byName(d['prioridade']),
          fixada: d['fixada'],
          avisarDeNovo: d['avisarDeNovo'] ?? false),
      'fixarNoticia' => m.fixarNoticia(d['id'], d['fixada']),
      'apagarNoticia' => m.apagarNoticia(d['id']),
      'atualizarConfig' => m.atualizarConfig(
          ConfigRegras.fromMap(Map<String, dynamic>.from(d['config'] as Map))),
      'fecharLavanderia' =>
        m.fecharLavanderia(d['motivo'], ate: _data(d['ate'])),
      'reabrirLavanderia' => m.reabrirLavanderia(),
      'cancelarReservaAdmin' =>
        m.cancelarReservaAdmin(d['reservaId'], d['motivo']),
      _ => Future.error(const AppErro('ACAO_DESCONHECIDA',
          'Esta versão do app está desatualizada. Recarregue a página.')),
    };
  }

  /// Começa o piloto do zero para todos (novos dados de exemplo).
  Future<void> reiniciarParaTodos() async {
    await _db.runTransaction((tx) async {
      await tx.get(_metaRef);
      tx.set(_metaRef, {
        'epoca': _idAleatorio(10),
        'ancora': DateTime.now().millisecondsSinceEpoch,
        'seq': 0,
      });
    });
  }

  void dispose() {
    _subAcoes?.cancel();
    _subMeta?.cancel();
    _reiniciado.close();
    _m.dispose();
  }

  // ----------------------------------------------------------- Leitura

  @override
  Stream<DateTime> agora() => _m.agora();
  @override
  DateTime get agoraAtual => _m.agoraAtual;
  @override
  Stream<List<Maquina>> maquinas() => _m.maquinas();
  @override
  Stream<List<Reserva>> reservasDoApto(String aptoId) =>
      _m.reservasDoApto(aptoId);
  @override
  Stream<List<Reserva>> reservasDoDia(DateTime dia) => _m.reservasDoDia(dia);
  @override
  Stream<List<SlotGrade>> grade(DateTime dia, TipoMaquina tipo) =>
      _m.grade(dia, tipo);
  @override
  Stream<List<Ocorrencia>> ocorrencias({String? relatorApto}) =>
      _m.ocorrencias(relatorApto: relatorApto);
  @override
  Stream<List<RoupaRetirada>> roupasRetiradas() => _m.roupasRetiradas();
  @override
  Stream<List<Noticia>> noticias() => _m.noticias();
  @override
  Future<List<Tutorial>> tutoriais() => _m.tutoriais();
  @override
  Stream<List<Sugestao>> sugestoes() => _m.sugestoes();
  @override
  Stream<List<Aviso>> avisos(String aptoId) => _m.avisos(aptoId);
  @override
  Stream<Aviso> novosAvisos() => _m.novosAvisos();
  @override
  Stream<List<Apartamento>> apartamentos() => _m.apartamentos();
  @override
  Stream<List<Morador>> moradores() => _m.moradores();
  @override
  Stream<Fechamento?> fechamentoAtivo() => _m.fechamentoAtivo();
  @override
  Stream<ConfigRegras> config() => _m.config();
  @override
  Future<Estatisticas> estatisticas() => _m.estatisticas();
  @override
  Future<InfoRoupaMaquina> infoRoupaMaquina(String maquinaId) =>
      _m.infoRoupaMaquina(maquinaId);
  @override
  Future<List<Maquina>> alternativas({
    required TipoMaquina tipo,
    required DateTime inicio,
    String? excetoMaquinaId,
  }) =>
      _m.alternativas(
          tipo: tipo, inicio: inicio, excetoMaquinaId: excetoMaquinaId);
  @override
  Future<int> secadorasLivresApos(DateTime inicioLavagem) =>
      _m.secadorasLivresApos(inicioLavagem);
  @override
  Future<String?> maquinaParaAntecipar(String reservaId) =>
      _m.maquinaParaAntecipar(reservaId);
  @override
  Future<int> impactoFechamento(DateTime? ate) => _m.impactoFechamento(ate);

  // ------------------------------------------------------ Ações: morador

  /// Só confere o cadastro (não grava nada na nuvem).
  @override
  Future<Morador> entrar(String apto, String nome) async {
    final m = await _m.entrar(apto, nome);
    _meuMoradorId = m.id;
    return m;
  }

  @override
  Future<void> pedirAcesso(String apto, String nome, String? obs) =>
      _enviar('pedirAcesso', {'apto': apto, 'nome': nome, 'obs': obs});

  @override
  Future<Reserva> reservar({
    required Morador quem,
    required DateTime inicio,
    required TipoMaquina tipo,
    String? maquinaId,
    OrigemAcao origem = OrigemAcao.app,
    int? duracaoMin,
    String? programa,
  }) {
    _meuMoradorId = quem.id;
    return _enviar('reservar', {
      'quem': quem.id,
      'inicio': _ms(inicio),
      'tipo': tipo.name,
      'maquinaId': maquinaId,
      'origem': origem.name,
      'duracaoMin': duracaoMin,
      'programa': programa,
    });
  }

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
  }) {
    _meuMoradorId = quem.id;
    return _enviar('reservarCombo', {
      'quem': quem.id,
      'inicioLavagem': _ms(inicioLavagem),
      'lavadoraId': lavadoraId,
      'secadoraId': secadoraId,
      'origem': origem.name,
      'duracaoLavagemMin': duracaoLavagemMin,
      'programaLavagem': programaLavagem,
      'duracaoSecagemMin': duracaoSecagemMin,
      'programaSecagem': programaSecagem,
    });
  }

  @override
  Future<Reserva> usarAgora({
    required Morador quem,
    required String maquinaId,
    required int duracaoMin,
    String? programa,
    OrigemAcao origem = OrigemAcao.app,
  }) =>
      _enviar('usarAgora', {
        'quem': quem.id,
        'maquinaId': maquinaId,
        'duracaoMin': duracaoMin,
        'programa': programa,
        'origem': origem.name,
      });

  @override
  Future<void> confirmarUso({
    required String reservaId,
    required Morador quem,
    required int duracaoMin,
    String? programa,
    OrigemAcao origem = OrigemAcao.app,
    String? maquinaId,
  }) =>
      _enviar('confirmarUso', {
        'reservaId': reservaId,
        'quem': quem.id,
        'duracaoMin': duracaoMin,
        'programa': programa,
        'origem': origem.name,
        'maquinaId': maquinaId,
      });

  @override
  Future<void> ajustarCronometro(String reservaId, int deltaMin) => _enviar(
      'ajustarCronometro', {'reservaId': reservaId, 'deltaMin': deltaMin});

  @override
  Future<void> finalizar(String reservaId, Morador quem) =>
      _enviar('finalizar', {'reservaId': reservaId, 'quem': quem.id});

  @override
  Future<void> cancelar(String reservaId, Morador quem) =>
      _enviar('cancelar', {'reservaId': reservaId, 'quem': quem.id});

  @override
  Future<Reserva> trocarMaquina({
    required String reservaId,
    required String novaMaquinaId,
    required Morador quem,
  }) =>
      _enviar('trocarMaquina', {
        'reservaId': reservaId,
        'novaMaquinaId': novaMaquinaId,
        'quem': quem.id,
      });

  @override
  Future<Reserva> maquinaOcupada({
    required String reservaId,
    required Morador quem,
    required String destinoMaquinaId,
  }) =>
      _enviar('maquinaOcupada', {
        'reservaId': reservaId,
        'quem': quem.id,
        'destinoMaquinaId': destinoMaquinaId,
      });

  @override
  Future<void> relatarProblemaMaquina({
    required Morador? quem,
    required String maquinaId,
    required String categoria,
    required bool impedeUso,
    String? descricao,
    OrigemAcao origem = OrigemAcao.app,
  }) =>
      _enviar('relatarProblemaMaquina', {
        'quem': quem?.id,
        'maquinaId': maquinaId,
        'categoria': categoria,
        'impedeUso': impedeUso,
        'descricao': descricao,
        'origem': origem.name,
      });

  @override
  Future<void> relatarProblemaLavanderia({
    required Morador quem,
    required String categoria,
    required bool urgente,
    String? descricao,
  }) =>
      _enviar('relatarProblemaLavanderia', {
        'quem': quem.id,
        'categoria': categoria,
        'urgente': urgente,
        'descricao': descricao,
      });

  @override
  Future<RoupaRetirada?> roupaNaMaquina({
    required Morador quem,
    required String maquinaId,
    required bool retirei,
    LocalRoupa? local,
    String? localTexto,
    bool forcarAntecipada = false,
  }) =>
      _enviar('roupaNaMaquina', {
        'quem': quem.id,
        'maquinaId': maquinaId,
        'retirei': retirei,
        'local': local?.name,
        'localTexto': localTexto,
        'forcarAntecipada': forcarAntecipada,
      });

  @override
  Future<void> minhaRoupaFoiRetirada({
    required Morador quem,
    required String maquinaId,
    required LocalRoupa ondeEncontrou,
    String? comentario,
  }) =>
      _enviar('minhaRoupaFoiRetirada', {
        'quem': quem.id,
        'maquinaId': maquinaId,
        'ondeEncontrou': ondeEncontrou.name,
        'comentario': comentario,
      });

  @override
  Future<void> roupaRecolhida(String roupaId, Morador quem) =>
      _enviar('roupaRecolhida', {'roupaId': roupaId, 'quem': quem.id});

  @override
  Future<void> marcarAvisoLido(String avisoId) =>
      _enviar('marcarAvisoLido', {'id': avisoId});

  @override
  Future<void> marcarNoticiaLida(String id) =>
      _enviar('marcarNoticiaLida', {'id': id});

  @override
  Future<void> criarSugestao({
    required Morador quem,
    required String titulo,
    required String descricao,
    required String categoria,
  }) =>
      _enviar('criarSugestao', {
        'quem': quem.id,
        'titulo': titulo,
        'descricao': descricao,
        'categoria': categoria,
      });

  @override
  Future<void> votarSugestao(String id, Morador quem) {
    _meuMoradorId = quem.id;
    return _enviar('votarSugestao', {'id': id, 'quem': quem.id});
  }

  @override
  Future<void> responderAvisoConduta(String ocorrenciaId, String texto) =>
      _enviar('responderAvisoConduta', {'id': ocorrenciaId, 'texto': texto});

  // ------------------------------------------------------ Ações: síndico

  @override
  Future<void> bloquearMaquina(String maquinaId, String motivo) => _enviar(
      'bloquearMaquina', {'maquinaId': maquinaId, 'motivo': motivo});

  @override
  Future<void> liberarMaquina(String maquinaId) =>
      _enviar('liberarMaquina', {'maquinaId': maquinaId});

  @override
  Future<void> colocarManutencao(
          String maquinaId, String motivo, DateTime? previsao) =>
      _enviar('colocarManutencao', {
        'maquinaId': maquinaId,
        'motivo': motivo,
        'previsao': _ms(previsao),
      });

  @override
  Future<void> voltarCirculacao(String maquinaId) =>
      _enviar('voltarCirculacao', {'maquinaId': maquinaId});

  @override
  Future<void> atualizarOcorrencia(String id, StatusOcorrencia status,
          {String? resposta}) =>
      _enviar('atualizarOcorrencia',
          {'id': id, 'status': status.name, 'resposta': resposta});

  @override
  Future<void> enviarAvisoConduta(String ocorrenciaId) =>
      _enviar('enviarAvisoConduta', {'id': ocorrenciaId});

  @override
  Future<void> definirAptoAtivo(String aptoId, bool ativo) =>
      _enviar('definirAptoAtivo', {'aptoId': aptoId, 'ativo': ativo});

  @override
  Future<void> publicarNoticia({
    required String titulo,
    required String corpo,
    required PrioridadeNoticia prioridade,
    bool fixada = false,
  }) =>
      _enviar('publicarNoticia', {
        'titulo': titulo,
        'corpo': corpo,
        'prioridade': prioridade.name,
        'fixada': fixada,
      });

  @override
  Future<void> editarNoticia({
    required String id,
    required String titulo,
    required String corpo,
    required PrioridadeNoticia prioridade,
    required bool fixada,
    bool avisarDeNovo = false,
  }) =>
      _enviar('editarNoticia', {
        'id': id,
        'titulo': titulo,
        'corpo': corpo,
        'prioridade': prioridade.name,
        'fixada': fixada,
        'avisarDeNovo': avisarDeNovo,
      });

  @override
  Future<void> fixarNoticia(String id, bool fixada) =>
      _enviar('fixarNoticia', {'id': id, 'fixada': fixada});

  @override
  Future<void> apagarNoticia(String id) =>
      _enviar('apagarNoticia', {'id': id});

  @override
  Future<void> atualizarConfig(ConfigRegras config) =>
      _enviar('atualizarConfig', {'config': config.toMap()});

  @override
  Future<int> fecharLavanderia(String motivo, {DateTime? ate}) =>
      _enviar('fecharLavanderia', {'motivo': motivo, 'ate': _ms(ate)});

  @override
  Future<void> reabrirLavanderia() => _enviar('reabrirLavanderia', {});

  @override
  Future<void> cancelarReservaAdmin(String reservaId, String motivo) =>
      _enviar('cancelarReservaAdmin',
          {'reservaId': reservaId, 'motivo': motivo});

  // -------------------------------------------------------------- Demo

  /// Na versão real o relógio não é simulado.
  @override
  void avancarRelogio(Duration d) {}

  @override
  void restaurar() => reiniciarParaTodos();
}
