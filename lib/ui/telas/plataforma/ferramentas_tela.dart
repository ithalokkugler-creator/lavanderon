import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../dominio.dart';
import '../../tema/tema.dart';
import '../../util/fmt.dart';
import '../../widgets/base.dart';
import '../sindico/sindico_shell.dart';

/// Tarefas em massa (item 1.6): uma mudança aplicada a vários condomínios,
/// com prévia, relatório e desfazer.
class FerramentasTela extends ConsumerStatefulWidget {
  const FerramentasTela({super.key});
  @override
  ConsumerState<FerramentasTela> createState() => _FerramentasTelaState();
}

class _FerramentasTelaState extends ConsumerState<FerramentasTela> {
  TipoTarefa _tipo = TipoTarefa.regra;
  String _campo = 'toleranciaMin';
  final _valor = TextEditingController(text: '20');
  final _min = TextEditingController(text: '10');
  final _max = TextEditingController(text: '30');
  bool _travada = false;
  final _titulo = TextEditingController();
  final _corpo = TextEditingController();
  EscopoTarefa _escopo = EscopoTarefa.padrao;
  final Set<String> _escolhidos = {};
  PreviaTarefa? _previa;

  @override
  void dispose() {
    for (final c in [_valor, _min, _max, _titulo, _corpo]) {
      c.dispose();
    }
    super.dispose();
  }

  PedidoTarefa get _pedido => PedidoTarefa(
        tipo: _tipo,
        campo: _tipo == TipoTarefa.comunicado ? null : _campo,
        valor: int.tryParse(_valor.text),
        faixa: _travada
            ? FaixaRegra(int.tryParse(_min.text) ?? 0, int.tryParse(_max.text) ?? 0, travada: true)
            : FaixaRegra(int.tryParse(_min.text) ?? 0, int.tryParse(_max.text) ?? 0),
        titulo: _titulo.text,
        corpo: _corpo.text,
        escopo: _escopo,
        condominios: _escolhidos,
      );

  void _mudou() => setState(() => _previa = null);

  @override
  Widget build(BuildContext context) {
    final condos = ref.watch(condominiosPlataformaProvider).value ?? const <ResumoCondominio>[];
    final tarefas = ref.watch(tarefasProvider).value ?? const <TarefaEmMassa>[];
    final plataforma = ref.read(plataformaRepositoryProvider)!;
    final campo = CampoRegra.porChave(_campo)!;
    final numeros = [FilteringTextInputFormatter.digitsOnly];

    return PaginaSindico(
      titulo: 'Ferramentas',
      subtitulo: 'Mude uma regra, uma faixa ou publique um comunicado em vários condomínios de uma vez.',
      filhos: [
        CartaoBase(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('1. O que mudar', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final t in TipoTarefa.values)
                ChoiceChip(label: Text(t.rotulo), selected: _tipo == t, onSelected: (_) => setState(() {
                      _tipo = t;
                      _previa = null;
                      if (t != TipoTarefa.regra && _escopo == EscopoTarefa.padrao) _escopo = EscopoTarefa.todos;
                    })),
            ]),
            const SizedBox(height: 14),
            if (_tipo != TipoTarefa.comunicado)
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: DropdownButtonFormField<String>(
                  initialValue: _campo,
                  decoration: const InputDecoration(labelText: 'Regra'),
                  items: [for (final c in camposRegras) DropdownMenuItem(value: c.chave, child: Text(c.rotulo))],
                  onChanged: (v) => setState(() {
                    _campo = v ?? _campo;
                    _previa = null;
                  }),
                ),
              ),
            const SizedBox(height: 12),
            if (_tipo == TipoTarefa.regra)
              Align(
                alignment: Alignment.centerLeft,
                child: SizedBox(
                  width: 220,
                  child: TextField(
                    controller: _valor,
                    keyboardType: TextInputType.number,
                    inputFormatters: numeros,
                    decoration: InputDecoration(labelText: 'Novo valor', helperText: 'De ${campo.formatar(campo.min)} a ${campo.formatar(campo.max)}'),
                    onChanged: (_) => _mudou(),
                  ),
                ),
              ),
            if (_tipo == TipoTarefa.trava)
              Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                SizedBox(width: 130, child: TextField(controller: _min, enabled: !_travada, keyboardType: TextInputType.number, inputFormatters: numeros, decoration: const InputDecoration(labelText: 'Mínimo'), onChanged: (_) => _mudou())),
                SizedBox(width: 130, child: TextField(controller: _max, enabled: !_travada, keyboardType: TextInputType.number, inputFormatters: numeros, decoration: const InputDecoration(labelText: 'Máximo'), onChanged: (_) => _mudou())),
                FilterChip(
                  avatar: const Icon(Icons.lock_rounded, size: 18),
                  label: const Text('Travar (só a CicloCerto muda)'),
                  selected: _travada,
                  onSelected: (v) => setState(() {
                    _travada = v;
                    _previa = null;
                  }),
                ),
              ]),
            if (_tipo == TipoTarefa.comunicado) ...[
              TextField(controller: _titulo, decoration: const InputDecoration(labelText: 'Título'), onChanged: (_) => _mudou()),
              const SizedBox(height: 10),
              TextField(controller: _corpo, minLines: 3, maxLines: 8, decoration: const InputDecoration(labelText: 'Texto', alignLabelWithHint: true), onChanged: (_) => _mudou()),
            ],
            const SizedBox(height: 20),
            Text('2. Onde', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final e in EscopoTarefa.values)
                if (e != EscopoTarefa.padrao || _tipo == TipoTarefa.regra)
                  ChoiceChip(label: Text(e.rotulo), selected: _escopo == e, onSelected: (_) => setState(() {
                        _escopo = e;
                        _previa = null;
                      })),
            ]),
            if (_escopo == EscopoTarefa.padrao)
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text('Onde o síndico escolheu outro valor, o valor dele fica.', style: TextStyle(color: Cores.textoSuave, fontSize: 13)),
              ),
            if (_escopo == EscopoTarefa.selecionados)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Wrap(spacing: 8, runSpacing: 6, children: [
                  for (final c in condos)
                    FilterChip(
                      label: Text(c.nome),
                      selected: _escolhidos.contains(c.id),
                      onSelected: (v) => setState(() {
                        v ? _escolhidos.add(c.id) : _escolhidos.remove(c.id);
                        _previa = null;
                      }),
                    ),
                ]),
              ),
            const SizedBox(height: 20),
            Row(children: [
              BotaoAcao(
                rotulo: 'Ver prévia',
                icone: Icons.preview_rounded,
                estilo: EstiloBotao.contorno,
                expandir: false,
                onPressed: () async {
                  final p = await plataforma.prever(_pedido);
                  setState(() => _previa = p);
                },
              ),
            ]),
          ]),
        ),
        if (_previa != null) ...[
          const SizedBox(height: 16),
          _CartaoPrevia(
            previa: _previa!,
            onConfirmar: () async {
              final id = await plataforma.executar(_previa!.pedido);
              final t = await plataforma.acompanhar(id).first;
              if (!mounted) return;
              setState(() => _previa = null);
              mostrarSucesso(this.context, '${t.aplicados} de ${t.previstos} aplicados.');
            },
          ),
        ],
        const SizedBox(height: 22),
        const TituloSecao('Tarefas feitas'),
        if (tarefas.isEmpty)
          const EstadoVazio(icone: Icons.auto_fix_high_rounded, titulo: 'Nenhuma tarefa ainda')
        else
          for (final t in tarefas) Padding(padding: const EdgeInsets.only(bottom: 10), child: _CartaoTarefa(t)),
      ],
    );
  }
}

class _CartaoPrevia extends StatelessWidget {
  const _CartaoPrevia({required this.previa, required this.onConfirmar});
  final PreviaTarefa previa;
  final Future<void> Function() onConfirmar;

  @override
  Widget build(BuildContext context) {
    final mantem = previa.contar(SituacaoItem.mantem);
    final iguais = previa.contar(SituacaoItem.igual);
    final fora = previa.contar(SituacaoItem.fora);
    return CartaoBase(
      corBorda: Cores.marca.withValues(alpha: 0.4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Prévia: ${previa.pedido.descricao}', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(
          [
            '${previa.mudam} condomínio(s) mudam',
            if (mantem > 0) '$mantem mantêm o valor que o síndico escolheu',
            if (iguais > 0) '$iguais já estão assim',
            if (fora > 0) '$fora suspenso(s) ficam de fora',
          ].join(' · '),
          style: const TextStyle(fontWeight: FontWeight.w800, color: Cores.marca),
        ),
        const SizedBox(height: 8),
        for (final i in previa.itens) _LinhaItem(i),
        const SizedBox(height: 12),
        Row(children: [
          BotaoAcao(
            rotulo: 'Confirmar em ${previa.mudam}',
            icone: Icons.check_rounded,
            expandir: false,
            onPressed: previa.mudam == 0 ? null : onConfirmar,
          ),
        ]),
      ]),
    );
  }
}

class _LinhaItem extends StatelessWidget {
  const _LinhaItem(this.i);
  final ItemTarefa i;
  @override
  Widget build(BuildContext context) {
    final cor = switch (i.situacao) {
      SituacaoItem.muda => Cores.marca,
      SituacaoItem.erro => Cores.problema,
      SituacaoItem.mantem => Cores.semRegistro,
      SituacaoItem.desfeito => Cores.reservada,
      _ => Cores.textoFraco,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        Expanded(child: Text(i.nome, style: const TextStyle(fontWeight: FontWeight.w700))),
        if (i.antes != null || i.depois != null)
          Text(
            [if (i.antes != null) i.antes!, if (i.depois != null) i.depois!].join(' → '),
            style: const TextStyle(color: Cores.textoSuave),
          ),
        const SizedBox(width: 10),
        Selo(cor: cor, texto: i.aplicado ? 'Aplicado' : (i.mensagem ?? i.situacao.rotulo)),
      ]),
    );
  }
}

class _CartaoTarefa extends ConsumerWidget {
  const _CartaoTarefa(this.t);
  final TarefaEmMassa t;
  @override
  Widget build(BuildContext context, WidgetRef ref) => CartaoBase(
        child: ExpansionTile(
          tilePadding: EdgeInsets.zero,
          childrenPadding: EdgeInsets.zero,
          shape: const Border(),
          title: Text(t.pedido.descricao, style: const TextStyle(fontWeight: FontWeight.w800)),
          subtitle: Text(
            '${Fmt.dataCurta(t.criadaEm)}, ${Fmt.hora(t.criadaEm)} · ${t.pedido.escopo.rotulo} · '
            '${t.andamento == AndamentoTarefa.desfeita ? 'desfeita' : '${t.aplicados} de ${t.previstos} aplicados'}${t.erros > 0 ? ' · ${t.erros} erro(s)' : ''}',
          ),
          trailing: t.podeDesfazer
              ? TextButton.icon(
                  icon: const Icon(Icons.undo_rounded),
                  label: const Text('Desfazer'),
                  onPressed: () async {
                    final ok = await confirmar(context, titulo: 'Desfazer?', texto: 'Volta o valor de antes nos condomínios onde ninguém mudou de novo.', sim: 'Desfazer');
                    if (!ok) return;
                    try {
                      await ref.read(plataformaRepositoryProvider)!.desfazer(t.id);
                      if (context.mounted) mostrarSucesso(context, 'Desfeito onde ninguém mexeu depois.');
                    } catch (e) {
                      if (context.mounted) mostrarErro(context, e);
                    }
                  },
                )
              : null,
          children: [for (final i in t.itens) _LinhaItem(i)],
        ),
      );
}
