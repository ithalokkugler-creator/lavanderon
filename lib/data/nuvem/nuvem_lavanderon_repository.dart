import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../../core/armazenamento.dart';
import '../../domain/app_erro.dart';
import '../../domain/lavanderon_repository.dart';
import '../../domain/models/models.dart';
import '../demo/demo_lavanderon_repository.dart';
import '../demo/estado_demo.dart';
import '../demo/foto_estado.dart';
import '../demo/relogio_demo.dart';
import '../demo/seed_definicao.dart';

/// Relógio real na HORA DO CONDOMÍNIO. As datas do motor são "hora de
/// parede" do condomínio guardada em objetos UTC: 14:00 em Manaus vira
/// `DateTime.utc(…, 14, 0)`, em qualquer aparelho, de qualquer fuso. Assim
/// "hoje", "semana" e os horários da grade dão igual em todos (item 0.4).
///
/// Enquanto o histórico é reprocessado, o relógio fica "preso" no instante
/// de cada ação. A rotina por minuto anda com 30 s de atraso para que ações
/// de outros aparelhos cheguem antes do minuto ser processado.
class RelogioNuvem extends RelogioDemo {
  RelogioNuvem(DateTime ancora, {this.fusoMinutos = -180})
      : super(inicioSimulado: ancora);

  /// Diferença do condomínio para o UTC (-180 = Brasília).
  final int fusoMinutos;

  DateTime? fixo;

  /// Converte um instante real na hora de parede do condomínio.
  static DateTime parede(DateTime instante, int fusoMinutos) =>
      DateTime.fromMillisecondsSinceEpoch(
          instante.millisecondsSinceEpoch + fusoMinutos * 60000,
          isUtc: true);

  DateTime get _agoraParede => parede(DateTime.now(), fusoMinutos);

  @override
  DateTime agora() => fixo ?? _agoraParede;

  @override
  DateTime alvoTick() =>
      fixo ?? _agoraParede.subtract(const Duration(seconds: 30));

  @override
  void avancar(Duration d) {}

  @override
  void reiniciar() {}
}

/// Versão compartilhada entre aparelhos, que roda no plano GRATUITO do
/// Firebase (só Firestore + Hosting + login, sem Cloud Functions).
///
/// Como funciona: as regras de negócio são as mesmas da demonstração
/// (`DemoLavanderonRepository`). Cada ação (reservar, cancelar…) vira um
/// registro numerado em ordem no Firestore, gravado numa transação. Todos os
/// aparelhos reaplicam as mesmas ações na mesma ordem e chegam ao mesmo
/// estado. Se duas pessoas pedirem a mesma máquina ao mesmo tempo, a ação que
/// ficou em segundo lugar falha em todos os aparelhos, igualmente.
///
/// Firestore (um condomínio = uma fila):
///   nuvem/{condo}                                {epoca, ancora, seq, fusoMinutos}
///   nuvem/{condo}/epocas/{epoca}/acoes/{seq}     {seq, t, tipo, dados, cliente, autor}
///   nuvem/{condo}/epocas/{epoca}/fotos/{seq}     estado completo compactado
///
/// A ação nº 1 de cada época é `inicializar`, com a definição do condomínio.
///
/// Fila curta (item 0.8): o aparelho guarda o estado no navegador e, ao
/// abrir de novo, pede só as ações novas. Aparelho novo começa da última
/// foto. A equipe grava uma foto a cada [intervaloFoto] ações.
///
/// Limitação conhecida: a validação roda no aparelho, então quem tiver acesso
/// técnico poderia gravar ações de morador à mão. As regras do Firestore
/// conferem o vínculo com o condomínio e as permissões da equipe; conferir
/// cada regra de reserva no servidor é a Fase 2 (plano Blaze).
class NuvemLavanderonRepository implements LavanderonRepository {
  NuvemLavanderonRepository._(
    this._db,
    this.condoId,
    this._epoca,
    DateTime ancora,
    int fusoMinutos, {
    required String Function() autor,
    required this.podeGravarFoto,
  })  : _autor = autor, // ignore: prefer_initializing_formals
        _relogio = RelogioNuvem(ancora, fusoMinutos: fusoMinutos) {
    _relogio.fixo = ancora;
    _m = DemoLavanderonRepository(relogio: _relogio, vazio: true)
      ..idsDeterministicos = true;
    _ultimoT = ancora;
  }

  /// A cada quantas ações a equipe grava uma foto do estado.
  static const intervaloFoto = 100;

  static final _rand = Random.secure();
  static String idAleatorio(int n) => List.generate(
      n, (_) => 'abcdefghijkmnpqrstuvwxyz23456789'[_rand.nextInt(32)]).join();

  static String _chaveCache(String condoId) => 'ciclocerto.fila.$condoId';

  /// Conecta ao condomínio [condoId], carrega o estado (cache do aparelho,
  /// última foto ou a fila inteira) e fica ouvindo as ações novas.
  /// Completa quando o estado local está em dia.
  ///
  /// [autor] devolve o uid do login atual (vai em cada ação gravada).
  /// [podeGravarFoto]: equipe ou plataforma (as regras só deixam esses).
  static Future<NuvemLavanderonRepository> abrir(
    FirebaseFirestore db,
    String condoId, {
    required String Function() autor,
    bool podeGravarFoto = false,
  }) async {
    final DocumentSnapshot<Map<String, dynamic>> s;
    try {
      s = await db.collection('nuvem').doc(condoId).get();
    } on FirebaseException catch (e) {
      throw _erroFirebase(e);
    }
    final meta = s.data();
    if (meta == null) {
      throw const AppErro('CONDOMINIO_INEXISTENTE',
          'Condomínio não encontrado. Confira o código.');
    }
    final fuso = (meta['fusoMinutos'] as num?)?.toInt() ?? -180;
    final repo = NuvemLavanderonRepository._(
      db,
      condoId,
      meta['epoca'] as String,
      RelogioNuvem.parede(
          DateTime.fromMillisecondsSinceEpoch(meta['ancora'] as int), fuso),
      fuso,
      autor: autor,
      podeGravarFoto: podeGravarFoto,
    );
    await repo._carregarBase((meta['seq'] as num).toInt());
    await repo._ligar();
    if (!repo._m.estado.inicializado) {
      repo.dispose();
      throw const AppErro('NAO_INICIALIZADO',
          'Este condomínio ainda não foi preparado. Fale com a CicloCerto.');
    }
    return repo;
  }

  static AppErro _erroFirebase(FirebaseException e) => switch (e.code) {
        'permission-denied' => const AppErro('SEM_PERMISSAO',
            'Você não tem permissão para isso. Se acabou de mudar de conta, saia e entre de novo.'),
        _ => AppErro('SEM_CONEXAO',
            'Não foi possível falar com o servidor (${e.code}). Verifique a internet e tente de novo.'),
      };

  final FirebaseFirestore _db;
  final String condoId;
  final String _epoca;
  final RelogioNuvem _relogio;
  final String Function() _autor;

  /// Este aparelho grava fotos (equipe ou plataforma logada).
  bool podeGravarFoto;
  late final DemoLavanderonRepository _m;
  final String _cliente = idAleatorio(12);

  DocumentReference<Map<String, dynamic>> get _metaRef =>
      _db.collection('nuvem').doc(condoId);
  DocumentReference<Map<String, dynamic>> get _epocaRef =>
      _metaRef.collection('epocas').doc(_epoca);
  CollectionReference<Map<String, dynamic>> get _acoesRef =>
      _epocaRef.collection('acoes');
  CollectionReference<Map<String, dynamic>> get _fotosRef =>
      _epocaRef.collection('fotos');

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _subAcoes;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _subMeta;

  /// Ações recebidas e ainda não aplicadas (fora de ordem), por número.
  final Map<int, Map<String, dynamic>> _pendentes = {};
  int _aplicadas = 0;
  late DateTime _ultimoT;

  /// De onde veio o estado inicial (para diagnóstico e testes).
  String origemEstado = 'fila';

  /// Quantas ações foram baixadas da nuvem nesta abertura.
  int acoesBaixadas = 0;

  /// Resultado das MINHAS ações já aplicadas (sucesso ou AppErro).
  final Map<int, Future<Object?>> _saidas = {};
  final Map<int, Completer<Future<Object?>>> _esperando = {};

  String? _meuMoradorId;
  final _reiniciado = StreamController<void>.broadcast();
  Timer? _timerCache;
  bool _vivo = false;

  /// Dispara quando a fila é reiniciada (o app deve recarregar).
  Stream<void> get reiniciado => _reiniciado.stream;

  InfoCondominio get info => _m.estado.info;

  /// Estado local do condomínio (resumos e tarefas da Área da Plataforma).
  EstadoDemo get estado => _m.estado;

  // ------------------------------------------------- Estado inicial (0.8)

  /// Tenta o cache do aparelho e depois a última foto. Sem nenhum dos
  /// dois, o estado começa vazio e a fila é reprocessada desde a ação nº 1.
  Future<void> _carregarBase(int seqNuvem) async {
    if (_carregarCache(seqNuvem)) return;
    try {
      await _carregarFoto();
    } catch (e) {
      debugPrint('CicloCerto: foto não carregada ($e); reprocessando a fila.');
      _m.estado.limpar();
      _m.estado.inicializado = false;
      _aplicadas = 0;
    }
  }

  bool _carregarCache(int seqNuvem) {
    final bruto = lerLocal(_chaveCache(condoId));
    if (bruto == null) return false;
    try {
      final c = jsonDecode(bruto) as Map<String, dynamic>;
      final seq = (c['seq'] as num).toInt();
      if (c['epoca'] != _epoca ||
          c['regras'] != versaoRegras ||
          seq > seqNuvem) {
        return false;
      }
      estadoDeMapa(_m.estado, FotoCompactada.abrir(base64Decode(c['estado'] as String)));
      _restaurado(seq, (c['t'] as num).toInt());
      origemEstado = 'cache';
      return true;
    } catch (e) {
      debugPrint('CicloCerto: cache ignorado ($e).');
      apagarLocal(_chaveCache(condoId));
      _m.estado.limpar();
      _m.estado.inicializado = false;
      return false;
    }
  }

  Future<void> _carregarFoto() async {
    final q = await _fotosRef.orderBy('seq', descending: true).limit(1).get();
    if (q.docs.isEmpty) return;
    final d = q.docs.first;
    final f = d.data();
    if (f['regras'] != versaoRegras || f['v'] != versaoFoto) return;
    final partes = (f['partes'] as num?)?.toInt() ?? 1;
    final bytes = BytesBuilder(copy: false)..add((f['dados'] as Blob).bytes);
    for (var i = 1; i < partes; i++) {
      final p = await d.reference.collection('partes').doc('$i').get();
      bytes.add((p.data()!['dados'] as Blob).bytes);
    }
    estadoDeMapa(_m.estado, FotoCompactada.abrir(bytes.takeBytes()));
    _restaurado((f['seq'] as num).toInt(), (f['t'] as num).toInt());
    origemEstado = 'foto';
  }

  void _restaurado(int seq, int tMs) {
    _aplicadas = seq;
    _ultimoT = DateTime.fromMillisecondsSinceEpoch(tMs, isUtc: true);
    _relogio.fixo = _ultimoT;
    _m.estadoRestaurado();
  }

  /// Guarda o estado no aparelho, alguns segundos depois da última mudança.
  void _agendarCache() {
    _timerCache?.cancel();
    _timerCache = Timer(const Duration(seconds: 3), gravarCache);
  }

  /// Grava agora o estado atual no aparelho (também chamado ao fechar).
  void gravarCache() {
    _timerCache?.cancel();
    if (!_vivo || _aplicadas == 0) return;
    try {
      final foto = FotoCompactada.de(estadoParaMapa(_m.estado));
      final ok = gravarLocal(
          _chaveCache(condoId),
          jsonEncode({
            'epoca': _epoca,
            'regras': versaoRegras,
            'seq': _aplicadas,
            't': _ultimoT.millisecondsSinceEpoch,
            'estado': base64Encode(foto.bytes),
          }));
      if (!ok) apagarLocal(_chaveCache(condoId));
    } catch (e) {
      debugPrint('CicloCerto: cache não gravado ($e).');
    }
  }

  /// Foto da ação [seq], tirada logo depois de aplicá-la (todos os
  /// aparelhos chegam exatamente a este estado). Só a equipe grava.
  Future<void> _gravarFoto(int seq, DateTime t, Map<String, dynamic> estado) async {
    try {
      final foto = FotoCompactada.de(estado);
      final ref = _fotosRef.doc(seq.toString().padLeft(9, '0'));
      final existente = await ref.get();
      if (existente.exists) {
        if (existente.data()?['hash'] != foto.hash) {
          debugPrint('CicloCerto: ALERTA a foto $seq de $condoId não bate '
              'com o estado deste aparelho.');
        }
        return;
      }
      final partes = foto.partes();
      for (var i = 1; i < partes.length; i++) {
        await ref.collection('partes').doc('$i').set({'dados': Blob(partes[i])});
      }
      // O documento principal por último: quem lê nunca vê foto pela metade.
      await ref.set({
        'v': versaoFoto,
        'regras': versaoRegras,
        'seq': seq,
        't': t.millisecondsSinceEpoch,
        'hash': foto.hash,
        'partes': partes.length,
        'tamanho': foto.bytes.length,
        'autor': _autor(),
        'criadaEm': FieldValue.serverTimestamp(),
        'dados': Blob(partes.first),
      });
    } catch (e) {
      debugPrint('CicloCerto: foto $seq não gravada ($e).');
    }
  }

  // ---------------------------------------------------------- Fila de ações

  Future<void> _ligar() async {
    final pronto = Completer<void>();
    _m.silenciarAvisos = true;
    _m.pausarNotificacoes = true;
    // Com as metadatas: se a fila já está no cache deste aparelho (ele
    // mesmo acabou de gravá-la), o servidor só confirma o que já veio, e
    // sem este aviso a abertura ficaria esperando para sempre.
    _subAcoes = _acoesRef
        .where('seq', isGreaterThan: _aplicadas)
        .orderBy('seq')
        .snapshots(includeMetadataChanges: true)
        .listen((snap) {
      for (final ch in snap.docChanges) {
        if (ch.type == DocumentChangeType.removed) continue;
        final d = ch.doc.data();
        if (d == null) continue;
        final seq = (d['seq'] as num).toInt();
        if (seq > _aplicadas) {
          _pendentes[seq] = d;
          if (!ch.doc.metadata.isFromCache) acoesBaixadas++;
        }
      }
      _aplicarPendentes();
      if (!pronto.isCompleted && !snap.metadata.isFromCache) {
        _relogio.fixo = null;
        _m.silenciarAvisos = false;
        _m.pausarNotificacoes = false;
        _m.notificarTudo();
        _vivo = true;
        if (acoesBaixadas > 0) _agendarCache();
        pronto.complete();
      }
    }, onError: (Object e, StackTrace s) {
      if (!pronto.isCompleted) {
        pronto.completeError(e is FirebaseException ? _erroFirebase(e) : e, s);
      }
    });
    _subMeta = _metaRef.snapshots().listen((s) {
      final ep = s.data()?['epoca'];
      if (ep != null && ep != _epoca) {
        apagarLocal(_chaveCache(condoId));
        _reiniciado.add(null);
      }
    }, onError: (_) {});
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
      var t = ts is Timestamp
          ? RelogioNuvem.parede(ts.toDate(), _relogio.fusoMinutos)
          : _ultimoT;
      if (t.isBefore(_ultimoT)) t = _ultimoT;
      _ultimoT = t;

      // Foto canônica: a rotina por minuto não passou do instante da ação.
      final fotoAqui = podeGravarFoto &&
          seq % intervaloFoto == 0 &&
          !_m.estado.ultimoTick.isAfter(t);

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
      if (fotoAqui) _gravarFoto(seq, t, estadoParaMapa(_m.estado));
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
    if (algum && _vivo) _agendarCache();
  }

  /// Grava a ação na fila do condomínio e espera ela ser aplicada aqui.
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
        final n = (m['seq'] as num).toInt() + 1;
        tx.update(_metaRef, {'seq': n});
        tx.set(_acoesRef.doc(n.toString().padLeft(9, '0')), {
          'seq': n,
          't': FieldValue.serverTimestamp(),
          'tipo': tipo,
          'dados': dados,
          'cliente': _cliente,
          'autor': _autor(),
        });
        return n;
      });
    } on AppErro {
      rethrow;
    } on FirebaseException catch (e) {
      throw _erroFirebase(e);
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

  /// Datas vão como milissegundos da hora de parede (veja [RelogioNuvem]).
  static DateTime? _data(Object? ms) => ms is num
      ? DateTime.fromMillisecondsSinceEpoch(ms.toInt(), isUtc: true)
      : null;
  static int? _ms(DateTime? d) => d?.millisecondsSinceEpoch;

  /// Reaplica uma ação gravada. Deve ser 100% determinística.
  Future<Object?> _aplicar(String tipo, Map<String, dynamic> d) {
    final m = _m;
    return switch (tipo) {
      'inicializar' => m.inicializar(DefinicaoCondominio.fromMap(
          Map<String, dynamic>.from(d['definicao'] as Map))),
      'cadastrarMorador' => m.cadastrarMorador(d['apto'], d['nome']),
      'editarMorador' => m.editarMorador(d['id'], d['nome']),
      'removerMorador' => m.removerMorador(d['id']),
      'aprovarPedido' => m.aprovarPedido(d['id']),
      'recusarPedido' => m.recusarPedido(d['id']),
      'importarMoradores' => m.importarMoradores(d['texto']),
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
      'plataforma.config' => m.atualizarConfigPlataforma(
          ConfigRegras.fromMap(Map<String, dynamic>.from(d['config'] as Map))),
      'plataforma.dados' => m.atualizarDadosPlataforma(d['nome'], d['nomeCurto']),
      'plataforma.travas' =>
        m.atualizarTravas(TravasRegras.fromMap(d['travas'])),
      'plataforma.suspender' => m.suspender(d['mensagem']),
      'plataforma.reativar' => m.reativar(),
      _ => Future.error(const AppErro('ACAO_DESCONHECIDA',
          'Esta versão do app está desatualizada. Recarregue a página.')),
    };
  }

  /// Documentos de uma fila nova (época nova) já com a ação nº 1,
  /// `inicializar`. Usado ao criar um condomínio e ao começar do zero.
  /// Só o dono da plataforma consegue gravar (regras do Firestore).
  static Future<void> novaEpoca(
    FirebaseFirestore db,
    String condoId,
    DefinicaoCondominio definicao, {
    required String autor,
  }) async {
    final meta = db.collection('nuvem').doc(condoId);
    final epoca = idAleatorio(10);
    final lote = db.batch()
      ..set(meta, {
        'epoca': epoca,
        'ancora': DateTime.now().millisecondsSinceEpoch,
        'seq': 1,
        'fusoMinutos': definicao.fusoMinutos,
      })
      ..set(
          meta
              .collection('epocas')
              .doc(epoca)
              .collection('acoes')
              .doc(1.toString().padLeft(9, '0')),
          {
            'seq': 1,
            't': FieldValue.serverTimestamp(),
            'tipo': 'inicializar',
            'dados': {'definicao': definicao.toMap()},
            'cliente': idAleatorio(12),
            'autor': autor,
          });
    try {
      await lote.commit();
    } on FirebaseException catch (e) {
      throw _erroFirebase(e);
    }
  }

  /// Começa do zero (nova época). Na nuvem só vale para condomínios de
  /// demonstração; os reais são reiniciados pela Plataforma.
  Future<void> reiniciarParaTodos() async {
    if (_m.estado.exemplo == null) {
      throw const AppErro('NAO_PERMITIDO',
          'Começar do zero é feito pela Plataforma CicloCerto.');
    }
    await novaEpoca(_db, condoId, definicaoExemploVision, autor: _autor());
  }

  void dispose() {
    if (_vivo) gravarCache();
    _vivo = false;
    _timerCache?.cancel();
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
  Stream<InfoCondominio> condominio() => _m.condominio();
  @override
  Stream<List<PedidoAcesso>> pedidosAcesso() => _m.pedidosAcesso();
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

  // ---------------------------------------------------- Ações: moradores

  @override
  Future<Morador> cadastrarMorador(String apto, String nome) =>
      _enviar('cadastrarMorador', {'apto': apto, 'nome': nome});

  @override
  Future<void> editarMorador(String id, String nome) =>
      _enviar('editarMorador', {'id': id, 'nome': nome});

  @override
  Future<void> removerMorador(String id) =>
      _enviar('removerMorador', {'id': id});

  @override
  Future<void> aprovarPedido(String pedidoId) =>
      _enviar('aprovarPedido', {'id': pedidoId});

  @override
  Future<void> recusarPedido(String pedidoId) =>
      _enviar('recusarPedido', {'id': pedidoId});

  @override
  Future<ResultadoImportacao> importarMoradores(String texto) =>
      _enviar('importarMoradores', {'texto': texto});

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
  Future<void> atualizarConfigPlataforma(ConfigRegras config) =>
      _enviar('plataforma.config', {'config': config.toMap()});

  @override
  Future<void> atualizarDadosPlataforma(String nome, String nomeCurto) =>
      _enviar('plataforma.dados', {'nome': nome, 'nomeCurto': nomeCurto});

  @override
  Future<void> atualizarTravas(TravasRegras travas) =>
      _enviar('plataforma.travas', {'travas': travas.toMap()});

  @override
  Future<int> suspender(String mensagem) =>
      _enviar('plataforma.suspender', {'mensagem': mensagem});

  @override
  Future<void> reativar() => _enviar('plataforma.reativar', {});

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
