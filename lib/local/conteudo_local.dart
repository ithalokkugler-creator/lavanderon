import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'firebase_local.dart';

class ConteudoLocal extends StatefulWidget {
  const ConteudoLocal({
    super.key,
    required this.cliente,
    required this.sessao,
    this.modoTablet = false,
  });
  final FirebaseLocal cliente;
  final Map<String, dynamic> sessao;
  final bool modoTablet;
  @override
  State<ConteudoLocal> createState() => _ConteudoLocalState();
}

class _ConteudoLocalState extends State<ConteudoLocal> {
  Map<String, dynamic>? dados;
  String? erro;
  bool carregando = true;
  int aba = 0;
  bool get admin => widget.sessao['papel'] == 'sindico' && !widget.modoTablet;
  bool get morador => widget.sessao['papel'] == 'morador';
  @override
  void initState() {
    super.initState();
    atualizar();
  }

  Future<dynamic> chamada(Map<String, dynamic> dados) async =>
      (await widget.cliente.functions
              .httpsCallable('conteudoLocal')
              .call(dados))
          .data;
  Future<void> atualizar() async {
    if (mounted) {
      setState(() {
        carregando = true;
        erro = null;
      });
    }
    try {
      final r = await chamada({
        'acao': widget.sessao['papel'] == 'tablet' ? 'listarPublico' : 'listar',
      });
      if (mounted) {
        setState(() {
          dados = Map<String, dynamic>.from(r as Map);
          carregando = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          erro = e is FirebaseFunctionsException
              ? e.message
              : 'Não foi possível carregar. Verifique a conexão.';
          carregando = false;
        });
      }
    }
  }

  Future<bool> agir(Map<String, dynamic> d) async {
    try {
      await chamada(d);
      await atualizar();
      return true;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e is FirebaseFunctionsException
                  ? (e.message ?? 'Não foi possível concluir.')
                  : 'Não foi possível concluir.',
            ),
          ),
        );
      }
      return false;
    }
  }

  List<Map<String, dynamic>> lista(String chave) =>
      ((dados?[chave] as List?) ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
  Future<void> detalhe(String titulo, String corpo) => showDialog<void>(
    context: context,
    useRootNavigator: false,
    builder: (ctx) => AlertDialog(
      title: Text(titulo),
      content: SingleChildScrollView(child: SelectableText(corpo)),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Fechar'),
        ),
      ],
    ),
  );
  Future<void> formulario(String tipo, [Map<String, dynamic>? item]) async {
    final isNews = tipo == 'noticia',
        isTutorial = tipo == 'tutorial',
        isAviso = tipo == 'aviso',
        isGestao = tipo == 'gestao';
    final titulo = TextEditingController(
      text: item?['titulo']?.toString() ?? '',
    );
    final anterior = item ?? const <String, dynamic>{};
    final texto = switch (tipo) {
      'noticia' => anterior['corpo'],
      'tutorial' =>
        ((anterior['passos'] as List?) ?? [])
            .map((x) => '${x['titulo']}\n${x['texto']}')
            .join('\n\n'),
      'gestao' => anterior['resposta'],
      _ => anterior['descricao'],
    };
    final corpo = TextEditingController(text: texto?.toString() ?? '');
    final destinatarios =
        anterior[anterior['publico'] == 'andares' ? 'andares' : 'apartamentos'];
    final destino = TextEditingController(
      text: isNews && destinatarios is List ? destinatarios.join(', ') : '',
    );
    var prioridade = item?['prioridade']?.toString() ?? 'informativo';
    var publico = item?['publico']?.toString() ?? 'todos';
    var categoria =
        item?['categoria']?.toString() ??
        (isTutorial ? 'Primeiros passos' : 'Aplicativo');
    var status = item?['status']?.toString() ?? 'Recebida';
    var publicada = item?['publicada'] == true || item == null;
    var fixada = item?['fixada'] == true;
    var exportar = item?['exportar'] == true;
    await showDialog<void>(
      context: context,
      useRootNavigator: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, estado) => AlertDialog(
          title: Text(
            isNews
                ? 'Comunicado'
                : isTutorial
                ? 'Tutorial'
                : isAviso
                ? 'Aviso individual'
                : isGestao
                ? 'Gerenciar sugestão'
                : 'Nova sugestão',
          ),
          content: SizedBox(
            width: 550,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!isGestao)
                    TextField(
                      controller: titulo,
                      decoration: const InputDecoration(labelText: 'Título'),
                    ),
                  if (isNews) ...[
                    DropdownButtonFormField<String>(
                      initialValue: prioridade,
                      decoration: const InputDecoration(
                        labelText: 'Prioridade',
                      ),
                      items: ['informativo', 'importante', 'urgente']
                          .map(
                            (x) => DropdownMenuItem(value: x, child: Text(x)),
                          )
                          .toList(),
                      onChanged: (v) => estado(() => prioridade = v!),
                    ),
                    DropdownButtonFormField<String>(
                      initialValue: publico,
                      decoration: const InputDecoration(labelText: 'Público'),
                      items: ['todos', 'apartamentos', 'andares']
                          .map(
                            (x) => DropdownMenuItem(value: x, child: Text(x)),
                          )
                          .toList(),
                      onChanged: (v) => estado(() => publico = v!),
                    ),
                    if (publico != 'todos')
                      TextField(
                        controller: destino,
                        decoration: InputDecoration(
                          labelText: publico == 'apartamentos'
                              ? 'Apartamentos separados por vírgula'
                              : 'Andares separados por vírgula',
                        ),
                      ),
                    SwitchListTile(
                      title: const Text('Fixar no topo'),
                      value: fixada,
                      onChanged: (v) => estado(() => fixada = v),
                    ),
                  ],
                  if (isTutorial || (!isNews && !isAviso && !isGestao))
                    DropdownButtonFormField<String>(
                      initialValue: categoria,
                      decoration: const InputDecoration(labelText: 'Categoria'),
                      items:
                          (isTutorial
                                  ? [
                                      'Primeiros passos',
                                      'Lavadoras',
                                      'Secadoras',
                                      'Etiquetas e símbolos',
                                      'Dosagem de produtos',
                                      'Cuidados e segurança',
                                      'Perguntas frequentes',
                                    ]
                                  : [
                                      'Aplicativo',
                                      'Lavanderia',
                                      'Regras de uso',
                                      'Outro',
                                    ])
                              .map(
                                (x) =>
                                    DropdownMenuItem(value: x, child: Text(x)),
                              )
                              .toList(),
                      onChanged: (v) => estado(() => categoria = v!),
                    ),
                  if (isGestao) ...[
                    DropdownButtonFormField<String>(
                      initialValue: status,
                      decoration: const InputDecoration(labelText: 'Status'),
                      items:
                          [
                                'Recebida',
                                'Em avaliação',
                                'Planejada',
                                'Implementada',
                                'Não será feita',
                              ]
                              .map(
                                (x) =>
                                    DropdownMenuItem(value: x, child: Text(x)),
                              )
                              .toList(),
                      onChanged: (v) => estado(() => status = v!),
                    ),
                    if (item?['categoria'] == 'Aplicativo')
                      SwitchListTile(
                        title: const Text('Marcar para desenvolvedor'),
                        value: exportar,
                        onChanged: (v) => estado(() => exportar = v),
                      ),
                  ],
                  if (isAviso)
                    TextField(
                      controller: destino,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Apartamento',
                      ),
                    ),
                  TextField(
                    controller: corpo,
                    minLines: 3,
                    maxLines: 10,
                    decoration: InputDecoration(
                      labelText: isTutorial
                          ? 'Passos: título e texto, separe por linha em branco'
                          : isGestao
                          ? 'Resposta pública / justificativa'
                          : 'Texto',
                    ),
                  ),
                  if (isNews || isTutorial)
                    SwitchListTile(
                      title: const Text('Publicado'),
                      value: publicada,
                      onChanged: (v) => estado(() => publicada = v),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () async {
                final listaDestino = destino.text
                    .split(',')
                    .map((e) => e.trim())
                    .where((e) => e.isNotEmpty)
                    .toList();
                final d = <String, dynamic>{
                  'acao': isNews
                      ? 'salvarNoticia'
                      : isTutorial
                      ? 'salvarTutorial'
                      : isAviso
                      ? 'avisoIndividual'
                      : isGestao
                      ? 'gerirSugestao'
                      : 'criarSugestao',
                  if (item?['id'] != null) 'id': item!['id'],
                };
                if (isNews) {
                  d.addAll({
                    'titulo': titulo.text,
                    'corpo': corpo.text,
                    'prioridade': prioridade,
                    'publico': publico,
                    'apartamentos': publico == 'apartamentos'
                        ? listaDestino
                        : <String>[],
                    'andares': publico == 'andares'
                        ? listaDestino.map((e) => int.tryParse(e) ?? 0).toList()
                        : <int>[],
                    'fixada': fixada,
                    'publicada': publicada,
                  });
                } else if (isTutorial) {
                  final partes = corpo.text
                      .split(RegExp(r'\n\s*\n'))
                      .where((e) => e.trim().isNotEmpty);
                  d.addAll({
                    'titulo': titulo.text,
                    'categoria': categoria,
                    'resumo': '',
                    'publicada': publicada,
                    'passos': partes.map((p) {
                      final l = p.trim().split('\n');
                      return {
                        'titulo': l.length > 1 ? l.first : 'Orientação',
                        'texto': l.length > 1 ? l.skip(1).join('\n') : l.first,
                      };
                    }).toList(),
                  });
                } else if (isAviso) {
                  d.addAll({
                    'titulo': titulo.text,
                    'texto': corpo.text,
                    'aptoId': destino.text.trim(),
                  });
                } else if (isGestao) {
                  d.addAll({
                    'status': status,
                    'resposta': corpo.text,
                    'exportar': exportar,
                  });
                } else {
                  d.addAll({
                    'titulo': titulo.text,
                    'descricao': corpo.text,
                    'categoria': categoria,
                  });
                }
                if (await agir(d) && ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Salvar'),
            ),
          ],
        ),
      ),
    );
    titulo.dispose();
    corpo.dispose();
    destino.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final publico = widget.sessao['papel'] == 'tablet';
    final nomes = [
      'Notícias',
      'Tutoriais',
      if (!publico) 'Sugestões',
      if (morador && !publico) 'Avisos',
      if (morador && !publico) 'Preferências',
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('Conteúdo e avisos')),
      body: carregando
          ? const Center(child: CircularProgressIndicator())
          : erro != null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(erro!),
                  TextButton(
                    onPressed: atualizar,
                    child: const Text('Tentar novamente'),
                  ),
                ],
              ),
            )
          : Column(
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (var i = 0; i < nomes.length; i++)
                        Padding(
                          padding: const EdgeInsets.all(4),
                          child: ChoiceChip(
                            label: Text(nomes[i]),
                            selected: aba == i,
                            onSelected: (_) => setState(() => aba = i),
                          ),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: Builder(
                    builder: (context) {
                      if (aba == 0) {
                        final itens = lista('noticias');
                        return ListView(
                          children: [
                            if (admin)
                              Wrap(
                                children: [
                                  TextButton.icon(
                                    onPressed: () => formulario('noticia'),
                                    icon: const Icon(Icons.add),
                                    label: const Text('Novo comunicado'),
                                  ),
                                  TextButton(
                                    onPressed: () => formulario('aviso'),
                                    child: const Text('Aviso individual'),
                                  ),
                                ],
                              ),
                            if (itens.isEmpty)
                              const ListTile(title: Text('Nenhum comunicado.')),
                            for (final n in itens)
                              ListTile(
                                title: Text(
                                  '${n['fixada'] == true ? '📌 ' : ''}${n['titulo']}',
                                  style: TextStyle(
                                    fontWeight: n['lida'] == true
                                        ? FontWeight.normal
                                        : FontWeight.bold,
                                  ),
                                ),
                                subtitle: Text(
                                  '${n['prioridade'] ?? 'informativo'}${admin ? ' · ${n['leituras'] ?? 0} leituras${n['publicada'] == true ? '' : ' · rascunho'}' : ''}',
                                ),
                                trailing: admin
                                    ? IconButton(
                                        icon: const Icon(Icons.edit),
                                        onPressed: () =>
                                            formulario('noticia', n),
                                      )
                                    : null,
                                onTap: () async {
                                  if (morador && n['lida'] != true) {
                                    await agir({
                                      'acao': 'lerNoticia',
                                      'id': n['id'],
                                    });
                                  }
                                  if (context.mounted) {
                                    await detalhe(
                                      '${n['titulo']}',
                                      '${n['corpo'] ?? ''}',
                                    );
                                  }
                                },
                              ),
                          ],
                        );
                      }
                      if (aba == 1) {
                        final itens = lista('tutoriais');
                        return ListView(
                          children: [
                            if (admin)
                              TextButton.icon(
                                onPressed: () => formulario('tutorial'),
                                icon: const Icon(Icons.add),
                                label: const Text('Novo tutorial'),
                              ),
                            if (itens.isEmpty)
                              const ListTile(
                                title: Text('Nenhum tutorial publicado.'),
                              ),
                            for (final t in itens)
                              ListTile(
                                title: Text('${t['titulo']}'),
                                subtitle: Text(
                                  '${t['categoria']}${t['publicada'] == true ? '' : ' · rascunho'}',
                                ),
                                trailing: admin
                                    ? IconButton(
                                        icon: const Icon(Icons.edit),
                                        onPressed: () =>
                                            formulario('tutorial', t),
                                      )
                                    : null,
                                onTap: () => detalhe(
                                  '${t['titulo']}',
                                  ((t['passos'] as List?) ?? [])
                                      .map(
                                        (x) => '${x['titulo']}\n${x['texto']}',
                                      )
                                      .join('\n\n'),
                                ),
                              ),
                          ],
                        );
                      }
                      if (aba == 2) {
                        final itens = lista('sugestoes');
                        return ListView(
                          children: [
                            if (morador)
                              TextButton.icon(
                                onPressed: () => formulario('sugestao'),
                                icon: const Icon(Icons.add),
                                label: const Text('Enviar sugestão'),
                              ),
                            if (itens.isEmpty)
                              const ListTile(
                                title: Text('Nenhuma sugestão ainda.'),
                              ),
                            for (final s in itens)
                              ListTile(
                                title: Text('${s['titulo']}'),
                                subtitle: Text(
                                  '${s['categoria']} · ${s['status']} · ${s['votos']} votos${admin ? ' · Ap ${s['aptoAutor']}' : ''}\n${s['descricao']}\n${s['resposta'] ?? ''}',
                                ),
                                isThreeLine: true,
                                trailing: admin
                                    ? IconButton(
                                        icon: const Icon(Icons.edit),
                                        onPressed: () =>
                                            formulario('gestao', s),
                                      )
                                    : morador
                                    ? TextButton(
                                        onPressed: () => agir({
                                          'acao': 'votar',
                                          'id': s['id'],
                                        }),
                                        child: Text(
                                          s['votada'] == true
                                              ? 'Retirar voto'
                                              : '+1',
                                        ),
                                      )
                                    : null,
                              ),
                          ],
                        );
                      }
                      if (aba == 3) {
                        final itens = lista('avisos');
                        return ListView(
                          children: [
                            if (itens.isEmpty)
                              const ListTile(title: Text('Nenhum aviso.')),
                            for (final a in itens)
                              ListTile(
                                title: Text(
                                  '${a['titulo']}',
                                  style: TextStyle(
                                    fontWeight: a['lido'] == true
                                        ? FontWeight.normal
                                        : FontWeight.bold,
                                  ),
                                ),
                                subtitle: Text('${a['texto'] ?? ''}'),
                                onTap: () =>
                                    agir({'acao': 'lerAviso', 'id': a['id']}),
                              ),
                          ],
                        );
                      }
                      return _Preferencias(
                        dados: Map<String, dynamic>.from(
                          (dados?['preferencias'] as Map?) ?? {},
                        ),
                        salvar: (v) => agir({'acao': 'preferencias', ...v}),
                      );
                    },
                  ),
                ),
              ],
            ),
    );
  }
}

class _Preferencias extends StatefulWidget {
  const _Preferencias({required this.dados, required this.salvar});
  final Map<String, dynamic> dados;
  final Future<bool> Function(Map<String, dynamic>) salvar;
  @override
  State<_Preferencias> createState() => _PreferenciasState();
}

class _PreferenciasState extends State<_Preferencias> {
  late int lembrete = widget.dados['lembreteMin'] ?? 15;
  late bool antes = widget.dados['antesCiclo'] ?? true,
      som = widget.dados['som'] ?? true,
      noticias = widget.dados['noticiasInformativas'] ?? true;
  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      DropdownButtonFormField<int>(
        initialValue: lembrete,
        decoration: const InputDecoration(
          labelText: 'Lembrete antes da reserva',
        ),
        items: [0, 10, 15, 30]
            .map(
              (x) => DropdownMenuItem(
                value: x,
                child: Text(x == 0 ? 'Desligado' : '$x minutos'),
              ),
            )
            .toList(),
        onChanged: (v) => setState(() => lembrete = v!),
      ),
      SwitchListTile(
        title: const Text('Aviso antes da roupa ficar pronta'),
        value: antes,
        onChanged: (v) => setState(() => antes = v),
      ),
      SwitchListTile(
        title: const Text('Som do cronômetro'),
        value: som,
        onChanged: (v) => setState(() => som = v),
      ),
      SwitchListTile(
        title: const Text('Notícias informativas'),
        value: noticias,
        onChanged: (v) => setState(() => noticias = v),
      ),
      const Text('Avisos críticos permanecem ligados.'),
      FilledButton(
        onPressed: () => widget.salvar({
          'lembreteMin': lembrete,
          'antesCiclo': antes,
          'som': som,
          'noticiasInformativas': noticias,
        }),
        child: const Text('Salvar preferências'),
      ),
    ],
  );
}
