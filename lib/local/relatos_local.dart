import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';

import 'firebase_local.dart';
import 'formulario_operacao.dart';
import 'operacao_local.dart';

Future<RegistroLocal> _relatar(
  FirebaseLocal cliente,
  String acao, [
  RegistroLocal dados = const {},
]) async =>
    (await cliente.functions
            .httpsCallable('relatarOperacao')
            .call<RegistroLocal>({'acao': acao, ...dados}))
        .data;

Future<void> solicitarAcessoLocal(
  BuildContext context,
  FirebaseLocal cliente,
  String aptoId,
  String nome,
) async {
  final enviado = await formularioOperacao(
    context,
    titulo: 'Pedir acesso',
    confirmar: 'Enviar pedido',
    descricao:
        'A administração vai analisar o pedido para liberar seu cadastro.',
    campos: [
      CampoOperacao(
        'aptoId',
        'Apartamento',
        inicial: aptoId,
        obrigatorio: true,
      ),
      CampoOperacao('nome', 'Primeiro nome', inicial: nome, obrigatorio: true),
      if (ambienteNuvem)
        const CampoOperacao(
          'codigo',
          'Código do apartamento',
          obrigatorio: true,
          codigoSecreto: true,
        ),
      const CampoOperacao(
        'observacao',
        'Observação opcional',
        multilinha: true,
      ),
    ],
    enviar: (dados) async {
      try {
        await cliente.functions.httpsCallable('solicitarAcesso').call(dados);
      } on FirebaseFunctionsException catch (e) {
        if (ambienteNuvem &&
            e.details is Map &&
            (e.details as Map)['codigo'] == 'DADOS_INVALIDOS') {
          throw FirebaseFunctionsException(
            code: e.code,
            message: 'Confira apartamento, nome e código.',
          );
        }
        rethrow;
      }
    },
  );
  if (context.mounted && enviado) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Pedido de acesso enviado.')));
  }
}

Future<void> relatarMaquinaOcupadaLocal(
  BuildContext context,
  FirebaseLocal cliente,
  String reservaId,
  RegistroLocal reserva,
  List<MaquinaLocal> maquinas, {
  void Function(String mensagem)? concluirTablet,
}) async {
  final opcoes = {
    for (final m in maquinas)
      if (m.tipo == reserva['tipo'] &&
          m.id != reserva['maquinaId'] &&
          m.status == 'disponivel' &&
          m.situacao == 'livre')
        m.id: m.nome,
  };
  final caminho = await showDialog<String>(
    context: context,
    useRootNavigator: false,
    builder: (context) => SimpleDialog(
      title: const Text('O que você encontrou?'),
      children: [
        SimpleDialogOption(
          onPressed: () => Navigator.pop(context, 'em_uso'),
          child: const Text('Máquina funcionando com roupa de alguém'),
        ),
        SimpleDialogOption(
          onPressed: () => Navigator.pop(context, 'roupa'),
          child: const Text('Máquina parada com roupa de alguém'),
        ),
        SimpleDialogOption(
          onPressed: () => Navigator.pop(context),
          child: const Text('Voltar'),
        ),
      ],
    ),
  );
  if (!context.mounted || caminho == null) return;
  if (caminho == 'roupa') {
    final maquina = maquinas
        .where((m) => m.id == reserva['maquinaId'])
        .firstOrNull;
    if (maquina != null) {
      await _lidarComRoupa(
        context,
        cliente,
        maquina,
        concluirTablet: concluirTablet,
      );
    }
    return;
  }
  final sucesso = await formularioOperacao(
    context,
    titulo: 'Relatar máquina ocupada',
    confirmar: 'Registrar',
    descricao: opcoes.isEmpty
        ? 'Registre a ocorrência e volte à sua reserva para reagendar ou cancelar.'
        : 'Escolha uma máquina livre para trocar e começar o ciclo agora.',
    campos: [
      CampoOperacao(
        'maquinaDestinoId',
        'O que deseja fazer?',
        inicial: opcoes.keys.firstOrNull ?? '',
        opcoes: {...opcoes, '': 'Apenas registrar a ocorrência'},
      ),
    ],
    enviar: (dados) async => _relatar(cliente, 'maquinaOcupada', {
      'reservaId': reservaId,
      if (dados['maquinaDestinoId'] != null && dados['maquinaDestinoId'] != '')
        'maquinaDestinoId': dados['maquinaDestinoId'],
    }),
  );
  if (context.mounted && sucesso) {
    _sucesso(context, 'Ocorrência registrada.', concluirTablet);
  }
}

class RelatosLocal extends StatefulWidget {
  const RelatosLocal({
    super.key,
    required this.cliente,
    required this.ativo,
    this.concluirTablet,
  });

  final FirebaseLocal cliente;
  final bool ativo;
  final void Function(String mensagem)? concluirTablet;

  @override
  State<RelatosLocal> createState() => _RelatosLocalState();
}

class _RelatosLocalState extends State<RelatosLocal> {
  late final maquinas = widget.cliente.maquinas();
  late final retiradas = widget.cliente.firestore
      .collection('condominios/vision/retiradas')
      .where('status', isEqualTo: 'aguardando')
      .snapshots();
  late Future<RegistroLocal> ocorrencias = _relatar(widget.cliente, 'listar');

  Future<void> registro(
    String titulo,
    String acao,
    List<CampoOperacao> campos, {
    RegistroLocal base = const {},
  }) async {
    final enviado = await formularioOperacao(
      context,
      titulo: titulo,
      campos: campos,
      confirmar: 'Registrar',
      enviar: (dados) async =>
          _relatar(widget.cliente, acao, {...base, ...dados}),
    );
    if (!mounted || !enviado) return;
    setState(() => ocorrencias = _relatar(widget.cliente, 'listar'));
    _sucesso(context, 'Registro enviado.', widget.concluirTablet);
  }

  Future<MaquinaLocal?> escolherMaquina(List<MaquinaLocal> lista) =>
      showDialog<MaquinaLocal>(
        context: context,
        useRootNavigator: false,
        builder: (context) => SimpleDialog(
          title: const Text('Escolher máquina'),
          children: [
            for (final maquina in lista)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(context, maquina),
                child: Text(maquina.nome),
              ),
          ],
        ),
      );

  Future<void> problemaMaquina(List<MaquinaLocal> lista) async {
    final maquina = await escolherMaquina(lista);
    if (!mounted || maquina == null) return;
    try {
      final resultado = await _relatar(widget.cliente, 'consultarProblema', {
        'maquinaId': maquina.id,
      });
      if (!mounted) return;
      final relatos = listaLocal(resultado['relatos']);
      if (relatos.isNotEmpty) {
        final escolha = await showDialog<String>(
          context: context,
          useRootNavigator: false,
          builder: (context) => SimpleDialog(
            title: const Text('Já relataram um problema nesta máquina'),
            children: [
              for (final relato in relatos)
                SimpleDialogOption(
                  onPressed: () =>
                      Navigator.pop(context, relato['id'] as String),
                  child: Text('Confirmar: ${relato['categoria']}'),
                ),
              SimpleDialogOption(
                onPressed: () => Navigator.pop(context, ''),
                child: const Text('É outro problema'),
              ),
              SimpleDialogOption(
                onPressed: () => Navigator.pop(context),
                child: const Text('Voltar'),
              ),
            ],
          ),
        );
        if (!mounted || escolha == null) return;
        if (escolha.isNotEmpty) {
          await registro(
            'Confirmar problema',
            'problemaMaquina',
            [],
            base: {'maquinaId': maquina.id, 'confirmarOcorrenciaId': escolha},
          );
          return;
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(mensagemOperacao(e))));
      }
      return;
    }
    final causas = [
      'Não liga',
      if (maquina.tipo == 'lavadora') ...[
        'Não enche',
        'Não centrifuga',
        'Vazando água',
        'Resíduo nas roupas',
      ] else ...[
        'Não esquenta',
        'Não gira',
        'Cheiro de queimado',
      ],
      'Problema na porta',
      'Barulho estranho',
      'Outro',
    ];
    await registro(
      'Problema em ${maquina.nome}',
      'problemaMaquina',
      [
        CampoOperacao(
          'categoria',
          'Problema encontrado',
          opcoes: {for (final c in causas) c: c},
          obrigatorio: true,
        ),
        const CampoOperacao(
          'podeUsar',
          'A máquina ainda pode ser usada com segurança',
          inicial: false,
        ),
        const CampoOperacao(
          'descricao',
          'Descrição opcional',
          multilinha: true,
        ),
      ],
      base: {'maquinaId': maquina.id},
    );
  }

  Future<void> roupa(List<MaquinaLocal> lista, {required bool minha}) async {
    final maquina = await escolherMaquina(lista);
    if (!mounted || maquina == null) return;
    if (minha) {
      await registro(
        'Minha roupa foi retirada',
        'minhaRoupaRetirada',
        [
          const CampoOperacao(
            'local',
            'Onde encontrou as roupas?',
            opcoes: {
              'Balcão': 'Balcão',
              'Cesto': 'Cesto',
              'Secadora': 'Secadora',
              'Outro lugar': 'Outro lugar',
            },
            obrigatorio: true,
          ),
          const CampoOperacao(
            'descricao',
            'Comentário opcional',
            multilinha: true,
          ),
        ],
        base: {'maquinaId': maquina.id},
      );
    } else {
      await _lidarComRoupa(
        context,
        widget.cliente,
        maquina,
        concluirTablet: widget.concluirTablet,
      );
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Relatos da lavanderia')),
    body: StreamBuilder<List<MaquinaLocal>>(
      stream: maquinas,
      builder: (context, snap) => operacaoLista([
        if (widget.ativo) ...[
          const OperacaoTitulo('O que aconteceu?'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.tonal(
                onPressed: snap.hasData
                    ? () => problemaMaquina(snap.data!)
                    : null,
                child: const Text('Problema em máquina'),
              ),
              FilledButton.tonal(
                onPressed: () => registro(
                  'Problema na lavanderia',
                  'problemaLavanderia',
                  const [
                    CampoOperacao(
                      'categoria',
                      'Categoria',
                      opcoes: {
                        'Iluminação': 'Iluminação',
                        'Limpeza ou piso molhado': 'Limpeza ou piso molhado',
                        'Vazamento ou encanamento': 'Vazamento ou encanamento',
                        'Parte elétrica': 'Parte elétrica',
                        'Porta ou fechadura': 'Porta ou fechadura',
                        'Ventilação ou mofo': 'Ventilação ou mofo',
                        'Balcão ou cestos': 'Balcão ou cestos',
                        'Tablet com defeito': 'Tablet com defeito',
                        'Outro': 'Outro',
                      },
                      obrigatorio: true,
                    ),
                    CampoOperacao(
                      'urgente',
                      'É urgente ou oferece risco à segurança',
                      inicial: false,
                    ),
                    CampoOperacao('descricao', 'Descrição', multilinha: true),
                  ],
                ),
                child: const Text('Problema na lavanderia'),
              ),
              FilledButton.tonal(
                onPressed: snap.hasData
                    ? () => roupa(snap.data!, minha: false)
                    : null,
                child: const Text('Encontrei roupa na máquina'),
              ),
              FilledButton.tonal(
                onPressed: snap.hasData
                    ? () => roupa(snap.data!, minha: true)
                    : null,
                child: const Text('Minha roupa foi retirada'),
              ),
            ],
          ),
          if (snap.hasError) Text(mensagemOperacao(snap.error!)),
          const SizedBox(height: 20),
        ],
        const OperacaoTitulo('Roupas retiradas'),
        StreamBuilder<QuerySnapshot<RegistroLocal>>(
          stream: retiradas,
          builder: (context, dados) {
            if (dados.hasError) return Text(mensagemOperacao(dados.error!));
            if (!dados.hasData) return const LinearProgressIndicator();
            final docs = dados.data!.docs.toList()
              ..sort(
                (a, b) => (b.data()['criadoEmMs'] as num? ?? 0).compareTo(
                  a.data()['criadoEmMs'] as num? ?? 0,
                ),
              );
            if (docs.isEmpty) {
              return const Text('Nenhuma roupa aguardando recolhimento.');
            }
            return Column(
              children: [
                for (final item in docs)
                  Card(
                    child: ListTile(
                      title: Text(
                        '${item.data()['maquinaNome']} · ${item.data()['local']}',
                      ),
                      subtitle: Text(
                        dataOperacaoLocal(item.data()['criadoEmMs']),
                      ),
                      trailing: widget.ativo
                          ? TextButton(
                              onPressed: () => registro(
                                'Confirmar recolhimento da sua roupa',
                                'recolherRoupa',
                                [],
                                base: {'retiradaId': item.id},
                              ),
                              child: const Text('Já peguei'),
                            )
                          : null,
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 20),
        const OperacaoTitulo('Minhas ocorrências'),
        FutureBuilder<RegistroLocal>(
          future: ocorrencias,
          builder: (context, dados) {
            if (dados.hasError) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(mensagemOperacao(dados.error!)),
                  TextButton(
                    onPressed: () => setState(
                      () => ocorrencias = _relatar(widget.cliente, 'listar'),
                    ),
                    child: const Text('Tentar novamente'),
                  ),
                ],
              );
            }
            if (!dados.hasData) return const LinearProgressIndicator();
            final itens = listaLocal(dados.data!['ocorrencias']);
            if (itens.isEmpty) {
              return const Text('Nenhuma ocorrência registrada.');
            }
            return Column(
              children: [
                for (final item in itens)
                  Card(
                    child: ListTile(
                      title: Text(tituloOcorrencia(item)),
                      subtitle: Text(
                        [
                          statusOcorrenciaLocal[item['status']] ?? 'Registrada',
                          if ((item['resposta'] as String?)?.isNotEmpty == true)
                            '${item['resposta']}',
                          dataOperacaoLocal(item['criadoEmMs']),
                        ].join(' · '),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ]),
    ),
  );
}

Future<void> _lidarComRoupa(
  BuildContext context,
  FirebaseLocal cliente,
  MaquinaLocal maquina, {
  void Function(String mensagem)? concluirTablet,
}) async {
  try {
    final dados = await _relatar(cliente, 'consultarRoupa', {
      'maquinaId': maquina.id,
    });
    if (!context.mounted) return;
    final antes = dados['antesDoPrazo'] == true;
    final prazo = dataOperacaoLocal(dados['prazoMs']);
    final opcao = await showDialog<String>(
      context: context,
      useRootNavigator: false,
      builder: (context) => AlertDialog(
        title: Text('Roupa na ${maquina.nome}'),
        content: Text(
          antes
              ? 'O prazo do dono vai até $prazo. Se você retirar a roupa antes, o síndico será informado.'
              : 'Retire a roupa com cuidado, deixe no balcão e registre o local.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Voltar'),
          ),
          if (dados['donoConhecido'] == true)
            OutlinedButton(
              onPressed: () => Navigator.pop(context, 'avisar'),
              child: const Text('Só avisar o dono'),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'retirar'),
            child: const Text('Retirei a roupa'),
          ),
        ],
      ),
    );
    if (!context.mounted || opcao == null) return;
    if (opcao == 'avisar') {
      await _relatar(cliente, 'avisarDonoRoupa', {'maquinaId': maquina.id});
      if (context.mounted) {
        _sucesso(context, 'Aviso enviado ao apartamento.', concluirTablet);
      }
      return;
    }
    final enviado = await formularioOperacao(
      context,
      titulo: 'Onde ficou a roupa?',
      confirmar: 'Registrar retirada',
      descricao: antes
          ? 'A retirada será registrada como ocorrência de conduta.'
          : null,
      campos: [
        const CampoOperacao(
          'local',
          'Local',
          inicial: 'Balcão',
          obrigatorio: true,
        ),
        if (antes)
          const CampoOperacao(
            'confirmarAntesPrazo',
            'Estou retirando antes do prazo e entendi o aviso',
            inicial: false,
          ),
      ],
      enviar: (form) async => _relatar(cliente, 'roupaRetirada', {
        'maquinaId': maquina.id,
        ...form,
      }),
    );
    if (context.mounted && enviado) {
      _sucesso(context, 'Retirada registrada.', concluirTablet);
    }
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(mensagemOperacao(e))));
    }
  }
}

void _sucesso(
  BuildContext context,
  String mensagem,
  void Function(String)? concluirTablet,
) {
  if (concluirTablet != null) {
    concluirTablet(mensagem);
  } else {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(mensagem)));
  }
}
