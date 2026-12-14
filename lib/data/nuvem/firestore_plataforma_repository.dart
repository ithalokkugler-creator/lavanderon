import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';

import '../../core/texto.dart';
import '../../domain/app_erro.dart';
import '../../domain/lavanderon_repository.dart';
import '../../domain/models/models.dart';
import '../../domain/plataforma_repository.dart';
import '../demo/plataforma_comum.dart';
import 'nuvem_lavanderon_repository.dart';

/// Abre a fila de um condomínio (o motor) com o login atual.
typedef AbrirMotor = Future<NuvemLavanderonRepository> Function(String condoId);

/// Um condomínio acompanhado pela plataforma: cadastro, chave, equipe e
/// convites (ouvidos ao vivo) e o motor (a fila), aberto sob demanda.
class _Condo {
  _Condo(this.id);
  final String id;
  Map<String, dynamic>? cadastro;
  String? chave;
  List<MembroCondominio> membros = const [];
  List<Convite> convites = const [];

  /// A lista da equipe já chegou (antes disso, "sem equipe" seria falso).
  bool membrosCarregados = false;
  final List<StreamSubscription<Object?>> subs = [];
  bool vigiando = false;
}

/// A Área da Plataforma no Firestore (item 1.1 na nuvem, plano gratuito).
///
///   condominios/{c}                       cadastro {nome, nomeCurto, ativo, criadoEm, criadoPor}
///   condominios/{c}/privado/acesso        {chave}
///   condominios/{c}/membros/{uid}         equipe
///   condominios/{c}/convites/{token}      convites (valem 7 dias, uma vez)
///   plataforma/geral                      configuração
///   plataforma/geral/{modelos,tarefas,auditoria}/{id}
///
/// Tudo o que muda o condomínio (regras, travas, suspensão, nome) vai pela
/// fila dele, como ação `plataforma.*`; as tarefas em massa abrem a fila de
/// cada condomínio no aparelho do dono. Também atende o síndico (só a
/// equipe do próprio condomínio).
class FirestorePlataformaRepository implements PlataformaRepository {
  FirestorePlataformaRepository({
    required FirebaseFirestore db,
    required this.uid,
    required this.nomeAutor,
    required NuvemLavanderonRepository atual,
    required AbrirMotor abrirMotor,
    required void Function() aoReiniciar,
    this.plataforma = false,
    this.limitados = const [],
  })  : _db = db, // ignore: prefer_initializing_formals
        _atual = atual,
        _abrirMotor = abrirMotor, // ignore: prefer_initializing_formals
        _aoReiniciar = aoReiniciar { // ignore: prefer_initializing_formals
    _motores[atual.condoId] = atual;
    _escutarMotor(atual);
  }

  final FirebaseFirestore _db;
  final String uid;

  /// Nome gravado na auditoria e nos convites.
  final String nomeAutor;

  /// Dono/suporte (`true`) ou alguém da equipe de um condomínio.
  final bool plataforma;

  /// Suporte com lista de condomínios (vazio = todos).
  final List<String> limitados;

  /// O condomínio aberto pelo app (não é fechado aqui).
  final NuvemLavanderonRepository _atual;
  final AbrirMotor _abrirMotor;
  final void Function() _aoReiniciar;

  final Map<String, NuvemLavanderonRepository> _motores = {};
  final Map<String, Future<NuvemLavanderonRepository>> _abrindo = {};
  final Map<String, Object> _errosMotor = {};
  final Map<String, _Condo> _condos = {};
  final List<StreamSubscription<Object?>> _subs = [];
  final StreamController<void> _mudou = StreamController<void>.broadcast();

  bool _cadastrosLigados = false;
  bool _geralLigado = false;
  bool _auditoriaLigada = false;
  List<TarefaEmMassa> _tarefas = const [];
  final Map<String, Map<String, Object?>> _antes = {};
  List<ModeloRegras> _modelos = const [];
  List<RegistroAuditoria> _auditoria = const [];
  ConfigPlataforma _config = const ConfigPlataforma();

  DocumentReference<Map<String, dynamic>> get _geral => _db.doc('plataforma/geral');
  DocumentReference<Map<String, dynamic>> _cad(String c) => _db.doc('condominios/$c');

  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    for (final c in _condos.values) {
      for (final s in c.subs) {
        s.cancel();
      }
    }
    for (final m in _motores.values) {
      if (!identical(m, _atual)) m.dispose();
    }
    _mudou.close();
  }

  void _avisar() {
    if (!_mudou.isClosed) _mudou.add(null);
  }

  Stream<T> _viva<T>(T Function() calc, {void Function()? ligar}) {
    late StreamController<T> c;
    StreamSubscription<void>? sub;
    void emitir() {
      if (c.isClosed) return;
      try {
        c.add(calc());
      } catch (erro, pilha) {
        c.addError(erro, pilha);
      }
    }

    c = StreamController<T>(
      onListen: () {
        ligar?.call();
        emitir();
        sub = _mudou.stream.listen((_) => emitir());
      },
      onCancel: () => sub?.cancel(),
    );
    return c.stream;
  }

  static AppErro _erro(Object e) {
    if (e is AppErro) return e;
    if (e is FirebaseException) {
      return switch (e.code) {
        'permission-denied' =>
          const AppErro('SEM_PERMISSAO', 'Você não tem permissão para isso.'),
        'not-found' => const AppErro('NAO_ENCONTRADO', 'Não encontrado.'),
        'unavailable' => const AppErro('SEM_CONEXAO',
            'Sem conexão com o servidor. Verifique a internet e tente de novo.'),
        _ => AppErro('SEM_CONEXAO',
            'Não foi possível falar com o servidor (${e.code}). Verifique a internet e tente de novo.'),
      };
    }
    return AppErro('ERRO', '$e');
  }

  /// Roda [f] trocando erros do Firebase por mensagens para a tela.
  static Future<T> _tentar<T>(Future<T> Function() f) async {
    try {
      return await f();
    } on AppErro {
      rethrow;
    } catch (e) {
      throw _erro(e);
    }
  }

  /// [_tentar] para quem grava. Sem internet, o Firestore guarda a gravação e
  /// espera a rede voltar, sem erro nenhum: a janela ficava girando e a
  /// mudança aparecia sozinha depois. Uma leitura no servidor avisa na hora.
  Future<T> _gravando<T>(Future<T> Function() f) => _tentar(() async {
        await _geral.get(const GetOptions(source: Source.server));
        return f();
      });

  /// Um documento estragado não derruba a lista inteira (fica de fora).
  static T? _semErro<T>(T Function() f) {
    try {
      return f();
    } catch (e) {
      debugPrint('CicloCerto: documento ignorado ($e)');
      return null;
    }
  }

  static DateTime? _data(Object? v) => switch (v) {
        Timestamp t => t.toDate(),
        int ms => DateTime.fromMillisecondsSinceEpoch(ms),
        num ms => DateTime.fromMillisecondsSinceEpoch(ms.toInt()),
        _ => null,
      };

  void _exigirDono() {
    if (!plataforma) {
      throw const AppErro('SEM_PERMISSAO', 'Só a plataforma CicloCerto faz isso.');
    }
  }

  // ---------------------------------------------------------------- Motores

  void _escutarMotor(NuvemLavanderonRepository m) {
    _subs.add(m.estado.mudancas.stream.listen((_) => _avisar()));
    // A fila do condomínio aberto é reaberta pelo próprio app.
    if (!identical(m, _atual)) {
      _subs.add(m.reiniciado.listen((_) => _aoReiniciar()));
    }
  }

  @override
  Future<void> prepararMotor(String condoId) async {
    await _motor(condoId);
  }

  Future<NuvemLavanderonRepository> _motor(String condoId) async {
    final pronto = _motores[condoId];
    if (pronto != null) return pronto;
    return _abrindo[condoId] ??= () async {
      try {
        final m = await _abrirMotor(condoId);
        _motores[condoId] = m;
        _errosMotor.remove(condoId);
        _escutarMotor(m);
        _avisar();
        return m;
      } catch (e) {
        _errosMotor[condoId] = e;
        _avisar();
        rethrow;
      } finally {
        _abrindo.remove(condoId);
      }
    }();
  }

  @override
  LavanderonRepository motor(String condoId) {
    final m = _motores[condoId];
    if (m == null) {
      throw const AppErro('CARREGANDO', 'O condomínio ainda está carregando. Tente de novo.');
    }
    return m;
  }

  CondoAberto? _aberto(String id) {
    final m = _motores[id];
    return m == null ? null : (id: id, motor: m, estado: m.estado);
  }

  // ---------------------------------------------------------- Condomínios

  _Condo _condo(String id) => _condos.putIfAbsent(id, () => _Condo(id));

  /// Liga os ouvintes do cadastro, chave, equipe e convites de [id].
  void _vigiar(String id) {
    final c = _condo(id);
    if (c.vigiando) return;
    c.vigiando = true;
    void erro(Object e) => debugPrint('CicloCerto: plataforma/$id: $e');
    if (!plataforma || limitados.isNotEmpty) {
      c.subs.add(_cad(id).snapshots().listen((s) {
        c.cadastro = s.data();
        _avisar();
      }, onError: erro));
    }
    c.subs.add(_db.doc('condominios/$id/privado/acesso').snapshots().listen((s) {
      c.chave = s.data()?['chave'] as String?;
      _avisar();
    }, onError: erro));
    c.subs.add(_db.collection('condominios/$id/membros').snapshots().listen((q) {
      c.membros = [
        for (final d in q.docs) ?_semErro(() => _membro(d.id, d.data())),
      ].sortedBy<num>((m) => m.ativo ? 0 : 1);
      c.membrosCarregados = true;
      _avisar();
    }, onError: erro));
    c.subs.add(_db.collection('condominios/$id/convites').snapshots().listen((q) {
      c.convites = [
        for (final d in q.docs) ?_semErro(() => _convite(id, d.id, d.data())),
      ].sortedBy<num>((v) => -v.criadoEm.millisecondsSinceEpoch);
      _avisar();
    }, onError: (Object e) {
      // Sem "equipe.gerenciar" a lista de convites não é lida: fica vazia.
      erro(e);
    }));
  }

  /// A lista de condomínios: todos (dono e suporte sem limite) ou os da
  /// lista do suporte. Abre o motor de cada um para os números do painel.
  void _ligarCadastros() {
    if (_cadastrosLigados || !plataforma) return;
    _cadastrosLigados = true;
    if (limitados.isNotEmpty) {
      for (final id in limitados) {
        _vigiar(id);
        unawaited(_motor(id).then((_) {}, onError: (_) {}));
      }
      return;
    }
    _subs.add(_db.collection('condominios').snapshots().listen((q) {
      for (final d in q.docs) {
        final c = _condo(d.id)..cadastro = d.data();
        if (c.cadastro?['excluido'] == true) continue;
        _vigiar(d.id);
        unawaited(_motor(d.id).then((_) {}, onError: (_) {}));
      }
      _avisar();
    }, onError: (Object e) => debugPrint('CicloCerto: condomínios: $e')));
  }

  bool _visivel(_Condo c) =>
      c.cadastro != null && c.cadastro!['excluido'] != true;

  ResumoCondominio _resumo(_Condo c) {
    final cad = c.cadastro ?? const {};
    final criadoEm = _data(cad['criadoEm']) ?? DateTime(2025);
    final agora = DateTime.now();
    final equipe = c.membros.where((m) => m.ativo).length;
    final pendentes = c.convites.where((v) => v.pendente(agora)).length;
    final m = _motores[c.id];
    final erro = _errosMotor.containsKey(c.id);
    if (m == null) {
      return ResumoCondominio(
        carregando: !erro,
        id: c.id,
        nome: cad['nome'] as String? ?? c.id,
        nomeCurto: cad['nomeCurto'] as String? ?? c.id,
        situacao: SituacaoCondominio.ativo,
        mensagemSuspensao: erro
            ? 'Não foi possível abrir: ${_erro(_errosMotor[c.id]!).mensagem}'
            : null,
        criadoEm: criadoEm,
        chave: c.chave ?? '',
        equipe: equipe,
        convitesPendentes: pendentes,
      );
    }
    final r = resumoDoEstado(m.estado,
        id: c.id,
        criadoEm: criadoEm,
        chave: c.chave ?? '',
        equipe: equipe,
        convitesPendentes: pendentes);
    return c.membrosCarregados ? r : r.comCarregando();
  }

  @override
  Stream<List<ResumoCondominio>> condominios() => _viva(
        () => [
          for (final c in _condos.values.where(_visivel)) _resumo(c),
        ].sortedBy((r) => r.nome),
        ligar: _ligarCadastros,
      );

  /// Nome do condomínio para convites e auditoria.
  String _nome(String id) =>
      _motores[id]?.estado.nome ?? (_condos[id]?.cadastro?['nome'] as String?) ?? id;

  @override
  Future<String> criarCondominio(NovoCondominio dados) => _tentar(() async {
        _exigirDono();
        final codigo = conferirNovoCondominio(dados);
        final d = dados.definicao;
        final jaTem = await Future.wait([
          _db.doc('nuvem/$codigo').get(),
          _cad(codigo).get(),
        ]);
        if (jaTem.any((s) => s.exists)) {
          throw AppErro('JA_EXISTE', 'Já existe um condomínio com o código "$codigo".');
        }
        final chave = NuvemLavanderonRepository.idAleatorio(12);
        // Cadastro e chave primeiro; a fila por último (quem abrir antes
        // disso vê "condomínio não encontrado", nunca um pela metade).
        await (_db.batch()
              ..set(_cad(codigo), {
                'nome': d.nome.trim(),
                'nomeCurto': d.nomeCurto.trim(),
                'ativo': true,
                'criadoEm': DateTime.now().millisecondsSinceEpoch,
                'criadoPor': uid,
              })
              ..set(_db.doc('condominios/$codigo/privado/acesso'), {'chave': chave}))
            .commit();
        await NuvemLavanderonRepository.novaEpoca(_db, codigo, d, autor: uid);
        // A lista vê o cadastro antes da fila existir e pode ter tentado
        // abrir cedo demais: abre de novo, agora com a fila pronta.
        try {
          await _abrindo[codigo];
        } catch (_) {}
        _errosMotor.remove(codigo);
        try {
          await _motor(codigo);
        } catch (_) {}
        await registrar('condominio.criar',
            'Criou ${d.nome} (${qtd(d.apartamentos.length, 'apartamento')}, ${qtd(d.maquinas.length, 'máquina')})',
            condoId: codigo);
        if (dados.sindico != null) {
          await convidar(codigo, dados.sindico!, nomeCondominio: d.nome);
        }
        return codigo;
      });

  @override
  Future<void> atualizarDados(String condoId, DadosCondominio dados) => _tentar(() async {
        final m = await _motor(condoId);
        await m.atualizarDadosPlataforma(dados.nome, dados.nomeCurto);
        await _cad(condoId).update({'nome': dados.nome.trim(), 'nomeCurto': dados.nomeCurto.trim()});
        await registrar('condominio.dados', 'Mudou o nome para ${dados.nome} (${dados.nomeCurto})',
            condoId: condoId);
      });

  @override
  Future<int> impactoSuspensao(String condoId) async =>
      (await _motor(condoId)).impactoFechamento(null);

  @override
  Future<int> mudarSituacao(String condoId, SituacaoCondominio s, {String? mensagem}) =>
      _tentar(() async {
        final m = await _motor(condoId);
        final nome = m.estado.nome;
        switch (s) {
          case SituacaoCondominio.suspenso:
            final n = await m.suspender(mensagem ?? '');
            await registrar('condominio.suspender',
                'Suspendeu $nome: "$mensagem" (${qtd(n, 'reserva cancelada', 'reservas canceladas')})',
                condoId: condoId);
            return n;
          case SituacaoCondominio.ativo:
            await m.reativar();
            await registrar('condominio.reativar', 'Reativou $nome', condoId: condoId);
            return 0;
        }
      });

  @override
  Future<String> trocarChave(String condoId) => _gravando(() async {
        final nova = NuvemLavanderonRepository.idAleatorio(12);
        await _db.doc('condominios/$condoId/privado/acesso').update({'chave': nova});
        _condo(condoId).chave = nova;
        await registrar('condominio.chave',
            'Trocou a chave de acesso de ${_nome(condoId)} (aparelhos antigos precisam do link novo)',
            condoId: condoId);
        _avisar();
        return nova;
      });

  @override
  Future<void> reiniciarFila(String condoId) => _gravando(() async {
        final m = await _motor(condoId);
        final meta = (await _db.doc('nuvem/$condoId').get()).data();
        final epoca = meta?['epoca'] as String?;
        final primeira = epoca == null
            ? null
            : (await _db.doc('nuvem/$condoId/epocas/$epoca/acoes/000000001').get()).data();
        final bruta = (primeira?['dados'] as Map?)?['definicao'];
        if (bruta is! Map) {
          throw const AppErro('NAO_PERMITIDO',
              'Não encontrei a definição deste condomínio. Use a ferramenta do computador.');
        }
        // Fila nova com a definição original, o nome e as faixas de agora.
        final d = DefinicaoCondominio.fromMap(bruta);
        final e = m.estado;
        final nova = DefinicaoCondominio(
          nome: e.nome,
          nomeCurto: e.nomeCurto,
          fusoMinutos: d.fusoMinutos,
          apartamentos: d.apartamentos,
          moradores: d.moradores,
          maquinas: d.maquinas,
          config: d.config,
          travas: e.travas,
          recursos: d.recursos,
          noticias: d.noticias,
          tutoriais: d.tutoriais,
        );
        await registrar('condominio.reiniciar', 'Começou a fila de ${e.nome} do zero',
            condoId: condoId);
        await NuvemLavanderonRepository.novaEpoca(_db, condoId, nova, autor: uid);
      });

  @override
  Future<void> excluirCondominio(String condoId) => _gravando(() async {
        _exigirDono();
        if (condoId == _atual.condoId) {
          throw const AppErro('NAO_PERMITIDO',
              'Este é o condomínio aberto neste aparelho. Abra outro antes de excluir.');
        }
        final nome = _nome(condoId);
        final membros = await _db.collection('condominios/$condoId/membros').get();
        final lote = _db.batch()
          ..update(_cad(condoId), {
            'ativo': false,
            'excluido': true,
            'excluidoEm': DateTime.now().millisecondsSinceEpoch,
          })
          // Sem a chave, nenhum aparelho entra mais.
          ..delete(_db.doc('condominios/$condoId/privado/acesso'));
        for (final d in membros.docs) {
          lote.update(d.reference, {'ativo': false});
        }
        await lote.commit();
        final c = _condos.remove(condoId);
        for (final s in [...?c?.subs]) {
          await s.cancel();
        }
        _motores.remove(condoId)?.dispose();
        await registrar('condominio.excluir',
            'Excluiu $nome (os dados ficam guardados, sem acesso)',
            condoId: condoId);
        _avisar();
      });

  // ---------------------------------------------------------------- Equipe

  static MembroCondominio _membro(String uid, Map<String, dynamic> d) => MembroCondominio(
        uid: uid,
        nome: d['nome'] as String? ?? '',
        email: d['email'] as String? ?? '',
        papel: d['papel'] as String? ?? 'zelador',
        permissoes: {...((d['permissoes'] as List?)?.cast<String>() ?? const [])},
        ativo: d['ativo'] == true,
        desde: _data(d['desde']) ?? _data(d['atualizadoEm']) ?? DateTime(2025),
      );

  static Convite _convite(String condoId, String token, Map<String, dynamic> d) {
    // Gravação pendente: a hora do servidor ainda não chegou.
    final criado = _data(d['criadoEm']) ?? DateTime.now();
    return Convite(
      token: token,
      condoId: condoId,
      email: d['email'] as String? ?? '',
      nome: d['nome'] as String? ?? '',
      papel: d['papel'] as String? ?? 'zelador',
      permissoes: {...((d['permissoes'] as List?)?.cast<String>() ?? const [])},
      criadoEm: criado,
      expiraEm: criado.add(Convite.validade),
      criadoPor: d['criadoPor'] as String? ?? '',
      usadoEm: _data(d['usadoEm']),
      cancelado: d['cancelado'] == true,
    );
  }

  @override
  Stream<List<MembroCondominio>> membros(String condoId) => _viva(
      () => List.of(_condos[condoId]?.membros ?? const <MembroCondominio>[]),
      ligar: () => _vigiar(condoId));

  @override
  Stream<String?> chaveAcesso(String condoId) => _viva(
      () => _condos[condoId]?.chave,
      ligar: () => _vigiar(condoId));

  @override
  Stream<List<Convite>> convites(String condoId) => _viva(
      () => List.of(_condos[condoId]?.convites ?? const <Convite>[]),
      ligar: () => _vigiar(condoId));

  @override
  Future<String> convidar(String condoId, NovoConvite convite,
          {MembroEquipe? por, String? nomeCondominio}) =>
      _gravando(() async {
        if (por != null) {
          final problema = problemaNaConcessao(por, convite.permissoes);
          if (problema != null) throw AppErro('SEM_PERMISSAO', problema);
        }
        final membros = (await _db.collection('condominios/$condoId/membros').get())
            .docs
            .map((d) => _membro(d.id, d.data()));
        final email = conferirConvite(convite, membros: membros);
        final col = _db.collection('condominios/$condoId/convites');
        final lote = _db.batch();
        // Um convite novo para o mesmo e-mail substitui o anterior.
        final agora = DateTime.now();
        for (final v in _condos[condoId]?.convites ?? const <Convite>[]) {
          if (v.email == email && v.pendente(agora)) {
            lote.update(col.doc(v.token), {'cancelado': true});
          }
        }
        final token = NuvemLavanderonRepository.idAleatorio(24);
        lote.set(col.doc(token), {
          'email': email,
          'nome': convite.nome.trim(),
          'papel': convite.papel,
          'permissoes': convite.permissoes.toList()..sort(),
          'criadoEm': FieldValue.serverTimestamp(),
          'criadoPor': por?.nome ?? nomeAutor,
          'criadoPorUid': uid,
          'cancelado': false,
          'condominio': nomeCondominio ?? _nome(condoId),
        });
        await lote.commit();
        await registrar('equipe.convidar',
            'Convidou ${convite.nome.trim()} <$email> como ${rotuloPapel(convite.papel)}',
            condoId: condoId);
        return (await _configAtual()).linkConvite(condoId, token);
      });

  @override
  Future<void> cancelarConvite(String condoId, String token, {MembroEquipe? por}) =>
      _gravando(() async {
        if (por != null && !por.pode(Permissoes.equipeGerenciar)) {
          throw const AppErro('SEM_PERMISSAO', 'Você não tem permissão para cuidar da equipe.');
        }
        final ref = _db.doc('condominios/$condoId/convites/$token');
        final email = (await ref.get()).data()?['email'];
        await ref.update({'cancelado': true});
        await registrar('equipe.cancelarConvite', 'Cancelou o convite de $email',
            condoId: condoId);
      });

  @override
  Future<Convite> lerConvite(String condoId, String token) =>
      lerConviteNa(_db, condoId, token);

  /// Lê o convite (qualquer login, até anônimo, com o token).
  static Future<Convite> lerConviteNa(FirebaseFirestore db, String condoId, String token) =>
      _tentar(() async {
        final s = await db.doc('condominios/$condoId/convites/$token').get();
        final d = s.data();
        if (d == null) {
          throw const AppErro('NAO_ENCONTRADO', 'Convite não encontrado. Peça um link novo.');
        }
        return _convite(condoId, token, d);
      });

  /// Nome do condomínio gravado no convite (quem é convidado ainda não
  /// pode ler o cadastro).
  static Future<String?> nomeNoConvite(FirebaseFirestore db, String condoId, String token) async {
    try {
      final s = await db.doc('condominios/$condoId/convites/$token').get();
      return s.data()?['condominio'] as String?;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<MembroCondominio> aceitarConvite(String condoId, String token,
          {required String email}) =>
      aceitarNa(_db, uid: uid, email: email, condoId: condoId, token: token);

  /// Quem foi convidado (já logado com o e-mail do convite) entra na
  /// equipe: grava o próprio cadastro, marca o convite e registra.
  static Future<MembroCondominio> aceitarNa(
    FirebaseFirestore db, {
    required String uid,
    required String email,
    required String condoId,
    required String token,
  }) =>
      _tentar(() async {
        final ref = db.doc('condominios/$condoId/convites/$token');
        final d = (await ref.get()).data();
        if (d == null) {
          throw const AppErro('NAO_ENCONTRADO', 'Convite não encontrado. Peça um link novo.');
        }
        final v = _convite(condoId, token, d);
        final agora = DateTime.now();
        if (!v.pendente(agora)) {
          throw AppErro('CONVITE_INVALIDO',
              'Este convite está ${v.situacao(agora).toLowerCase()}. Peça um link novo.');
        }
        if (email.trim().toLowerCase() != v.email) {
          throw const AppErro('CONVITE_INVALIDO',
              'Este convite é para outro e-mail. Entre com o e-mail que recebeu o convite.');
        }
        await (db.batch()
              ..set(db.doc('condominios/$condoId/membros/$uid'), {
                'nome': d['nome'],
                'email': d['email'],
                'papel': d['papel'],
                // A mesma lista do convite, na mesma ordem (as regras comparam).
                'permissoes': d['permissoes'],
                'ativo': true,
                'desde': FieldValue.serverTimestamp(),
                'convite': token,
              })
              ..update(ref, {'usadoEm': FieldValue.serverTimestamp(), 'usadoPor': uid})
              ..set(db.collection('plataforma/geral/auditoria').doc(), {
                'quando': FieldValue.serverTimestamp(),
                'autor': v.nome,
                'autorUid': uid,
                'acao': 'equipe.aceitar',
                'detalhe': '${v.nome} aceitou o convite (${rotuloPapel(v.papel)})',
                'condoId': condoId,
              }))
            .commit();
        return MembroCondominio(
          uid: uid,
          nome: v.nome,
          email: v.email,
          papel: v.papel,
          permissoes: v.permissoes,
          desde: agora,
        );
      });

  @override
  Future<void> atualizarMembro(String condoId, String uidMembro,
          {Set<String>? permissoes, bool? ativo, String? papel, MembroEquipe? por}) =>
      _gravando(() async {
        final ref = _db.doc('condominios/$condoId/membros/$uidMembro');
        final d = (await ref.get()).data();
        if (d == null) throw const AppErro('NAO_ENCONTRADO', 'Pessoa não encontrada.');
        final m = _membro(uidMembro, d);
        if (por != null) {
          if (por.uid == uidMembro) {
            throw const AppErro('SEM_PERMISSAO',
                'Você não pode mudar as suas próprias permissões. Peça ao suporte.');
          }
          final problema = problemaNaConcessao(por, {...?permissoes, ...m.permissoes});
          if (problema != null) throw AppErro('SEM_PERMISSAO', problema);
        }
        await ref.update({
          if (permissoes != null) 'permissoes': permissoes.toList()..sort(),
          'ativo': ?ativo,
          'papel': ?papel,
          'atualizadoEm': DateTime.now().millisecondsSinceEpoch,
          'atualizadoPor': uid,
        });
        await registrar(
            'equipe.atualizar',
            ativo == false
                ? 'Desligou ${m.nome} da equipe'
                : ativo == true
                    ? 'Religou ${m.nome} à equipe'
                    : 'Mudou as permissões de ${m.nome}',
            condoId: condoId);
      });

  // ------------------------------------------------------ Tarefas em massa

  /// Abre a fila de todos os condomínios visíveis (as tarefas leem o
  /// estado de cada um).
  Future<List<CondoAberto>> _todosAbertos() async {
    _ligarCadastros();
    // Primeira vez: espera a lista de condomínios chegar.
    for (var i = 0; i < 50 && !_condos.values.any(_visivel); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    final ids = _condos.values.where(_visivel).map((c) => c.id).toList();
    final abertos = <CondoAberto>[];
    for (final id in ids) {
      try {
        await _motor(id);
        abertos.add(_aberto(id)!);
      } catch (_) {
        // Fica de fora da prévia; aparece com o erro na lista.
      }
    }
    return abertos;
  }

  CollectionReference<Map<String, dynamic>> get _tarefasRef =>
      _db.collection('plataforma/geral/tarefas');

  @override
  Future<PreviaTarefa> prever(PedidoTarefa pedido) => _tentar(() async {
        _exigirDono();
        return PreviaTarefa(pedido, itensDaTarefa(pedido, await _todosAbertos()));
      });

  @override
  Future<String> executar(PedidoTarefa pedido) => _gravando(() async {
        _exigirDono();
        final previa = itensDaTarefa(pedido, await _todosAbertos());
        final ref = _tarefasRef.doc();
        final criadaEm = DateTime.now();
        await ref.set({
          'pedido': _pedidoParaMapa(pedido),
          'itens': [for (final i in previa) _itemParaMapa(i)],
          'andamento': AndamentoTarefa.executando.name,
          'criadaEm': criadaEm.millisecondsSinceEpoch,
          'autor': nomeAutor,
          'antes': <String, Object?>{},
        });
        Map<String, Object?> antesMapa(Map<String, Object?> a) =>
            {for (final e in a.entries) e.key: _antesParaMapa(pedido, e.value)};
        final r = await executarTarefa(pedido, previa, _aberto,
            aoAvancar: (itens, antes) => ref.update({
                  'itens': [for (final i in itens) _itemParaMapa(i)],
                  'antes': antesMapa(antes),
                }));
        await ref.update({
          'itens': [for (final i in r.itens) _itemParaMapa(i)],
          'antes': antesMapa(r.antes),
          'andamento': AndamentoTarefa.concluida.name,
        });
        _antes[ref.id] = r.antes;
        final aplicados = r.itens.where((i) => i.aplicado).length;
        final previstos = r.itens
            .where((i) => i.aplicado || i.situacao == SituacaoItem.erro)
            .length;
        await registrar('tarefa.executar',
            '${pedido.descricao}: $aplicados de ${qtd(previstos, 'condomínio')} (${pedido.escopo.rotulo.toLowerCase()})');
        return ref.id;
      });

  void _ligarGeral() {
    if (_geralLigado) return;
    _geralLigado = true;
    void erro(Object e) => debugPrint('CicloCerto: plataforma/geral: $e');
    _subs.add(_geral.snapshots().listen((s) {
      _config = ConfigPlataforma.fromMap(s.data());
      _avisar();
    }, onError: erro));
    if (!plataforma) return;
    _subs.add(_tarefasRef.orderBy('criadaEm', descending: true).limit(50).snapshots().listen((q) {
      _tarefas = [
        for (final d in q.docs) ?_semErro(() => _tarefaDe(d.id, d.data())),
      ];
      _avisar();
    }, onError: erro));
    _subs.add(_db.collection('plataforma/geral/modelos').snapshots().listen((q) {
      _modelos = [
        for (final d in q.docs) ?_semErro(() => _modeloDe(d.id, d.data())),
      ];
      _avisar();
    }, onError: erro));
  }

  @override
  Stream<List<TarefaEmMassa>> tarefas() => _viva(() => List.of(_tarefas), ligar: _ligarGeral);

  @override
  Stream<TarefaEmMassa> acompanhar(String tarefaId) => _viva(() {
        final t = _tarefas.firstWhereOrNull((t) => t.id == tarefaId);
        if (t == null) throw const AppErro('CARREGANDO', 'Carregando a tarefa…');
        return t;
      }, ligar: _ligarGeral);

  @override
  Future<String> desfazer(String tarefaId) => _gravando(() async {
        _exigirDono();
        final ref = _tarefasRef.doc(tarefaId);
        final d = (await ref.get()).data();
        if (d == null) throw const AppErro('NAO_ENCONTRADO', 'Tarefa não encontrada.');
        final t = _tarefaDe(tarefaId, d);
        if (!t.podeDesfazer) {
          throw const AppErro('NAO_PERMITIDO', 'Esta tarefa não pode ser desfeita.');
        }
        final antes = _antes[tarefaId] ??
            {
              for (final e in ((d['antes'] as Map?) ?? const {}).entries)
                e.key as String: _antesDeMapa(t.pedido, e.value),
            };
        final ids = t.itens.where((i) => i.aplicado).map((i) => i.condoId);
        for (final id in ids) {
          try {
            await _motor(id);
          } catch (_) {}
        }
        final itens = await desfazerItens(t, antes, _aberto);
        await ref.update({
          'itens': [for (final i in itens) _itemParaMapa(i)],
          'andamento': AndamentoTarefa.desfeita.name,
        });
        await registrar('tarefa.desfazer', 'Desfez: ${t.pedido.descricao}');
        return tarefaId;
      });

  // Gravação das tarefas -------------------------------------------------

  static Map<String, dynamic> _pedidoParaMapa(PedidoTarefa p) => {
        'tipo': p.tipo.name,
        'campo': ?p.campo,
        'valor': ?p.valor,
        if (p.faixa != null) 'faixa': p.faixa!.toMap(),
        'titulo': ?p.titulo,
        'corpo': ?p.corpo,
        'escopo': p.escopo.name,
        'condominios': p.condominios.toList()..sort(),
      };

  static PedidoTarefa _pedidoDe(Map d) => PedidoTarefa(
        tipo: TipoTarefa.values.byName(d['tipo'] as String),
        campo: d['campo'] as String?,
        valor: (d['valor'] as num?)?.toInt(),
        faixa: d['faixa'] is Map ? FaixaRegra.fromMap(d['faixa'] as Map) : null,
        titulo: d['titulo'] as String?,
        corpo: d['corpo'] as String?,
        escopo: EscopoTarefa.values.byName(d['escopo'] as String? ?? 'todos'),
        condominios: {...((d['condominios'] as List?)?.cast<String>() ?? const [])},
      );

  static Map<String, dynamic> _itemParaMapa(ItemTarefa i) => {
        'condoId': i.condoId,
        'nome': i.nome,
        'situacao': i.situacao.name,
        'antes': ?i.antes,
        'depois': ?i.depois,
        'mensagem': ?i.mensagem,
        'aplicado': i.aplicado,
      };

  static ItemTarefa _itemDe(Map d) => ItemTarefa(
        condoId: d['condoId'] as String,
        nome: d['nome'] as String? ?? '',
        situacao: SituacaoItem.values.byName(d['situacao'] as String),
        antes: d['antes'] as String?,
        depois: d['depois'] as String?,
        mensagem: d['mensagem'] as String?,
        aplicado: d['aplicado'] == true,
      );

  static Object? _antesParaMapa(PedidoTarefa p, Object? v) => switch (p.tipo) {
        TipoTarefa.trava => (v as FaixaRegra?)?.toMap(),
        _ => v,
      };

  static Object? _antesDeMapa(PedidoTarefa p, Object? v) => switch (p.tipo) {
        TipoTarefa.trava => v is Map ? FaixaRegra.fromMap(v) : null,
        TipoTarefa.regra => (v as num?)?.toInt(),
        TipoTarefa.comunicado => null,
      };

  static TarefaEmMassa _tarefaDe(String id, Map<String, dynamic> d) {
    final criadaEm = _data(d['criadaEm']) ?? DateTime.now();
    var andamento = AndamentoTarefa.values.byName(d['andamento'] as String? ?? 'concluida');
    // O aparelho que executava fechou no meio: vale o que foi gravado
    // (e o que foi aplicado pode ser desfeito).
    if (andamento == AndamentoTarefa.executando &&
        DateTime.now().difference(criadaEm) > const Duration(minutes: 15)) {
      andamento = AndamentoTarefa.concluida;
    }
    return TarefaEmMassa(
      id: id,
      pedido: _pedidoDe(d['pedido'] as Map),
      itens: [for (final i in (d['itens'] as List? ?? const [])) _itemDe(i as Map)],
      andamento: andamento,
      criadaEm: criadaEm,
      autor: d['autor'] as String? ?? '',
    );
  }

  // ------------------------------------------------------- Modelos e mais

  static const _modeloPadrao = ModeloRegras(
    id: 'padrao',
    nome: 'Padrão CicloCerto',
    descricao: 'As regras que funcionam na maioria dos prédios.',
    padrao: true,
  );

  static ModeloRegras _modeloDe(String id, Map<String, dynamic> d) => ModeloRegras(
        id: id,
        nome: d['nome'] as String? ?? id,
        descricao: d['descricao'] as String? ?? '',
        config: d['config'] is Map
            ? ConfigRegras.fromMap(Map<String, dynamic>.from(d['config'] as Map))
            : const ConfigRegras(),
        travas: d['travas'] is Map ? TravasRegras.fromMap(d['travas']) : TravasRegras.padrao,
        padrao: d['padrao'] == true,
      );

  @override
  Stream<List<ModeloRegras>> modelos() => _viva(
      () => [
            if (!_modelos.any((m) => m.padrao)) _modeloPadrao,
            ..._modelos.sortedBy<num>((m) => m.padrao ? 0 : 1),
          ],
      ligar: _ligarGeral);

  @override
  Future<void> salvarModelo(ModeloRegras modelo) => _gravando(() async {
        _exigirDono();
        if (modelo.nome.trim().isEmpty) {
          throw const AppErro('NAO_PERMITIDO', 'Dê um nome ao modelo.');
        }
        final col = _db.collection('plataforma/geral/modelos');
        final ref = modelo.id.isEmpty ? col.doc() : col.doc(modelo.id);
        await ref.set({
          'nome': modelo.nome.trim(),
          'descricao': modelo.descricao,
          'config': modelo.config.toMap(),
          'travas': modelo.travas.toMap(),
          'padrao': modelo.padrao,
        });
        await registrar('modelo.salvar', 'Salvou o modelo "${modelo.nome.trim()}"');
      });

  @override
  Future<void> apagarModelo(String id) => _gravando(() async {
        _exigirDono();
        final m = _modelos.firstWhereOrNull((m) => m.id == id);
        if (id == _modeloPadrao.id || (m?.padrao ?? false)) {
          throw const AppErro('NAO_PERMITIDO', 'O modelo padrão não pode ser apagado.');
        }
        await _db.doc('plataforma/geral/modelos/$id').delete();
        await registrar('modelo.apagar', 'Apagou o modelo "${m?.nome ?? id}"');
      });

  void _ligarAuditoria() {
    if (_auditoriaLigada || !plataforma) return;
    _auditoriaLigada = true;
    _subs.add(_db
        .collection('plataforma/geral/auditoria')
        .orderBy('quando', descending: true)
        .limit(300)
        .snapshots()
        .listen((q) {
      _auditoria = [
        for (final d in q.docs)
          RegistroAuditoria(
            id: d.id,
            quando: _data(d.data()['quando']) ?? DateTime.now(),
            autor: d.data()['autor'] as String? ?? '',
            acao: d.data()['acao'] as String? ?? '',
            detalhe: d.data()['detalhe'] as String? ?? '',
            condoId: d.data()['condoId'] as String?,
          ),
      ];
      _avisar();
    }, onError: (Object e) => debugPrint('CicloCerto: auditoria: $e')));
  }

  @override
  Stream<List<RegistroAuditoria>> auditoria({String? condoId}) => _viva(
      () => [
            for (final r in _auditoria)
              if (condoId == null || r.condoId == condoId) r,
          ],
      ligar: _ligarAuditoria);

  @override
  Future<void> registrar(String acao, String detalhe, {String? condoId}) async {
    try {
      await _db.collection('plataforma/geral/auditoria').add({
        'quando': FieldValue.serverTimestamp(),
        'autor': nomeAutor,
        'autorUid': uid,
        'acao': acao,
        'detalhe': detalhe,
        'condoId': ?condoId,
      });
    } catch (e) {
      // O que foi feito já foi gravado; o registro não desfaz nada.
      debugPrint('CicloCerto: auditoria não gravada ($acao): $e');
    }
  }

  Future<ConfigPlataforma> _configAtual() async {
    if (_geralLigado) return _config;
    try {
      return _config = ConfigPlataforma.fromMap((await _geral.get()).data());
    } catch (_) {
      return _config;
    }
  }

  @override
  Stream<ConfigPlataforma> config() => _viva(() => _config, ligar: _ligarGeral);

  @override
  Future<void> atualizarConfig(ConfigPlataforma config) => _gravando(() async {
        _exigirDono();
        if (!RegExp(r'^https?://').hasMatch(config.enderecoSite.trim())) {
          throw const AppErro('NAO_PERMITIDO', 'O endereço do site começa com https://');
        }
        await _geral.set({
          'enderecoSite': config.enderecoSite.trim(),
          'whatsappSuporte': config.whatsappSuporte.trim(),
          'emailSuporte': config.emailSuporte.trim(),
          'versaoMinima': config.versaoMinima.trim(),
          'avisoGeral': config.avisoGeral.trim(),
        }, SetOptions(merge: true));
        await registrar('plataforma.config', 'Mudou a configuração da plataforma');
      });
}
