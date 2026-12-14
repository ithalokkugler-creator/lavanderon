import 'dart:async';
import 'dart:math';

import 'package:collection/collection.dart';

import '../../core/texto.dart';
import '../../domain/app_erro.dart';
import '../../domain/lavanderon_repository.dart';
import '../../domain/models/models.dart';
import '../../domain/plataforma_repository.dart';
import 'demo_lavanderon_repository.dart';
import 'plataforma_comum.dart';
import 'seed_definicao.dart';

/// Cria o motor de um condomínio: `null` = o Vision fictício da
/// demonstração; senão, a partir da definição.
typedef FabricaMotor = DemoLavanderonRepository Function(
    DefinicaoCondominio? definicao);

class _Condo {
  _Condo({
    required this.id,
    required this.motor,
    required this.definicao,
    required this.chave,
    required this.criadoEm,
  });
  final String id;
  DemoLavanderonRepository motor;

  /// `null` = demonstração (o Vision fictício).
  DefinicaoCondominio? definicao;
  String chave;
  final DateTime criadoEm;
  StreamSubscription<void>? escuta;
  final List<MembroCondominio> membros = [];
  final List<Convite> convites = [];
}

/// A Área da Plataforma em memória (item 1.1): três condomínios de
/// exemplo, cada um com o seu motor de verdade (o mesmo da demonstração).
/// O Vision é o condomínio aberto no app.
class DemoPlataformaRepository implements PlataformaRepository {
  DemoPlataformaRepository({
    FabricaMotor? fabrica,
    DateTime Function()? agora,
    bool exemplos = true,
    this.autor = 'Você (dono)',
  })  : _fabrica = fabrica ??
            ((d) => d == null
                ? DemoLavanderonRepository()
                : DemoLavanderonRepository(definicao: d)),
        _agora = agora ?? DateTime.now {
    if (exemplos) _semear();
  }

  final FabricaMotor _fabrica;
  final DateTime Function() _agora;

  /// Nome gravado na auditoria.
  final String autor;

  final Map<String, _Condo> _condos = {};
  final List<TarefaEmMassa> _tarefas = [];

  /// Valor de antes de cada condomínio em cada tarefa (para desfazer).
  final Map<String, Map<String, Object?>> _antes = {};
  final List<RegistroAuditoria> _auditoria = [];
  final List<ModeloRegras> _modelos = [
    const ModeloRegras(
      id: 'padrao',
      nome: 'Padrão CicloCerto',
      descricao: 'As regras que funcionam na maioria dos prédios.',
      padrao: true,
    ),
    const ModeloRegras(
      id: 'concorrido',
      nome: 'Prédio grande, poucas máquinas',
      descricao: 'Menos lavagens por apartamento e reservas mais curtas.',
      config: ConfigRegras(
        lavagensDia: 1,
        secagensDia: 1,
        lavagensSemana: 4,
        secagensSemana: 4,
        futurasMax: 3,
        antecedenciaDias: 5,
        duracaoMaxMin: 120,
        toleranciaMin: 10,
      ),
    ),
  ];
  ConfigPlataforma _config = const ConfigPlataforma(
    whatsappSuporte: '(11) 90000-0000',
    emailSuporte: 'suporte@ciclocerto.app',
  );

  final StreamController<void> _mudou = StreamController<void>.broadcast();
  final _aleatorio = Random.secure();
  int _seq = 0;

  void dispose() {
    for (final c in _condos.values) {
      c.escuta?.cancel();
      c.motor.dispose();
    }
    _mudou.close();
  }

  void _avisar() {
    if (!_mudou.isClosed) _mudou.add(null);
  }

  Stream<T> _viva<T>(T Function() calc) {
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
        emitir();
        sub = _mudou.stream.listen((_) => emitir());
      },
      onCancel: () => sub?.cancel(),
    );
    return c.stream;
  }

  String _id(String prefixo) => '$prefixo${++_seq}';

  String _token(int n) {
    const letras = 'abcdefghjkmnpqrstuvwxyz23456789';
    return List.generate(n, (_) => letras[_aleatorio.nextInt(letras.length)])
        .join();
  }

  _Condo _condo(String id) {
    final c = _condos[id];
    if (c == null) {
      throw const AppErro('NAO_ENCONTRADO', 'Condomínio não encontrado.');
    }
    return c;
  }

  void _registrar(String acao, String detalhe, {String? condoId}) {
    _auditoria.add(RegistroAuditoria(
      id: _id('a'),
      quando: _agora(),
      autor: autor,
      acao: acao,
      detalhe: detalhe,
      condoId: condoId,
    ));
  }

  _Condo _adicionar(String id, DefinicaoCondominio? d,
      {DateTime? criadoEm, String? chave}) {
    final c = _Condo(
      id: id,
      motor: _fabrica(d),
      definicao: d,
      chave: chave ?? _token(20),
      criadoEm: criadoEm ?? _agora(),
    );
    c.escuta = c.motor.estado.mudancas.stream.listen((_) => _avisar());
    c.motor.fonteGeral = config;
    _condos[id] = c;
    return c;
  }

  // ------------------------------------------------------ Dados de exemplo

  void _semear() {
    final agora = _agora();
    final vision = _adicionar('vision', null,
        criadoEm: agora.subtract(const Duration(days: 120)),
        chave: 'demo-vision');
    vision.membros.addAll([
      MembroCondominio(
        uid: 'u-roberto',
        nome: 'Roberto',
        email: 'roberto.sindico@exemplo.com',
        papel: 'sindico',
        permissoes: Permissoes.sindico,
        desde: agora.subtract(const Duration(days: 118)),
      ),
      MembroCondominio(
        uid: 'u-sonia',
        nome: 'Sônia',
        email: 'sonia.zeladoria@exemplo.com',
        papel: 'zelador',
        permissoes: Permissoes.zelador,
        desde: agora.subtract(const Duration(days: 90)),
      ),
    ]);

    final aurora = _adicionar(
      'aurora',
      definicaoNova(
        nome: 'Residencial Aurora',
        nomeCurto: 'Aurora',
        apartamentos: gerarApartamentos(
            blocos: ['A', 'B'], andarDe: 1, andarAte: 8, finalDe: 1, finalAte: 4),
        maquinas: gerarMaquinas(lavadoras: 3, secadoras: 2),
        moradores: const [
          Morador(id: '', aptoId: 'A-101', nome: 'Lúcia'),
          Morador(id: '', aptoId: 'A-204', nome: 'Paulo'),
          Morador(id: '', aptoId: 'B-302', nome: 'Renata'),
          Morador(id: '', aptoId: 'B-801', nome: 'Jorge'),
        ],
        agora: agora,
      ),
      criadoEm: agora.subtract(const Duration(days: 30)),
    );
    // A síndica do Aurora deu mais tempo para confirmar.
    unawaited(aurora.motor.atualizarConfig(
        const ConfigRegras().copyWith(toleranciaMin: 20)));
    aurora.membros.add(MembroCondominio(
      uid: 'u-lucia',
      nome: 'Lúcia',
      email: 'lucia.aurora@exemplo.com',
      papel: 'sindico',
      permissoes: Permissoes.sindico,
      desde: agora.subtract(const Duration(days: 29)),
    ));
    aurora.convites.add(Convite(
      token: _token(24),
      condoId: 'aurora',
      email: 'carlos.zelador@exemplo.com',
      nome: 'Carlos',
      papel: 'zelador',
      permissoes: Permissoes.zelador,
      criadoEm: agora.subtract(const Duration(days: 2)),
      expiraEm: agora.add(Convite.validade - const Duration(days: 2)),
      criadoPor: 'Lúcia',
    ));

    final jardins = _adicionar(
      'jardins',
      definicaoNova(
        nome: 'Edifício Jardins',
        nomeCurto: 'Jardins',
        apartamentos: gerarApartamentos(
            andarDe: 1, andarAte: 10, finalDe: 1, finalAte: 2),
        maquinas: gerarMaquinas(lavadoras: 2, secadoras: 2),
        agora: agora,
      ),
      criadoEm: agora.subtract(const Duration(days: 60)),
    );
    unawaited(jardins.motor.suspender(
        'Lavanderia suspensa. Fale com a administração do condomínio.'));

    _auditoria.addAll([
      RegistroAuditoria(
          id: _id('a'),
          quando: agora.subtract(const Duration(days: 120)),
          autor: autor,
          acao: 'condominio.criar',
          detalhe: 'Criou o Condomínio Vision',
          condoId: 'vision'),
      RegistroAuditoria(
          id: _id('a'),
          quando: agora.subtract(const Duration(days: 60)),
          autor: autor,
          acao: 'condominio.criar',
          detalhe: 'Criou o Edifício Jardins',
          condoId: 'jardins'),
      RegistroAuditoria(
          id: _id('a'),
          quando: agora.subtract(const Duration(days: 30)),
          autor: autor,
          acao: 'condominio.criar',
          detalhe: 'Criou o Residencial Aurora',
          condoId: 'aurora'),
      RegistroAuditoria(
          id: _id('a'),
          quando: agora.subtract(const Duration(days: 3)),
          autor: autor,
          acao: 'condominio.suspender',
          detalhe: 'Suspendeu o Edifício Jardins (pagamento pendente)',
          condoId: 'jardins'),
    ]);
  }

  // ---------------------------------------------------------- Condomínios

  ResumoCondominio _resumo(_Condo c) {
    final momento = _agora();
    return resumoDoEstado(
      c.motor.estado,
      id: c.id,
      criadoEm: c.criadoEm,
      chave: c.chave,
      equipe: c.membros.where((m) => m.ativo).length,
      convitesPendentes: c.convites.where((v) => v.pendente(momento)).length,
    );
  }

  @override
  Stream<List<ResumoCondominio>> condominios() => _viva(() => [
        for (final c in _condos.values.sortedBy((c) => c.motor.estado.nome))
          _resumo(c),
      ]);

  @override
  LavanderonRepository motor(String condoId) => _condo(condoId).motor;

  @override
  Future<void> prepararMotor(String condoId) async => _condo(condoId);

  @override
  Future<String> criarCondominio(NovoCondominio dados) async {
    final codigo = conferirNovoCondominio(dados);
    if (_condos.containsKey(codigo)) {
      throw AppErro('JA_EXISTE', 'Já existe um condomínio com o código "$codigo".');
    }
    final d = dados.definicao;
    _adicionar(codigo, d);
    _registrar('condominio.criar',
        'Criou ${d.nome} (${qtd(d.apartamentos.length, 'apartamento')}, ${qtd(d.maquinas.length, 'máquina')})',
        condoId: codigo);
    if (dados.sindico != null) {
      _criarConvite(codigo, dados.sindico!, autor);
    }
    _avisar();
    return codigo;
  }

  @override
  Future<void> atualizarDados(String condoId, DadosCondominio dados) async {
    final c = _condo(condoId);
    await c.motor.atualizarDadosPlataforma(dados.nome, dados.nomeCurto);
    _registrar('condominio.dados', 'Mudou o nome para ${dados.nome} (${dados.nomeCurto})',
        condoId: condoId);
    _avisar();
  }

  @override
  Future<int> impactoSuspensao(String condoId) =>
      _condo(condoId).motor.impactoFechamento(null);

  @override
  Future<int> mudarSituacao(String condoId, SituacaoCondominio s,
      {String? mensagem}) async {
    final c = _condo(condoId);
    var canceladas = 0;
    switch (s) {
      case SituacaoCondominio.suspenso:
        canceladas = await c.motor.suspender(mensagem ?? '');
        _registrar('condominio.suspender',
            'Suspendeu ${c.motor.estado.nome}: "$mensagem" (${qtd(canceladas, 'reserva cancelada', 'reservas canceladas')})',
            condoId: condoId);
      case SituacaoCondominio.ativo:
        await c.motor.reativar();
        _registrar('condominio.reativar', 'Reativou ${c.motor.estado.nome}',
            condoId: condoId);
    }
    _avisar();
    return canceladas;
  }

  @override
  Future<String> trocarChave(String condoId) async {
    final c = _condo(condoId);
    c.chave = _token(20);
    _registrar('condominio.chave',
        'Trocou a chave de acesso de ${c.motor.estado.nome} (aparelhos antigos precisam do link novo)',
        condoId: condoId);
    _avisar();
    return c.chave;
  }

  @override
  Future<void> reiniciarFila(String condoId) async {
    final c = _condo(condoId);
    final nome = c.motor.estado.nome;
    if (c.definicao == null) {
      c.motor.restaurar();
    } else {
      // Fila nova com a definição de agora (o nome pode ter mudado).
      final d = c.definicao!;
      final nova = DefinicaoCondominio(
        nome: c.motor.estado.nome,
        nomeCurto: c.motor.estado.nomeCurto,
        fusoMinutos: d.fusoMinutos,
        apartamentos: d.apartamentos,
        moradores: d.moradores,
        maquinas: d.maquinas,
        config: d.config,
        travas: c.motor.estado.travas,
        recursos: d.recursos,
        noticias: d.noticias,
        tutoriais: d.tutoriais,
      );
      c.escuta?.cancel();
      c.motor.dispose();
      c.definicao = nova;
      c.motor = _fabrica(nova);
      c.escuta = c.motor.estado.mudancas.stream.listen((_) => _avisar());
      c.motor.fonteGeral = config;
    }
    _registrar('condominio.reiniciar', 'Começou a fila de $nome do zero',
        condoId: condoId);
    _avisar();
  }

  @override
  Future<void> excluirCondominio(String condoId) async {
    final c = _condo(condoId);
    if (c.definicao == null) {
      throw const AppErro('NAO_PERMITIDO',
          'O condomínio da demonstração não pode ser excluído.');
    }
    c.escuta?.cancel();
    c.motor.dispose();
    _condos.remove(condoId);
    _registrar('condominio.excluir', 'Excluiu ${c.motor.estado.nome}',
        condoId: condoId);
    _avisar();
  }

  // ---------------------------------------------------------------- Equipe

  @override
  Stream<List<MembroCondominio>> membros(String condoId) => _viva(() => [
        ...?_condos[condoId]?.membros.sortedBy<num>((m) => m.ativo ? 0 : 1),
      ]);

  @override
  Stream<String?> chaveAcesso(String condoId) =>
      _viva(() => _condos[condoId]?.chave);

  @override
  Stream<List<Convite>> convites(String condoId) => _viva(() => [
        ...?_condos[condoId]
            ?.convites
            .sortedBy<num>((v) => -v.criadoEm.millisecondsSinceEpoch),
      ]);

  Convite _criarConvite(String condoId, NovoConvite n, String quem) {
    final c = _condo(condoId);
    final email = conferirConvite(n, membros: c.membros);
    final agora = _agora();
    // Um convite novo para o mesmo e-mail substitui o anterior.
    for (var i = 0; i < c.convites.length; i++) {
      final v = c.convites[i];
      if (v.email == email && v.pendente(agora)) {
        c.convites[i] = v.copyWith(cancelado: true);
      }
    }
    final convite = Convite(
      token: _token(24),
      condoId: condoId,
      email: email,
      nome: n.nome.trim(),
      papel: n.papel,
      permissoes: n.permissoes,
      criadoEm: agora,
      expiraEm: agora.add(Convite.validade),
      criadoPor: quem,
    );
    c.convites.add(convite);
    _registrar('equipe.convidar',
        'Convidou ${convite.nome} <$email> como ${rotuloPapel(n.papel)}',
        condoId: condoId);
    return convite;
  }

  @override
  Future<String> convidar(String condoId, NovoConvite convite,
      {MembroEquipe? por}) async {
    if (por != null) {
      final problema = problemaNaConcessao(por, convite.permissoes);
      if (problema != null) throw AppErro('SEM_PERMISSAO', problema);
    }
    final v = _criarConvite(condoId, convite, por?.nome ?? autor);
    _avisar();
    return _config.linkConvite(condoId, v.token);
  }

  @override
  Future<void> cancelarConvite(String condoId, String token,
      {MembroEquipe? por}) async {
    if (por != null && !por.pode(Permissoes.equipeGerenciar)) {
      throw const AppErro('SEM_PERMISSAO', 'Você não tem permissão para cuidar da equipe.');
    }
    final c = _condo(condoId);
    final i = c.convites.indexWhere((v) => v.token == token);
    if (i < 0) throw const AppErro('NAO_ENCONTRADO', 'Convite não encontrado.');
    c.convites[i] = c.convites[i].copyWith(cancelado: true);
    _registrar('equipe.cancelarConvite', 'Cancelou o convite de ${c.convites[i].email}',
        condoId: condoId);
    _avisar();
  }

  @override
  Future<Convite> lerConvite(String condoId, String token) async {
    final v = _condos[condoId]?.convites.firstWhereOrNull((v) => v.token == token);
    if (v == null) {
      throw const AppErro('NAO_ENCONTRADO', 'Convite não encontrado. Peça um link novo.');
    }
    return v;
  }

  @override
  Future<MembroCondominio> aceitarConvite(String condoId, String token,
      {required String email}) async {
    final c = _condo(condoId);
    final i = c.convites.indexWhere((v) => v.token == token);
    if (i < 0) {
      throw const AppErro('NAO_ENCONTRADO', 'Convite não encontrado. Peça um link novo.');
    }
    final v = c.convites[i];
    final agora = _agora();
    if (!v.pendente(agora)) {
      throw AppErro('CONVITE_INVALIDO',
          'Este convite está ${v.situacao(agora).toLowerCase()}. Peça um link novo.');
    }
    if (email.trim().toLowerCase() != v.email) {
      throw const AppErro('CONVITE_INVALIDO',
          'Este convite é para outro e-mail. Entre com o e-mail que recebeu o convite.');
    }
    c.convites[i] = v.copyWith(usadoEm: agora);
    final m = MembroCondominio(
      uid: _id('u'),
      nome: v.nome,
      email: v.email,
      papel: v.papel,
      permissoes: v.permissoes,
      desde: agora,
    );
    c.membros.add(m);
    _auditoria.add(RegistroAuditoria(
      id: _id('a'),
      quando: agora,
      autor: v.nome,
      acao: 'equipe.aceitar',
      detalhe: '${v.nome} aceitou o convite (${rotuloPapel(v.papel)})',
      condoId: condoId,
    ));
    _avisar();
    return m;
  }

  @override
  Future<void> atualizarMembro(String condoId, String uid,
      {Set<String>? permissoes,
      bool? ativo,
      String? papel,
      MembroEquipe? por}) async {
    final c = _condo(condoId);
    final i = c.membros.indexWhere((m) => m.uid == uid);
    if (i < 0) throw const AppErro('NAO_ENCONTRADO', 'Pessoa não encontrada.');
    final m = c.membros[i];
    if (por != null) {
      if (por.uid == uid) {
        throw const AppErro('SEM_PERMISSAO',
            'Você não pode mudar as suas próprias permissões. Peça ao suporte.');
      }
      final problema = problemaNaConcessao(por, {...?permissoes, ...m.permissoes});
      if (problema != null) throw AppErro('SEM_PERMISSAO', problema);
    }
    c.membros[i] = m.copyWith(permissoes: permissoes, ativo: ativo, papel: papel);
    _registrar(
        'equipe.atualizar',
        ativo == false
            ? 'Desligou ${m.nome} da equipe'
            : ativo == true
                ? 'Religou ${m.nome} à equipe'
                : 'Mudou as permissões de ${m.nome}',
        condoId: condoId);
    _avisar();
  }

  // ------------------------------------------------------ Tarefas em massa

  CondoAberto? _aberto(String id) {
    final c = _condos[id];
    return c == null ? null : (id: c.id, motor: c.motor, estado: c.motor.estado);
  }

  Iterable<CondoAberto> get _abertos => _condos.keys.map((id) => _aberto(id)!);

  @override
  Future<PreviaTarefa> prever(PedidoTarefa pedido) async =>
      PreviaTarefa(pedido, itensDaTarefa(pedido, _abertos));

  @override
  Future<String> executar(PedidoTarefa pedido) async {
    final previa = itensDaTarefa(pedido, _abertos);
    final id = _id('t');
    final r = await executarTarefa(pedido, previa, _aberto);
    _antes[id] = r.antes;
    final tarefa = TarefaEmMassa(
      id: id,
      pedido: pedido,
      itens: r.itens,
      andamento: AndamentoTarefa.concluida,
      criadaEm: _agora(),
      autor: autor,
    );
    _tarefas.add(tarefa);
    _registrar('tarefa.executar',
        '${pedido.descricao}: ${tarefa.aplicados} de ${qtd(tarefa.previstos, 'condomínio')} (${pedido.escopo.rotulo.toLowerCase()})');
    _avisar();
    return id;
  }

  @override
  Stream<List<TarefaEmMassa>> tarefas() =>
      _viva(() => _tarefas.reversed.toList());

  @override
  Stream<TarefaEmMassa> acompanhar(String tarefaId) => _viva(() {
        final t = _tarefas.firstWhereOrNull((t) => t.id == tarefaId);
        if (t == null) {
          throw const AppErro('NAO_ENCONTRADO', 'Tarefa não encontrada.');
        }
        return t;
      });

  @override
  Future<String> desfazer(String tarefaId) async {
    final i = _tarefas.indexWhere((t) => t.id == tarefaId);
    if (i < 0) throw const AppErro('NAO_ENCONTRADO', 'Tarefa não encontrada.');
    final t = _tarefas[i];
    if (!t.podeDesfazer) {
      throw const AppErro('NAO_PERMITIDO', 'Esta tarefa não pode ser desfeita.');
    }
    final saida = await desfazerItens(t, _antes[tarefaId] ?? const {}, _aberto);
    _tarefas[i] = TarefaEmMassa(
      id: t.id,
      pedido: t.pedido,
      itens: saida,
      andamento: AndamentoTarefa.desfeita,
      criadaEm: t.criadaEm,
      autor: t.autor,
    );
    _registrar('tarefa.desfazer', 'Desfez: ${t.pedido.descricao}');
    _avisar();
    return tarefaId;
  }

  // ------------------------------------------------------- Modelos e mais

  @override
  Stream<List<ModeloRegras>> modelos() => _viva(() => List.of(_modelos));

  @override
  Future<void> salvarModelo(ModeloRegras modelo) async {
    if (modelo.nome.trim().isEmpty) {
      throw const AppErro('NAO_PERMITIDO', 'Dê um nome ao modelo.');
    }
    final i = _modelos.indexWhere((m) => m.id == modelo.id);
    final novo = modelo.id.isEmpty
        ? ModeloRegras(
            id: _id('mod'),
            nome: modelo.nome,
            descricao: modelo.descricao,
            config: modelo.config,
            travas: modelo.travas,
          )
        : modelo;
    if (i < 0) {
      _modelos.add(novo);
    } else {
      _modelos[i] = novo;
    }
    _registrar('modelo.salvar', 'Salvou o modelo "${novo.nome}"');
    _avisar();
  }

  @override
  Future<void> apagarModelo(String id) async {
    final m = _modelos.firstWhereOrNull((m) => m.id == id);
    if (m == null) return;
    if (m.padrao) {
      throw const AppErro('NAO_PERMITIDO', 'O modelo padrão não pode ser apagado.');
    }
    _modelos.remove(m);
    _registrar('modelo.apagar', 'Apagou o modelo "${m.nome}"');
    _avisar();
  }

  @override
  Stream<List<RegistroAuditoria>> auditoria({String? condoId}) => _viva(() => [
        for (final r in _auditoria.reversed)
          if (condoId == null || r.condoId == condoId) r,
      ]);

  @override
  Future<void> registrar(String acao, String detalhe, {String? condoId}) async {
    _registrar(acao, detalhe, condoId: condoId);
    _avisar();
  }

  @override
  Stream<ConfigPlataforma> config() => _viva(() => _config);

  @override
  Future<void> atualizarConfig(ConfigPlataforma config) async {
    if (!RegExp(r'^https?://').hasMatch(config.enderecoSite.trim())) {
      throw const AppErro('NAO_PERMITIDO', 'O endereço do site começa com https://');
    }
    _config = config;
    _registrar('plataforma.config', 'Mudou a configuração da plataforma');
    _avisar();
  }
}
