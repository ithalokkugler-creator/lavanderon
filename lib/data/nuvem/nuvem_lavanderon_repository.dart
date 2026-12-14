import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';

import '../../core/armazenamento.dart';
import '../../core/versao.dart';
import '../../domain/app_erro.dart';
import '../../domain/lavanderon_repository.dart';
import '../../domain/models/models.dart';
import '../demo/demo_lavanderon_repository.dart';
import '../demo/estado_demo.dart';
import '../demo/foto_estado.dart';
import '../demo/relogio_demo.dart';
import '../demo/seed_definicao.dart';
import 'acoes_fila.dart';
import 'acoes_sem_resposta.dart';
import 'monitor_conexao.dart';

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
    _aplicador = AplicadorFila(_m);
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
        'unavailable' => const AppErro('SEM_CONEXAO',
            'Sem conexão com o servidor. Verifique a internet e tente de novo.'),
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
  late final AplicadorFila _aplicador;
  final String _cliente = idAleatorio(12);

  DocumentReference<Map<String, dynamic>> get _metaRef =>
      _db.collection('nuvem').doc(condoId);
  DocumentReference<Map<String, dynamic>> get _epocaRef =>
      _metaRef.collection('epocas').doc(_epoca);
  CollectionReference<Map<String, dynamic>> get _acoesRef =>
      _epocaRef.collection('acoes');
  DocumentReference<Map<String, dynamic>> _acaoRef(int n) =>
      _acoesRef.doc(n.toString().padLeft(9, '0'));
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

  late final _conexao = MonitorConexao(agora: () => _m.agoraAtual);
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _subGeral;
  ConfigPlataforma _geral = const ConfigPlataforma();
  final _mudouGeral = StreamController<void>.broadcast();
  final _reiniciado = StreamController<void>.broadcast();
  Timer? _timerCache;
  bool _vivo = false;

  /// Dispara quando a fila é reiniciada (o app deve recarregar).
  Stream<void> get reiniciado => _reiniciado.stream;

  InfoCondominio get info => _m.estado.info;

  /// Fila em uso (muda quando a plataforma começa o condomínio do zero).
  String get epoca => _epoca;

  Morador? moradorPorId(String id) => _m.moradorPorId(id);

  /// Estado local do condomínio (resumos e tarefas da Área da Plataforma).
  EstadoDemo get estado => _m.estado;

  // ------------------------------------------------- Estado inicial (0.8)

  /// Tenta o cache do aparelho e depois a última foto. Sem nenhum dos
  /// dois, o estado começa vazio e a fila é reprocessada desde a ação nº 1.
  Future<void> _carregarBase(int seqNuvem) async {
    if (_carregarCache(seqNuvem)) return;
    try {
      await _carregarFoto(seqNuvem);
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

  Future<void> _carregarFoto(int seqNuvem) async {
    final q = await _fotosRef
        .where('seq', isLessThanOrEqualTo: seqNuvem)
        .orderBy('seq', descending: true)
        .limit(1)
        .get();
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
    _aplicador.guardarBase();
    _m.estadoRestaurado();
  }

  /// Guarda o estado no aparelho, alguns segundos depois da última mudança.
  void _agendarCache() {
    _timerCache?.cancel();
    _timerCache = Timer(const Duration(seconds: 3), gravarCache);
  }

  /// Grava agora no aparelho o estado da última ação (também chamado ao
  /// fechar). A rotina por minuto que correu depois dela fica de fora: ao
  /// abrir de novo, ela é refeita junto com as ações que faltavam.
  void gravarCache() {
    _timerCache?.cancel();
    final base = _aplicador.base;
    // Com uma ação desconhecida no meio, o estado daqui está errado: guardar
    // faria o erro continuar mesmo depois de atualizar o app.
    if (!_vivo || base == null || _aplicadas == 0 || _conexao.temAcaoDesconhecida) return;
    try {
      final foto = FotoCompactada.de(estadoParaMapa(EstadoDemo(_relogio)..voltarPara(base)));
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
      // A versão das regras vai no nome: uma foto de outra versão na mesma
      // ação não impede a desta (fotos nunca são alteradas).
      final ref = _fotosRef
          .doc('${seq.toString().padLeft(9, '0')}-r$versaoRegras');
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
    _ouvirAcoes(pronto);
    _subMeta = _metaRef.snapshots().listen((s) {
      final ep = s.data()?['epoca'];
      if (ep != null && ep != _epoca) {
        apagarLocal(_chaveCache(condoId));
        _reiniciado.add(null);
      }
    }, onError: (_) {});
    await pronto.future;
  }

  /// Espera antes de ouvir de novo quando o servidor derruba a escuta.
  static const _esperaInicial = Duration(seconds: 15);
  static const _esperaMaxima = Duration(minutes: 5);
  Duration _espera = _esperaInicial;
  Timer? _timerReligar;

  void _ouvirAcoes(Completer<void> pronto) {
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
      // Sem internet, o Firestore repete a última resposta marcada "do
      // cache"; ao voltar, confirma com o servidor.
      if (pronto.isCompleted || !snap.metadata.isFromCache) {
        _conexao.recebeu(doCache: snap.metadata.isFromCache);
        if (!snap.metadata.isFromCache) _espera = _esperaInicial;
      }
      if (!pronto.isCompleted && !snap.metadata.isFromCache) {
        _relogio.fixo = null;
        // O que aconteceu com o app fechado está na lista de avisos, não
        // aparece como novidade.
        _m.porEmDia();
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
        return;
      }
      // A escuta morreu: os dados param aqui até ouvir de novo.
      debugPrint('CicloCerto: escuta da fila interrompida ($e).');
      _conexao.falhou(
          semAcesso: e is FirebaseException && e.code == 'permission-denied');
      _subAcoes?.cancel();
      _timerReligar?.cancel();
      _timerReligar = Timer(_espera, () => _ouvirAcoes(pronto));
      _espera = _espera * 2 > _esperaMaxima ? _esperaMaxima : _espera * 2;
    });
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

      final fotoAqui = podeGravarFoto && seq % intervaloFoto == 0;

      final fixoAntes = _relogio.fixo;
      _relogio.fixo = t;
      Future<Object?> saida;
      try {
        saida = _aplicador.aplicar(seq, t, d['tipo'] as String,
            Map<String, dynamic>.from(d['dados'] as Map? ?? const {}));
      } on AcaoDesconhecida catch (e) {
        debugPrint('CicloCerto: $e na ação nº $seq; app desatualizado.');
        _conexao.acaoDesconhecida();
        saida = Future.error(const AppErro('ACAO_DESCONHECIDA',
            'Esta versão do app está desatualizada. Recarregue a página.'));
      } catch (e, s) {
        saida = Future.error(e, s);
      } finally {
        _relogio.fixo = fixoAntes;
      }
      if (fotoAqui && !_conexao.temAcaoDesconhecida) _gravarFoto(seq, t, estadoParaMapa(_m.estado));
      // Evita "erro não tratado" das ações dos outros.
      saida.then<void>((_) {}, onError: (_) {});
      if (d['cliente'] == _cliente) {
        final c = _esperando.remove(seq);
        if (c != null) {
          c.complete(saida);
        } else {
          _saidas[seq] = saida;
          _semResposta.aplicada(seq);
        }
      }
    }
    if (algum) _aplicador.guardarBase();
    if (vivo) {
      _m.pausarNotificacoes = false;
      if (algum) _m.notificarTudo();
    }
    if (algum && _vivo) _agendarCache();
  }

  /// Quantas vezes tentar quando vários aparelhos gravam no mesmo instante.
  static const _tentativas = 8;

  final _semResposta = AcoesSemResposta();

  /// Grava a ação com o próximo número da fila e devolve esse número.
  ///
  /// A internet pode cair entre o servidor gravar e a resposta chegar. Aí o
  /// Firestore (ou a própria pessoa) tenta de novo, e a mesma reserva entrava
  /// duas vezes. Por isso cada tentativa confere primeiro o número que a
  /// anterior usou: se a ação que está lá é esta mesma, ela já valeu.
  Future<int> _gravar(String tipo, Map<String, dynamic> dados) async {
    final chave = jsonEncode([tipo, dados]);
    var usado = _semResposta.retomar(chave);
    for (var tentativa = 1;; tentativa++) {
      var n = 0;
      // No navegador, o erro de dentro da transação volta embrulhado num
      // objeto do JavaScript: sem guardar o original, quem está sem internet
      // via só "algo deu errado".
      Object? dentro;
      try {
        return await _db.runTransaction((tx) async {
          dentro = null;
          final DocumentSnapshot<Map<String, dynamic>> s;
          try {
            s = await tx.get(_metaRef);
          } catch (e) {
            dentro = e;
            rethrow;
          }
          final m = s.data();
          if (m == null || m['epoca'] != _epoca) {
            throw dentro = const AppErro('REINICIADO',
                'O sistema foi reiniciado. Recarregue a página.');
          }
          final anterior = usado;
          if (anterior != null && anterior <= (m['seq'] as num).toInt()) {
            final DocumentSnapshot<Map<String, dynamic>> gravada;
            try {
              gravada = await tx.get(_acaoRef(anterior));
            } catch (e) {
              dentro = e;
              rethrow;
            }
            final g = gravada.data();
            if (g != null &&
                g['cliente'] == _cliente &&
                g['tipo'] == tipo &&
                const DeepCollectionEquality().equals(g['dados'], dados)) {
              return anterior;
            }
          }
          n = (m['seq'] as num).toInt() + 1;
          tx.update(_metaRef, {'seq': n});
          usado = n;
          tx.set(_acaoRef(n), {
            'seq': n,
            't': FieldValue.serverTimestamp(),
            'tipo': tipo,
            'dados': dados,
            'cliente': _cliente,
            'autor': _autor(),
          });
          return n;
        });
      } catch (e, s) {
        final erro = e is FirebaseException ? e : dentro ?? e;
        // Dois aparelhos pegaram o mesmo número: as regras recusam o segundo
        // como "sem permissão", e a transação não tenta de novo sozinha.
        if (tentativa == _tentativas ||
            erro is! FirebaseException ||
            erro.code != 'permission-denied' ||
            !await _numeroUsado(n)) {
          if (usado != null) _semResposta.guardar(chave, usado!, aplicadas: _aplicadas);
          Error.throwWithStackTrace(erro, s);
        }
      }
    }
  }

  /// A ação nº [n] de outro aparelho chega logo pela escuta da fila. Se não
  /// chegar, a recusa era mesmo por falta de permissão.
  Future<bool> _numeroUsado(int n) async {
    for (var i = 0; i < 20 && _aplicadas < n; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    return n > 0 && _aplicadas >= n;
  }

  /// Grava a ação na fila do condomínio e espera ela ser aplicada aqui.
  Future<T> _enviar<T>(String tipo, Map<String, dynamic> dados) async {
    final int seq;
    try {
      seq = await _gravar(tipo, comVersaoDasRegras(dados));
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

  static int? _ms(DateTime? d) => dataParaFila(d);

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
            'dados': comVersaoDasRegras({'definicao': definicao.toMap()}),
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
    _timerReligar?.cancel();
    _subAcoes?.cancel();
    _subMeta?.cancel();
    _subGeral?.cancel();
    _conexao.fechar();
    _mudouGeral.close();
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
  Stream<List<Fechamento>> fechamentosProgramados() =>
      _m.fechamentosProgramados();
  @override
  Stream<List<Ocorrencia>> avisosConduta(String aptoId) =>
      _m.avisosConduta(aptoId);

  /// Também fica de olho na versão mínima pedida pela plataforma.
  @override
  Stream<EstadoConexao> conexao() {
    _ligarGeral();
    return _conexao.observar();
  }

  @override
  Stream<ConfigPlataforma> geralPlataforma() {
    _ligarGeral();
    return Stream.multi((c) {
      c.add(_geral);
      final sub = _mudouGeral.stream
          .listen((_) => c.add(_geral), onDone: c.close);
      c.onCancel = sub.cancel;
    }, isBroadcast: true);
  }

  /// `plataforma/geral`: qualquer aparelho logado pode ler (um documento só,
  /// lido uma vez por abertura e quando muda).
  void _ligarGeral() {
    _subGeral ??= _db.doc('plataforma/geral').snapshots().listen((s) {
      _geral = ConfigPlataforma.fromMap(s.data());
      _conexao.versaoMinima(_geral.versaoMinima, versaoApp);
      _mudouGeral.add(null);
    }, onError: (Object e) => debugPrint('CicloCerto: plataforma/geral: $e'));
  }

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
    DateTime? fim,
    String? excetoMaquinaId,
    String? excetoReservaId,
  }) =>
      _m.alternativas(
          tipo: tipo,
          inicio: inicio,
          fim: fim,
          excetoMaquinaId: excetoMaquinaId,
          excetoReservaId: excetoReservaId);
  @override
  Future<int> secadorasLivresApos(DateTime inicioLavagem) =>
      _m.secadorasLivresApos(inicioLavagem);
  @override
  Future<String?> maquinaParaAntecipar(String reservaId) =>
      _m.maquinaParaAntecipar(reservaId);
  @override
  Future<int> impactoFechamento(DateTime? ate, {DateTime? de}) =>
      _m.impactoFechamento(ate, de: de);
  @override
  Future<int> impactoMaquina(String maquinaId, DateTime? ate) =>
      _m.impactoMaquina(maquinaId, ate);

  // ------------------------------------------------------ Ações: morador

  /// Só confere o cadastro (não grava nada na nuvem).
  @override
  Future<Morador> entrar(String apto, String nome) => _m.entrar(apto, nome);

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
  }) =>
      _enviar('reservar', {
        'quem': quem.id,
        'inicio': _ms(inicio),
        'tipo': tipo.name,
        'maquinaId': maquinaId,
        'origem': origem.name,
        'duracaoMin': duracaoMin,
        'programa': programa,
      });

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
      _enviar('reservarCombo', {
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
  Future<void> marcarAvisoLido(String avisoId) async {
    if (_m.estado.avisos.any((a) => a.id == avisoId && a.lido)) return;
    await _enviar<void>('marcarAvisoLido', {'id': avisoId});
  }

  /// Uma gravação só, e nenhuma se todos já estão lidos (cota do plano
  /// grátis).
  @override
  Future<void> marcarAvisosLidos(Iterable<String> avisoIds) async {
    final pedidos = avisoIds.toSet();
    final ids = [
      for (final a in _m.estado.avisos)
        if (!a.lido && pedidos.contains(a.id)) a.id,
    ];
    if (ids.isEmpty) return;
    await _enviar<void>('marcarAvisosLidos', {'ids': ids});
  }

  @override
  Future<void> marcarNoticiaLida(String id, Morador quem) async {
    final jaLeu =
        _m.estado.noticias.any((n) => n.id == id && n.lidaPor(quem.id));
    if (jaLeu) return;
    await _enviar<void>('marcarNoticiaLida', {'id': id, 'quem': quem.id});
  }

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
  Future<void> votarSugestao(String id, Morador quem) =>
      _enviar('votarSugestao', {'id': id, 'quem': quem.id});

  @override
  Future<void> responderAvisoConduta(String ocorrenciaId, String texto,
          {Morador? quem}) =>
      _enviar('responderAvisoConduta',
          {'id': ocorrenciaId, 'texto': texto, 'quem': quem?.id});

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
  Future<Maquina> adicionarMaquina({
    required String nome,
    required TipoMaquina tipo,
    String? nomeCurto,
    int? cicloMin,
  }) =>
      _enviar('adicionarMaquina', {
        'nome': nome,
        'tipo': tipo.name,
        'nomeCurto': nomeCurto,
        'cicloMin': cicloMin,
      });

  @override
  Future<void> renomearMaquina(String maquinaId, String nome,
          {String? nomeCurto}) =>
      _enviar('renomearMaquina',
          {'maquinaId': maquinaId, 'nome': nome, 'nomeCurto': nomeCurto});

  @override
  Future<int> desativarMaquina(String maquinaId) =>
      _enviar('desativarMaquina', {'maquinaId': maquinaId});

  @override
  Future<void> reativarMaquina(String maquinaId) =>
      _enviar('reativarMaquina', {'maquinaId': maquinaId});

  @override
  Future<void> darBaixaRoupa(String roupaId) =>
      _enviar('darBaixaRoupa', {'roupaId': roupaId});

  @override
  Future<void> responderSugestao(String id, StatusSugestao status,
          {String? resposta}) =>
      _enviar('responderSugestao',
          {'id': id, 'status': status.name, 'resposta': resposta});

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
  Future<int> programarFechamento({
    required String motivo,
    required DateTime inicio,
    required DateTime fim,
  }) =>
      _enviar('programarFechamento',
          {'motivo': motivo, 'inicio': _ms(inicio), 'fim': _ms(fim)});

  @override
  Future<void> cancelarFechamento(String fechamentoId) =>
      _enviar('cancelarFechamento', {'id': fechamentoId});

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
