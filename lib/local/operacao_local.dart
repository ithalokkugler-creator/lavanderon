import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'firebase_local.dart';
import 'formulario_operacao.dart';

typedef RegistroLocal = Map<String, dynamic>;

List<RegistroLocal> listaLocal(Object? dados) => [
  if (dados is List)
    for (final item in dados)
      if (item is Map) Map<String, dynamic>.from(item),
];

const statusOcorrenciaLocal = {
  'aberta': 'Aberta',
  'em_andamento': 'Em andamento',
  'resolvida': 'Resolvida',
  'descartada': 'Descartada',
};

String dataOperacaoLocal(Object? ms) {
  if (ms is! num) return '';
  final utc = DateTime.fromMillisecondsSinceEpoch(ms.toInt(), isUtc: true);
  return DateFormat(
    'dd/MM/yyyy HH:mm',
  ).format(utc.subtract(const Duration(hours: 3)));
}

class OperacaoLocal extends StatefulWidget {
  const OperacaoLocal({super.key, required this.cliente});

  final FirebaseLocal cliente;

  @override
  State<OperacaoLocal> createState() => _OperacaoLocalState();
}

class _OperacaoLocalState extends State<OperacaoLocal> {
  late Future<RegistroLocal> dados = carregar();
  late final maquinas = widget.cliente.maquinas();
  int andar = 1;
  String? filtroStatus;

  Future<RegistroLocal> carregar() async =>
      (await widget.cliente.functions
              .httpsCallable('painelOperacional')
              .call<RegistroLocal>())
          .data;

  Future<RegistroLocal> administrar(
    String acao,
    RegistroLocal parametros,
  ) async =>
      (await widget.cliente.functions
              .httpsCallable('administrarOperacao')
              .call<RegistroLocal>({'acao': acao, ...parametros}))
          .data;

  void atualizar() => setState(() => dados = carregar());

  Future<void> editar(
    String titulo,
    String acao,
    List<CampoOperacao> campos, {
    RegistroLocal base = const {},
    String confirmar = 'Salvar',
    String? descricao,
  }) async {
    final sucesso = await formularioOperacao(
      context,
      titulo: titulo,
      campos: campos,
      confirmar: confirmar,
      descricao: descricao,
      enviar: (valores) async {
        await administrar(acao, {...base, ...valores});
      },
    );
    if (mounted && sucesso) atualizar();
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 5,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Operação da lavanderia'),
        actions: [
          IconButton(
            onPressed: atualizar,
            icon: const Icon(Icons.refresh),
            tooltip: 'Atualizar operação',
          ),
        ],
        bottom: const TabBar(
          isScrollable: true,
          tabs: [
            Tab(text: 'Painel'),
            Tab(text: 'Máquinas'),
            Tab(text: 'Fechamentos'),
            Tab(text: 'Ocorrências'),
            Tab(text: 'Moradores'),
          ],
        ),
      ),
      body: FutureBuilder<RegistroLocal>(
        future: dados,
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(mensagemOperacao(snap.error!)),
                  TextButton(
                    onPressed: atualizar,
                    child: const Text('Tentar novamente'),
                  ),
                ],
              ),
            );
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final painel = snap.data!;
          return TabBarView(
            children: [
              operacaoLista(painelGeral(painel)),
              painelMaquinas(),
              operacaoLista(fechamentos(listaLocal(painel['fechamentos']))),
              operacaoLista(ocorrencias(listaLocal(painel['ocorrencias']))),
              operacaoLista(cadastros(painel)),
            ],
          );
        },
      ),
    ),
  );

  List<Widget> painelGeral(RegistroLocal painel) {
    final est = painel['estatisticas'];
    final pedidos = listaLocal(painel['pedidos']);
    final abertas = listaLocal(painel['ocorrencias'])
        .where((o) => o['status'] == 'aberta' || o['status'] == 'em_andamento')
        .toList();
    final retiradas = listaLocal(
      painel['roupas'],
    ).where((o) => o['status'] == 'aguardando');
    return [
      const OperacaoTitulo('Resumo do Vision'),
      Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          Chip(
            label: Text(
              '${pedidos.where((p) => p['status'] == 'pendente').length} pedidos de acesso',
            ),
          ),
          Chip(label: Text('${abertas.length} ocorrências em aberto')),
          Chip(
            label: Text('${retiradas.length} peças aguardando recolhimento'),
          ),
        ],
      ),
      if (est is Map) ...[
        const SizedBox(height: 16),
        const OperacaoTitulo('Estatísticas'),
        ...estatisticas(Map<String, dynamic>.from(est)),
      ],
      if (abertas.isNotEmpty) ...[
        const SizedBox(height: 16),
        const OperacaoTitulo('Ocorrências recentes'),
        for (final ocorrencia in abertas.take(5)) cardOcorrencia(ocorrencia),
      ],
    ];
  }

  Widget painelMaquinas() => StreamBuilder<List<MaquinaLocal>>(
    stream: maquinas,
    builder: (context, snap) {
      if (snap.hasError) {
        return Center(child: Text(mensagemOperacao(snap.error!)));
      }
      if (!snap.hasData) {
        return const Center(child: CircularProgressIndicator());
      }
      return operacaoLista([
        const OperacaoTitulo('Máquinas do Vision'),
        for (final maquina in snap.data!)
          Card(
            child: ListTile(
              title: Text(maquina.nome),
              subtitle: Text(
                '${situacaoMaquina(maquina.status, maquina.situacao)} · ${maquina.cicloMin} min',
              ),
              trailing: PopupMenuButton<String>(
                tooltip: 'Gerenciar ${maquina.nome}',
                onSelected: (modo) => alterarMaquina(maquina, modo),
                itemBuilder: (context) => [
                  if (maquina.status != 'disponivel')
                    const PopupMenuItem(
                      value: 'liberar',
                      child: Text('Voltar à circulação'),
                    ),
                  if (maquina.status == 'disponivel')
                    const PopupMenuItem(
                      value: 'bloquear',
                      child: Text('Bloquear temporariamente'),
                    ),
                  if (maquina.status != 'manutencao')
                    const PopupMenuItem(
                      value: 'manutencao',
                      child: Text('Colocar em manutenção'),
                    ),
                ],
              ),
            ),
          ),
      ]);
    },
  );

  void alterarMaquina(MaquinaLocal maquina, String modo) {
    final liberar = modo == 'liberar';
    editar(
      '${liberar
          ? 'Liberar'
          : modo == 'manutencao'
          ? 'Colocar em manutenção'
          : 'Bloquear'} ${maquina.nome}',
      'maquina',
      [
        if (!liberar)
          const CampoOperacao(
            'motivo',
            'Motivo',
            obrigatorio: true,
            multilinha: true,
          ),
        if (liberar)
          const CampoOperacao(
            'resolverOcorrencia',
            'Marcar a ocorrência associada como resolvida',
            inicial: false,
          ),
      ],
      base: {'maquinaId': maquina.id, 'modo': modo},
      confirmar: liberar ? 'Liberar' : 'Confirmar',
    );
  }

  List<Widget> fechamentos(List<RegistroLocal> periodos) {
    final agora = DateTime.now().millisecondsSinceEpoch;
    final vigentes =
        periodos
            .where(
              (p) =>
                  p['status'] == 'ativo' &&
                  (p['fimMs'] is! num || (p['fimMs'] as num) > agora),
            )
            .toList()
          ..sort(
            (a, b) => (a['inicioMs'] as num).compareTo(b['inicioMs'] as num),
          );
    return [
      const OperacaoTitulo('Fechamentos da lavanderia'),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          FilledButton.icon(
            onPressed: () => criarFechamento(agora: true),
            icon: const Icon(Icons.lock_outline),
            label: const Text('Fechar agora'),
          ),
          OutlinedButton.icon(
            onPressed: () => criarFechamento(agora: false),
            icon: const Icon(Icons.event),
            label: const Text('Agendar fechamento'),
          ),
        ],
      ),
      const SizedBox(height: 12),
      if (vigentes.isEmpty)
        const Text('Nenhum fechamento vigente ou agendado.'),
      for (final periodo in vigentes)
        Card(
          child: ListTile(
            title: Text('${periodo['motivo']}'),
            subtitle: Text(
              '${dataOperacaoLocal(periodo['inicioMs'])} · ${periodo['fimMs'] == null ? 'Até reabertura' : dataOperacaoLocal(periodo['fimMs'])}',
            ),
            trailing: TextButton(
              onPressed: () => editar(
                'Encerrar fechamento',
                'reabrir',
                [],
                base: {'fechamentoId': periodo['id']},
                descricao:
                    'A lavanderia ficará disponível nos horários deste fechamento. As reservas canceladas precisam ser refeitas.',
                confirmar: 'Encerrar fechamento',
              ),
              child: const Text('Encerrar'),
            ),
          ),
        ),
    ];
  }

  Future<void> criarFechamento({required bool agora}) async {
    final escolha = await showDialog<RegistroLocal>(
      context: context,
      useRootNavigator: false,
      builder: (context) => _PeriodoFechamento(agora: agora),
    );
    if (!mounted || escolha == null) return;
    try {
      final previa = await administrar('preverFechamento', escolha);
      if (!mounted) return;
      final reservadas = previa['reservas'] ?? 0;
      final apartamentos = previa['apartamentos'] ?? 0;
      await editar(
        'Confirmar fechamento',
        'fechar',
        [],
        base: escolha,
        descricao:
            '$reservadas reserva(s) de $apartamentos apartamento(s) serão canceladas. '
            'Quem está com uma máquina em uso poderá terminar o ciclo.',
        confirmar: 'Confirmar fechamento',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(mensagemOperacao(e))));
      }
    }
  }

  List<Widget> ocorrencias(List<RegistroLocal> itens) {
    final filtradas = filtroStatus == null
        ? itens
        : itens.where((o) => o['status'] == filtroStatus);
    return [
      const OperacaoTitulo('Ocorrências'),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          FilterChip(
            label: const Text('Todas'),
            selected: filtroStatus == null,
            onSelected: (_) => setState(() => filtroStatus = null),
          ),
          for (final status in statusOcorrenciaLocal.entries)
            FilterChip(
              label: Text(status.value),
              selected: status.key == filtroStatus,
              onSelected: (v) =>
                  setState(() => filtroStatus = v ? status.key : null),
            ),
        ],
      ),
      if (filtradas.isEmpty)
        const Padding(
          padding: EdgeInsets.only(top: 12),
          child: Text('Nenhuma ocorrência.'),
        ),
      for (final o in filtradas) cardOcorrencia(o),
    ];
  }

  Widget cardOcorrencia(RegistroLocal item) {
    final status = statusOcorrenciaLocal[item['status']] ?? 'Registrada';
    final apto = item['aptoId'];
    final nota = item['descricao'];
    return Card(
      child: ListTile(
        leading: Icon(
          item['urgente'] == true ? Icons.priority_high : Icons.report_outlined,
        ),
        title: Text(tituloOcorrencia(item)),
        subtitle: Text(
          [
            status,
            if (apto != null) 'Apto $apto',
            if (nota is String && nota.isNotEmpty) nota,
          ].join(' · '),
        ),
        onTap: () => editar(
          'Atualizar ocorrência',
          'ocorrencia',
          [
            CampoOperacao(
              'status',
              'Andamento',
              inicial: statusOcorrenciaLocal.containsKey(item['status'])
                  ? item['status']
                  : 'aberta',
              opcoes: statusOcorrenciaLocal,
              obrigatorio: true,
            ),
            const CampoOperacao(
              'resposta',
              'Resposta ao morador',
              multilinha: true,
            ),
            if (item['maquinaId'] != null)
              const CampoOperacao(
                'liberarMaquina',
                'Liberar a máquina',
                inicial: false,
              ),
          ],
          base: {'ocorrenciaId': item['id']},
          descricao: tituloOcorrencia(item),
        ),
      ),
    );
  }

  List<Widget> cadastros(RegistroLocal painel) {
    final pedidos = listaLocal(
      painel['pedidos'],
    ).where((p) => p['status'] == 'pendente');
    final apartamentos =
        listaLocal(
            painel['apartamentos'],
          ).where((a) => a['andar'] == andar).toList()
          ..sort((a, b) => '${a['id']}'.compareTo('${b['id']}'));
    final moradores = listaLocal(painel['moradores']);
    return [
      const OperacaoTitulo('Pedidos de acesso'),
      if (pedidos.isEmpty) const Text('Nenhum pedido pendente.'),
      for (final pedido in pedidos)
        Card(
          child: ListTile(
            title: Text('${pedido['nome']} · Apto ${pedido['aptoId']}'),
            subtitle: (pedido['observacao'] as String?)?.isNotEmpty == true
                ? Text('${pedido['observacao']}')
                : null,
            trailing: PopupMenuButton<String>(
              tooltip: 'Decidir pedido de ${pedido['nome']}',
              onSelected: (acao) => editar(
                acao == 'aprovarPedido' ? 'Aprovar acesso' : 'Recusar acesso',
                acao,
                [
                  if (acao == 'recusarPedido')
                    const CampoOperacao('motivo', 'Motivo', multilinha: true),
                ],
                base: {'pedidoId': pedido['id']},
                descricao: '${pedido['nome']} · Apto ${pedido['aptoId']}',
                confirmar: acao == 'aprovarPedido' ? 'Aprovar' : 'Recusar',
              ),
              itemBuilder: (context) => const [
                PopupMenuItem(value: 'aprovarPedido', child: Text('Aprovar')),
                PopupMenuItem(value: 'recusarPedido', child: Text('Recusar')),
              ],
            ),
          ),
        ),
      const SizedBox(height: 20),
      const OperacaoTitulo('Apartamentos'),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (var i = 1; i <= 6; i++)
            ChoiceChip(
              label: Text('$iº andar'),
              selected: i == andar,
              onSelected: (_) => setState(() => andar = i),
            ),
        ],
      ),
      const SizedBox(height: 8),
      for (final apartamento in apartamentos)
        Card(
          child: ExpansionTile(
            title: Text('Apartamento ${apartamento['id']}'),
            subtitle: Text(
              apartamento['existente'] == false
                  ? 'Inexistente'
                  : apartamento['acesso'] == 'ativo'
                  ? 'Acesso ativo'
                  : 'Acesso suspenso',
            ),
            children: [
              for (final morador in moradores.where(
                (m) => m['aptoId'] == apartamento['id'],
              ))
                ListTile(
                  title: Text(
                    '${morador['nomeExibicao'] ?? morador['nomeAcesso']}',
                  ),
                  subtitle: Text(
                    morador['ativo'] == true
                        ? 'Morador ativo'
                        : 'Morador inativo',
                  ),
                  trailing: IconButton(
                    onPressed: () =>
                        editarMorador(apartamento['id'] as String, morador),
                    icon: const Icon(Icons.edit_outlined),
                    tooltip: 'Editar morador',
                  ),
                ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    TextButton(
                      onPressed: () => editar(
                        'Editar apartamento',
                        'salvarApartamento',
                        [
                          CampoOperacao(
                            'existente',
                            'O apartamento existe no condomínio',
                            inicial: apartamento['existente'] != false,
                          ),
                          CampoOperacao(
                            'observacao',
                            'Observações',
                            inicial: apartamento['observacoes'],
                            multilinha: true,
                          ),
                        ],
                        base: {'aptoId': apartamento['id']},
                      ),
                      child: const Text('Editar apartamento'),
                    ),
                    if (apartamento['existente'] != false) ...[
                      TextButton(
                        onPressed: () => editarMorador(
                          apartamento['id'] as String,
                          const {},
                        ),
                        child: const Text('Cadastrar morador'),
                      ),
                      TextButton(
                        onPressed: () {
                          final suspender = apartamento['acesso'] == 'ativo';
                          editar(
                            suspender ? 'Suspender acesso' : 'Ativar acesso',
                            'alterarAcesso',
                            [
                              if (suspender)
                                const CampoOperacao(
                                  'cancelarFuturas',
                                  'Cancelar reservas futuras',
                                  inicial: false,
                                ),
                            ],
                            base: {
                              'aptoId': apartamento['id'],
                              'acesso': suspender ? 'suspenso' : 'ativo',
                            },
                            confirmar: suspender ? 'Suspender' : 'Ativar',
                          );
                        },
                        child: Text(
                          apartamento['acesso'] == 'ativo'
                              ? 'Suspender acesso'
                              : 'Ativar acesso',
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
    ];
  }

  void editarMorador(String aptoId, RegistroLocal pessoa) {
    editar(
      pessoa.isEmpty ? 'Cadastrar morador' : 'Editar morador',
      'salvarMorador',
      [
        CampoOperacao(
          'nome',
          'Nome para entrar',
          inicial: pessoa['nomeAcesso'],
          obrigatorio: true,
        ),
        CampoOperacao(
          'nomeExibicao',
          'Nome de exibição',
          inicial: pessoa['nomeExibicao'],
        ),
        CampoOperacao(
          'ativo',
          'Morador ativo',
          inicial: pessoa['ativo'] != false,
        ),
      ],
      base: {
        'aptoId': aptoId,
        if (pessoa['id'] != null) 'moradorId': pessoa['id'],
      },
    );
  }
}

Widget operacaoLista(List<Widget> children) => Center(
  child: ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 960),
    child: ListView(padding: const EdgeInsets.all(20), children: children),
  ),
);

class OperacaoTitulo extends StatelessWidget {
  const OperacaoTitulo(this.texto, {super.key});
  final String texto;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(texto, style: Theme.of(context).textTheme.titleLarge),
  );
}

String situacaoMaquina(String status, String situacao) => switch ((
  status,
  situacao,
)) {
  ('manutencao', _) => 'Em manutenção',
  ('bloqueada', _) => 'Bloqueada',
  ('disponivel', 'em_uso') => 'Em uso',
  ('disponivel', 'aguardando_retirada') => 'Roupa pronta · aguardando retirada',
  ('disponivel', 'ocupada_sem_registro') => 'Ocupada sem registro',
  ('disponivel', _) => 'Livre',
  _ => 'Indisponível',
};

String tituloOcorrencia(RegistroLocal item) {
  final categoria = item['categoria'];
  final maquina = item['maquinaNome'];
  final titulo = categoria is String && categoria.isNotEmpty
      ? categoria
      : switch (item['tipo']) {
          'maquina' => 'Problema em máquina',
          'problemaMaquina' => 'Problema em máquina',
          'lavanderia' => 'Problema na lavanderia',
          'problemaLavanderia' => 'Problema na lavanderia',
          'roupa_retirada' => 'Roupa retirada',
          'roupaRetirada' => 'Roupa retirada',
          'minhaRoupaRetirada' => 'Minha roupa foi retirada',
          'uso_indevido' => 'Máquina ocupada sem registro',
          'maquinaOcupada' => 'Máquina ocupada sem registro',
          'conduta' => 'Ocorrência de conduta',
          _ => 'Ocorrência',
        };
  return maquina == null ? titulo : '$titulo · $maquina';
}

List<Widget> estatisticas(RegistroLocal dados) {
  return [
    for (final [chave, rotulo] in const [
      ['porDia', 'Reservas por dia'],
      ['porMaquina', 'Uso por máquina'],
      ['porApartamento', 'Uso por apartamento'],
      ['porTipo', 'Uso por tipo'],
      ['ocorrenciasPorTipo', 'Ocorrências por tipo'],
    ])
      if (dados[chave] case final Map grupos)
        Card(
          child: ExpansionTile(
            title: Text(rotulo),
            children: [
              if (grupos.isEmpty)
                const ListTile(title: Text('Sem registros no período.')),
              for (final grupo in grupos.entries)
                ListTile(
                  title: Text('${grupo.key}'),
                  subtitle: Text(
                    grupo.value is Map
                        ? (grupo.value as Map).entries
                              .map((c) => '${c.value} ${c.key}')
                              .join(' · ')
                        : '${grupo.value}',
                  ),
                ),
            ],
          ),
        ),
  ];
}

class _PeriodoFechamento extends StatefulWidget {
  const _PeriodoFechamento({required this.agora});
  final bool agora;

  @override
  State<_PeriodoFechamento> createState() => _PeriodoFechamentoState();
}

class _PeriodoFechamentoState extends State<_PeriodoFechamento> {
  final motivo = TextEditingController();
  bool publicar = false;
  DateTime? inicio, fim;
  String? erro;

  @override
  void dispose() {
    motivo.dispose();
    super.dispose();
  }

  Future<void> escolher({required bool finalDoPeriodo}) async {
    final hoje = DateTime.now().toUtc().subtract(const Duration(hours: 3));
    final data = await showDatePicker(
      context: context,
      useRootNavigator: false,
      firstDate: DateTime(hoje.year, hoje.month, hoje.day),
      lastDate: hoje.add(const Duration(days: 365)),
      initialDate: DateTime(hoje.year, hoje.month, hoje.day),
    );
    if (!mounted || data == null) return;
    final hora = await showTimePicker(
      context: context,
      useRootNavigator: false,
      initialTime: TimeOfDay(hour: hoje.hour, minute: hoje.minute),
    );
    if (!mounted || hora == null) return;
    final valor = DateTime.utc(
      data.year,
      data.month,
      data.day,
      hora.hour,
      hora.minute,
    ).add(const Duration(hours: 3));
    setState(() {
      if (finalDoPeriodo) {
        fim = valor;
      } else {
        inicio = valor;
      }
    });
  }

  void confirmar() {
    final comeco = widget.agora ? DateTime.now().toUtc() : inicio;
    final termino = fim;
    if (motivo.text.trim().isEmpty ||
        comeco == null ||
        (!widget.agora && termino == null) ||
        (termino != null && !termino.isAfter(comeco))) {
      setState(() => erro = 'Informe o motivo e um período válido.');
      return;
    }
    Navigator.pop(context, {
      'inicioMs': comeco.millisecondsSinceEpoch,
      'fimMs': termino?.millisecondsSinceEpoch,
      'motivo': motivo.text.trim(),
      'publicar': publicar,
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.agora ? 'Fechar agora' : 'Agendar fechamento'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: motivo,
            decoration: const InputDecoration(labelText: 'Motivo'),
            maxLines: 2,
          ),
          const SizedBox(height: 12),
          if (!widget.agora)
            OutlinedButton(
              onPressed: () => escolher(finalDoPeriodo: false),
              child: Text(
                inicio == null
                    ? 'Escolher início'
                    : 'Início · ${dataOperacaoLocal(inicio!.millisecondsSinceEpoch)}',
              ),
            ),
          OutlinedButton(
            onPressed: () => escolher(finalDoPeriodo: true),
            child: Text(
              fim == null
                  ? (widget.agora ? 'Escolher fim opcional' : 'Escolher fim')
                  : 'Fim · ${dataOperacaoLocal(fim!.millisecondsSinceEpoch)}',
            ),
          ),
          if (widget.agora && fim != null)
            TextButton(
              onPressed: () => setState(() => fim = null),
              child: const Text('Manter até reabertura'),
            ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Publicar comunicado'),
            value: publicar,
            onChanged: (v) => setState(() => publicar = v == true),
          ),
          if (erro case final mensagem?)
            Text(
              mensagem,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Voltar'),
      ),
      FilledButton(onPressed: confirmar, child: const Text('Ver impacto')),
    ],
  );
}
