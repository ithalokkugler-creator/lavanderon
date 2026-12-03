import 'dart:async';
import 'package:flutter/material.dart';
import 'firebase_local.dart';
import 'operacao_local.dart' show situacaoMaquina;

typedef AgendaTabletBuilder =
    Widget Function(
      BuildContext context,
      FirebaseLocal cliente,
      VoidCallback sair,
      void Function(String) concluir,
    );

class ParearTabletLocal extends StatefulWidget {
  const ParearTabletLocal({super.key, required this.cliente});
  final FirebaseLocal cliente;
  @override
  State<ParearTabletLocal> createState() => _ParearTabletLocalState();
}

class _ParearTabletLocalState extends State<ParearTabletLocal> {
  final codigo = TextEditingController();
  String? erro;
  bool ocupado = false;
  @override
  void dispose() {
    codigo.dispose();
    super.dispose();
  }

  Future<void> parear() async {
    setState(() {
      ocupado = true;
      erro = null;
    });
    try {
      final r = await widget.cliente.functions
          .httpsCallable('parearTablet')
          .call({'codigo': codigo.text});
      await widget.cliente.auth.signInWithCustomToken(
        r.data['token'] as String,
      );
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) setState(() => erro = 'Código inválido ou expirado.');
    } finally {
      if (mounted) setState(() => ocupado = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Parear tablet')),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Digite o código de 6 dígitos fornecido pelo síndico.',
              ),
              TextField(
                controller: codigo,
                keyboardType: TextInputType.number,
                maxLength: 6,
                decoration: const InputDecoration(labelText: 'Código'),
              ),
              if (erro != null) Text(erro!),
              FilledButton(
                onPressed: ocupado ? null : parear,
                child: const Text('Parear'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class GerenciarTabletsLocal extends StatefulWidget {
  const GerenciarTabletsLocal({super.key, required this.cliente});
  final FirebaseLocal cliente;
  @override
  State<GerenciarTabletsLocal> createState() => _GerenciarTabletsLocalState();
}

class _GerenciarTabletsLocalState extends State<GerenciarTabletsLocal> {
  String? codigo;
  String? erro;
  int tempo = 60;
  bool nomes = false;
  bool carregou = false;
  @override
  void initState() {
    super.initState();
    widget.cliente.firestore
        .doc('condominios/vision/config/tablet')
        .get()
        .then((s) {
          if (mounted) {
            setState(() {
              tempo = (s.data()?['tempoLimiteSegundos'] as int?) ?? 60;
              nomes = s.data()?['mostrarNomes'] == true;
              carregou = true;
            });
          }
        })
        .catchError((_) {
          if (mounted) setState(() => carregou = true);
        });
  }

  Future<void> chamar(String nome, Map<String, dynamic> dados) async {
    try {
      await widget.cliente.functions.httpsCallable(nome).call(dados);
    } catch (_) {
      if (mounted) {
        setState(() => erro = 'Não foi possível realizar a operação.');
      }
    }
  }

  Future<void> renomear(String id, String atual) async {
    final c = TextEditingController(text: atual);
    final nome = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Nome do tablet'),
        content: TextField(controller: c, maxLength: 80),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, c.text),
            child: const Text('Salvar'),
          ),
        ],
      ),
    );
    c.dispose();
    if (nome != null) {
      await chamar('gerenciarTablet', {
        'tabletId': id,
        'acao': 'renomear',
        'nome': nome,
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Tablets')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        FilledButton(
          onPressed: () async {
            try {
              final r = await widget.cliente.functions
                  .httpsCallable('gerarCodigoTablet')
                  .call();
              if (mounted) setState(() => codigo = r.data['codigo'] as String);
            } catch (_) {
              if (mounted) {
                setState(() => erro = 'Não foi possível gerar o código.');
              }
            }
          },
          child: const Text('Parear novo tablet'),
        ),
        if (codigo != null)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              'Código: $codigo · válido por 10 minutos',
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
        if (erro != null) Text(erro!),
        const SizedBox(height: 16),
        StreamBuilder(
          stream: widget.cliente.firestore
              .collection('condominios/vision/dispositivos')
              .snapshots(),
          builder: (context, s) {
            if (s.hasError) {
              return const Text('Não foi possível carregar os tablets.');
            }
            if (!s.hasData) return const CircularProgressIndicator();
            return Column(
              children: s.data!.docs.map((d) {
                final v = d.data();
                final ultimo = v['ultimoSinalMs'] as int?;
                final online =
                    ultimo != null &&
                    DateTime.now().millisecondsSinceEpoch - ultimo < 600000;
                return ListTile(
                  title: Text(v['nome']?.toString() ?? 'Tablet'),
                  subtitle: Text(
                    '${v['ativo'] == true ? (online ? 'Online' : 'Offline') : 'Despareado'} · versão ${v['versao'] ?? '—'}${ultimo == null ? '' : ' · último sinal ${DateTime.fromMillisecondsSinceEpoch(ultimo)}'}',
                  ),
                  trailing: v['ativo'] == true
                      ? Wrap(
                          children: [
                            IconButton(
                              tooltip: 'Renomear',
                              onPressed: () =>
                                  renomear(d.id, v['nome']?.toString() ?? ''),
                              icon: const Icon(Icons.edit),
                            ),
                            IconButton(
                              tooltip: 'Desparear',
                              onPressed: () async {
                                final ok = await showDialog<bool>(
                                  context: context,
                                  builder: (ctx) => AlertDialog(
                                    title: const Text('Desparear tablet?'),
                                    content: const Text(
                                      'O aparelho perderá o acesso imediatamente.',
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(ctx, false),
                                        child: const Text('Cancelar'),
                                      ),
                                      FilledButton(
                                        onPressed: () =>
                                            Navigator.pop(ctx, true),
                                        child: const Text('Desparear'),
                                      ),
                                    ],
                                  ),
                                );
                                if (ok == true) {
                                  await chamar('gerenciarTablet', {
                                    'tabletId': d.id,
                                    'acao': 'desparear',
                                  });
                                }
                              },
                              icon: const Icon(Icons.link_off),
                            ),
                          ],
                        )
                      : null,
                );
              }).toList(),
            );
          },
        ),
        const Divider(),
        const Text('Ajustes do quiosque'),
        if (carregou) ...[
          DropdownButton<int>(
            value: [30, 60, 90, 120, 300, 600].contains(tempo) ? tempo : 60,
            items: [30, 60, 90, 120, 300, 600]
                .map(
                  (n) => DropdownMenuItem(
                    value: n,
                    child: Text('$n segundos sem toque'),
                  ),
                )
                .toList(),
            onChanged: (n) {
              if (n != null) setState(() => tempo = n);
            },
          ),
          SwitchListTile(
            title: const Text('Mostrar nomes ao digitar apartamento'),
            value: nomes,
            onChanged: (v) => setState(() => nomes = v),
          ),
          OutlinedButton(
            onPressed: () => chamar('configurarTablet', {
              'tempoLimiteSegundos': tempo,
              'mostrarNomes': nomes,
            }),
            child: const Text('Salvar ajustes'),
          ),
        ],
      ],
    ),
  );
}

class TabletLocal extends StatefulWidget {
  const TabletLocal({
    super.key,
    required this.cliente,
    required this.agendaBuilder,
  });
  final FirebaseLocal cliente;
  final AgendaTabletBuilder agendaBuilder;
  @override
  State<TabletLocal> createState() => _TabletLocalState();
}

class _TabletLocalState extends State<TabletLocal> {
  late final dispositivoStream = widget.cliente.firestore
      .doc(
        'condominios/vision/dispositivos/${widget.cliente.auth.currentUser!.uid}',
      )
      .snapshots();
  FirebaseLocal? sessao;
  String? sessaoId, nome, apto, sucesso, erro;
  int limite = 60;
  DateTime ultimo = DateTime.now(),
      ultimaRenovacao = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? relogio, sinal, finalizacao;
  bool aviso = false, ocupado = false;
  int geracao = 0;
  @override
  void initState() {
    super.initState();
    enviarSinal();
    sinal = Timer.periodic(const Duration(minutes: 5), (_) => enviarSinal());
    relogio = Timer.periodic(const Duration(seconds: 1), (_) => tic());
  }

  @override
  void dispose() {
    relogio?.cancel();
    sinal?.cancel();
    finalizacao?.cancel();
    final s = sessao;
    final id = sessaoId;
    if (id != null) unawaited(revogar(id));
    if (s != null) unawaited(s.descartarSessaoTablet());
    super.dispose();
  }

  Future<void> enviarSinal() async {
    try {
      final r = await widget.cliente.functions
          .httpsCallable('sinalTablet')
          .call();
      if (mounted) {
        setState(() => limite = (r.data['tempoLimiteSegundos'] as num).toInt());
      }
    } catch (_) {}
  }

  void tic() {
    if (sessao == null) return;
    final segundos = DateTime.now().difference(ultimo).inSeconds;
    if (segundos >= limite) {
      sair();
      return;
    }
    final novo = segundos >= limite - 10;
    if (novo != aviso && mounted) setState(() => aviso = novo);
  }

  void atividade() {
    if (sessao == null || sucesso != null) return;
    ultimo = DateTime.now();
    if (aviso) setState(() => aviso = false);
    if (ultimo.difference(ultimaRenovacao).inSeconds >= 5) {
      ultimaRenovacao = ultimo;
      final id = sessaoId;
      if (id != null) unawaited(renovar(id));
    }
  }

  Future<void> renovar(String id) async {
    try {
      await widget.cliente.functions.httpsCallable('renovarSessaoTablet').call({
        'sessaoId': id,
      });
    } catch (_) {
      if (mounted && sessaoId == id) await sair();
    }
  }

  Future<void> revogar(String id) async {
    try {
      await widget.cliente.functions.httpsCallable('encerrarSessaoTablet').call(
        {'sessaoId': id},
      );
    } catch (_) {
      // A sessão também expira no servidor se o aparelho perder a conexão.
    }
  }

  Future<void> sair() async {
    final s = sessao, id = sessaoId;
    geracao++;
    finalizacao?.cancel();
    if (mounted) {
      setState(() {
        sessao = null;
        sessaoId = null;
        nome = null;
        apto = null;
        sucesso = null;
        aviso = false;
      });
    }
    await Future.wait([
      if (id != null) revogar(id),
      if (s != null) s.descartarSessaoTablet(),
    ]);
  }

  void concluir(String mensagem) {
    if (sessao == null) return;
    setState(() => sucesso = mensagem);
    finalizacao?.cancel();
    finalizacao = Timer(const Duration(seconds: 5), sair);
  }

  Future<void> identificar() async {
    if (ocupado) return;
    setState(() {
      ocupado = true;
      erro = null;
    });
    Map<String, dynamic> opcoes = {};
    try {
      final r = await widget.cliente.functions
          .httpsCallable('opcoesIdentificacaoTablet')
          .call();
      opcoes = Map<String, dynamic>.from(r.data as Map);
    } catch (_) {
      if (mounted) {
        setState(() {
          ocupado = false;
          erro = 'Sem conexão. Use o celular para realizar ações.';
        });
      }
      return;
    }
    if (!mounted) return;
    final dados = await showDialog<List<String>>(
      context: context,
      builder: (ctx) => _Identificacao(
        opcoes: opcoes,
        segundos: limite,
        exigeCodigo: ambienteNuvem,
      ),
    );
    if (!mounted) return;
    if (dados == null) {
      setState(() => ocupado = false);
      return;
    }
    FirebaseLocal? temporario;
    final tentativa = ++geracao;
    try {
      final r = await widget.cliente.functions
          .httpsCallable('identificarTablet')
          .call({
            'apto': dados[0],
            'nome': dados[1],
            if (ambienteNuvem) 'codigo': dados[2],
          });
      if (dados.length > 2) dados[2] = '';
      temporario = await FirebaseLocal.criarSessaoTablet();
      await temporario.auth.signInWithCustomToken(r.data['token'] as String);
      if (!mounted || tentativa != geracao) {
        await temporario.descartarSessaoTablet();
        return;
      }
      setState(() {
        sessao = temporario;
        sessaoId = r.data['sessaoId'] as String;
        nome = r.data['nome'] as String;
        apto = r.data['aptoId'] as String;
        limite = (r.data['tempoLimiteSegundos'] as num).toInt();
        ultimo = DateTime.now();
        ultimaRenovacao = ultimo;
      });
    } catch (_) {
      if (temporario != null) await temporario.descartarSessaoTablet();
      if (mounted) {
        setState(
          () => erro = ambienteNuvem
              ? 'Confira apartamento, nome e código.'
              : 'Não foi possível identificar. Confira os dados e tente novamente.',
        );
      }
    } finally {
      if (dados.length > 2) dados[2] = '';
      if (mounted) setState(() => ocupado = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final uid = widget.cliente.auth.currentUser?.uid;
    if (uid == null) {
      return const Scaffold(body: Center(child: Text('Tablet desconectado.')));
    }
    return StreamBuilder(
      stream: dispositivoStream,
      builder: (context, dispositivo) {
        if (dispositivo.hasError ||
            (dispositivo.hasData &&
                dispositivo.data?.data()?['ativo'] != true)) {
          if (sessao != null) Future.microtask(sair);
          return Scaffold(
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Este tablet foi despareado.'),
                  TextButton(
                    onPressed: () => widget.cliente.auth.signOut(),
                    child: const Text('Voltar'),
                  ),
                ],
              ),
            ),
          );
        }
        if (!dispositivo.hasData) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (sessao != null) {
          return Listener(
            onPointerDown: (_) => atividade(),
            child: Column(
              children: [
                Material(
                  color: Theme.of(context).colorScheme.primaryContainer,
                  child: SafeArea(
                    bottom: false,
                    child: Row(
                      children: [
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Text('Usando como: $nome · Ap $apto'),
                          ),
                        ),
                        TextButton(
                          onPressed: () async {
                            await sair();
                            if (mounted) identificar();
                          },
                          child: const Text('Trocar pessoa'),
                        ),
                        TextButton(onPressed: sair, child: const Text('Sair')),
                      ],
                    ),
                  ),
                ),
                if (aviso)
                  Material(
                    color: Colors.amber,
                    child: ListTile(
                      title: const Text('Ainda está aí? Saindo em 10 segundos'),
                      trailing: TextButton(
                        onPressed: atividade,
                        child: const Text('Continuar'),
                      ),
                    ),
                  ),
                Expanded(
                  child: sucesso != null
                      ? Center(
                          child: Text(
                            sucesso!,
                            style: Theme.of(context).textTheme.headlineMedium,
                            textAlign: TextAlign.center,
                          ),
                        )
                      : ScaffoldMessenger(
                          child: Navigator(
                            key: ValueKey(sessaoId),
                            onGenerateRoute: (_) => MaterialPageRoute(
                              builder: (ctx) => widget.agendaBuilder(
                                ctx,
                                sessao!,
                                sair,
                                concluir,
                              ),
                            ),
                          ),
                        ),
                ),
              ],
            ),
          );
        }
        return _PainelTablet(
          cliente: widget.cliente,
          identificar: ocupado ? null : identificar,
          erro: erro,
        );
      },
    );
  }
}

class _Identificacao extends StatefulWidget {
  const _Identificacao({
    required this.opcoes,
    required this.segundos,
    required this.exigeCodigo,
  });
  final bool exigeCodigo;
  final Map<String, dynamic> opcoes;
  final int segundos;
  @override
  State<_Identificacao> createState() => _IdentificacaoState();
}

class _IdentificacaoState extends State<_Identificacao> {
  int? andar, finalApto;
  final numero = TextEditingController(), nome = TextEditingController();
  final codigo = TextEditingController();
  String? erroCodigo;
  Timer? inatividade;

  @override
  void initState() {
    super.initState();
    registrarAtividade();
  }

  void registrarAtividade() {
    inatividade?.cancel();
    inatividade = Timer(Duration(seconds: widget.segundos), () {
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context);
      }
    });
  }

  @override
  void dispose() {
    inatividade?.cancel();
    numero.dispose();
    nome.dispose();
    codigo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (_) => registrarAtividade(),
    child: AlertDialog(
      title: const Text('Qual o seu apartamento?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(
              spacing: 6,
              children: List.generate(
                6,
                (i) => ChoiceChip(
                  label: Text('${i + 1}º andar'),
                  selected: andar == i + 1,
                  onSelected: (_) => setState(() => andar = i + 1),
                ),
              ),
            ),
            if (andar != null)
              Wrap(
                spacing: 4,
                children: List.generate(
                  20,
                  (i) => ChoiceChip(
                    label: Text('${i + 1}'.padLeft(2, '0')),
                    selected: finalApto == i + 1,
                    onSelected:
                        (widget.opcoes['apartamentos'] as List? ?? []).contains(
                          '$andar${'${i + 1}'.padLeft(2, '0')}',
                        )
                        ? (_) => setState(() {
                            finalApto = i + 1;
                            numero.text = '$andar${'${i + 1}'.padLeft(2, '0')}';
                          })
                        : null,
                  ),
                ),
              ),
            TextField(
              controller: numero,
              onChanged: (_) {
                registrarAtividade();
                setState(() => finalApto = null);
              },
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Ou digite o apartamento',
              ),
            ),
            if ((widget.opcoes['nomes'] as Map?)?[numero.text] is List)
              Wrap(
                spacing: 6,
                children: ((widget.opcoes['nomes'] as Map)[numero.text] as List)
                    .map<Widget>(
                      (n) => ActionChip(
                        label: Text('$n'),
                        onPressed: () => setState(() => nome.text = '$n'),
                      ),
                    )
                    .toList(),
              ),
            TextField(
              controller: nome,
              onChanged: (_) => registrarAtividade(),
              decoration: const InputDecoration(labelText: 'Seu primeiro nome'),
              autocorrect: false,
              enableSuggestions: false,
            ),
            if (widget.exigeCodigo)
              TextField(
                controller: codigo,
                onChanged: (_) => registrarAtividade(),
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                keyboardType: TextInputType.number,
                maxLength: 6,
                decoration: InputDecoration(
                  labelText: 'Código do apartamento (6 dígitos)',
                  errorText: erroCodigo,
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () {
            if (widget.exigeCodigo &&
                !RegExp(r'^\d{6}$').hasMatch(codigo.text)) {
              setState(() => erroCodigo = 'Informe os 6 dígitos.');
              codigo.clear();
              return;
            }
            Navigator.pop(context, [
              numero.text,
              nome.text,
              if (widget.exigeCodigo) codigo.text,
            ]);
            codigo.clear();
          },
          child: const Text('Continuar'),
        ),
      ],
    ),
  );
}

class _PainelTablet extends StatefulWidget {
  const _PainelTablet({
    required this.cliente,
    required this.identificar,
    required this.erro,
  });
  final FirebaseLocal cliente;
  final VoidCallback? identificar;
  final String? erro;
  @override
  State<_PainelTablet> createState() => _PainelTabletState();
}

class _PainelTabletState extends State<_PainelTablet> {
  late final maquinas = widget.cliente.maquinas();
  late final fechamentos = widget.cliente.firestore
      .collection('condominios/vision/fechamentos')
      .where('status', isEqualTo: 'ativo')
      .snapshots();
  late final roupas = widget.cliente.firestore
      .collection('condominios/vision/retiradas')
      .where('status', isEqualTo: 'aguardando')
      .snapshots();
  Timer? timer;
  DateTime agora = DateTime.now();
  List<dynamic> noticias = [], tutoriais = [];
  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() => agora = DateTime.now());
      carregar();
    });
    carregar();
  }

  Future<void> carregar() async {
    try {
      final r = await widget.cliente.functions
          .httpsCallable('conteudoLocal')
          .call({'acao': 'listarPublico'});
      if (mounted) {
        setState(() {
          noticias = (r.data['noticias'] as List?) ?? [];
          tutoriais = (r.data['tutoriais'] as List?) ?? [];
        });
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final local = agora.toUtc().subtract(const Duration(hours: 3));
    final hora =
        '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
    return Scaffold(
      appBar: AppBar(
        title: const Text('LAVANDERON · Painel ao vivo'),
        actions: [Center(child: Text('${local.day}/${local.month} · $hora  '))],
      ),
      body: StreamBuilder(
        stream: maquinas,
        builder: (context, s) {
          if (s.hasError) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Sem conexão. Use o celular para realizar ações.'),
                  Text('Última atualização: $hora'),
                ],
              ),
            );
          }
          if (!s.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          return ListView(
            padding: const EdgeInsets.all(18),
            children: [
              for (final tipo in ['lavadora', 'secadora']) ...[
                Text(
                  tipo == 'lavadora' ? 'LAVADORAS' : 'SECADORAS',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: s.data!
                      .where(
                        (m) => m.tipo.toLowerCase().startsWith(
                          tipo.substring(0, 3),
                        ),
                      )
                      .map((m) {
                        final restante = m.terminoCiclo
                            ?.toDate()
                            .difference(agora)
                            .inMinutes;
                        return SizedBox(
                          width: 155,
                          child: Card(
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    m.nome,
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleMedium,
                                  ),
                                  Text(situacaoMaquina(m.status, m.situacao)),
                                  if (restante != null && restante > 0)
                                    Text('$restante min restantes'),
                                ],
                              ),
                            ),
                          ),
                        );
                      })
                      .toList(),
                ),
                const SizedBox(height: 12),
              ],
              StreamBuilder(
                stream: fechamentos,
                builder: (context, s) {
                  if (!s.hasData) return const SizedBox.shrink();
                  final atuais = s.data!.docs.where((d) {
                    final v = d.data(), i = v['inicioMs'], f = v['fimMs'];
                    return i is num &&
                        i <= agora.millisecondsSinceEpoch &&
                        (f == null ||
                            (f is num && f > agora.millisecondsSinceEpoch));
                  }).toList();
                  return Column(
                    children: atuais
                        .map(
                          (d) => ListTile(
                            leading: const Icon(Icons.warning_amber),
                            title: const Text('Lavanderia fechada'),
                            subtitle: Text('${d.data()['motivo'] ?? ''}'),
                          ),
                        )
                        .toList(),
                  );
                },
              ),
              StreamBuilder(
                stream: roupas,
                builder: (context, s) {
                  if (!s.hasData || s.data!.docs.isEmpty) {
                    return const SizedBox.shrink();
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('ROUPAS RETIRADAS'),
                      ...s.data!.docs.map(
                        (d) => Text(
                          '${d.data()['maquinaNome'] ?? 'Máquina'} → ${d.data()['local'] ?? 'local informado'}',
                        ),
                      ),
                    ],
                  );
                },
              ),
              for (final n in noticias.take(3))
                if (n is Map &&
                    (n['fixada'] == true || n['prioridade'] == 'urgente'))
                  ListTile(
                    leading: const Icon(Icons.campaign),
                    title: Text('${n['titulo'] ?? 'Comunicado'}'),
                    subtitle: Text('${n['corpo'] ?? n['resumo'] ?? ''}'),
                  ),
              if (widget.erro != null) Text(widget.erro!),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: widget.identificar,
                icon: const Icon(Icons.touch_app),
                label: const Text('Usar a lavanderia'),
              ),
              if (tutoriais.isNotEmpty)
                OutlinedButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('Tutoriais e notícias'),
                      content: SizedBox(
                        width: 500,
                        child: ListView(
                          shrinkWrap: true,
                          children: [...noticias, ...tutoriais]
                              .whereType<Map>()
                              .map(
                                (e) => ListTile(
                                  title: Text('${e['titulo'] ?? ''}'),
                                  subtitle: Text(
                                    '${e['corpo'] ?? e['resumo'] ?? ''}',
                                  ),
                                ),
                              )
                              .toList(),
                        ),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('Fechar'),
                        ),
                      ],
                    ),
                  ),
                  child: const Text('Tutoriais · Notícias'),
                ),
            ],
          );
        },
      ),
    );
  }
}
