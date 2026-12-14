import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../dominio.dart';
import '../estado.dart';
import '../fluxos/relatar_paginas.dart';
import '../tema/tema.dart';
import '../util/fmt.dart';
import '../util/navegacao.dart';
import 'base.dart';

/// Lista pública "Roupas retiradas" (6.10). Não mostra quem retirou;
/// o apartamento dono só vê a marca "Suas".
class ListaRoupasRetiradas extends ConsumerWidget {
  const ListaRoupasRetiradas({super.key, this.rotaVerTodas, this.limite = 3, this.obterContexto, this.enxuta = false});
  final String? rotaVerTodas;
  final int limite;
  final Future<ContextoAcao?> Function()? obterContexto;

  /// Sem a frase de explicação, onde a altura é contada (tablet).
  final bool enxuta;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final agora = ref.horaDaTela();
    final todas = (ref.watch(roupasRetiradasProvider).value ?? const <RoupaRetirada>[]).where((r) => r.recolhidaEm == null).toList()
      ..sort((a, b) => b.desde.compareTo(a.desde));
    final ctxAtual = ref.watch(contextoAcaoProvider);
    final lista = todas.take(limite).toList();

    Future<void> pegar(RoupaRetirada r) async {
      final ctx = obterContexto == null ? ctxAtual : await obterContexto!();
      if (ctx == null || !context.mounted) return;
      try {
        exigirMesmaPessoa(ref, ctx);
        await ref.read(lavanderonRepositoryProvider).roupaRecolhida(r.id, ctx.quem);
        if (context.mounted) mostrarSucesso(context, 'Combinado! Registro encerrado.');
      } catch (e) {
        if (context.mounted) mostrarErro(context, e);
      }
    }

    return CartaoBase(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.inventory_2_rounded, color: Cores.semRegistro),
          const SizedBox(width: Medidas.espacoP),
          Expanded(child: Text('Roupas retiradas', style: Theme.of(context).textTheme.titleMedium)),
          if (todas.isNotEmpty) Selo(cor: Cores.semRegistro, texto: '${todas.length}'),
        ]),
        if (!enxuta) ...[
          const SizedBox(height: 4),
          const Text('Roupas que alguém tirou da máquina e estão esperando o dono.', style: TextStyle(color: Cores.textoSuave, fontSize: 13)),
        ],
        const SizedBox(height: 4),
        if (lista.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Row(children: [Icon(Icons.check_circle_outline, color: Cores.livre), SizedBox(width: Medidas.espacoP), Expanded(child: Text('Nenhuma roupa esperando.', style: TextStyle(fontWeight: FontWeight.w700)))]),
          ),
        for (final r in lista)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: _ItemRoupa(
              roupa: r,
              agora: agora,
              minha: ctxAtual != null && r.donoApto == ctxAtual.aptoId,
              onPegar: (ctxAtual != null && r.donoApto == ctxAtual.aptoId) || !r.donoConhecido || obterContexto != null ? () => pegar(r) : null,
            ),
          ),
        if (rotaVerTodas != null && todas.length > limite)
          Align(alignment: Alignment.centerRight, child: TextButton(onPressed: () => abrirTela(context, rotaVerTodas!), child: Text('Ver todas (${todas.length})'))),
      ]),
    );
  }
}

class _ItemRoupa extends StatelessWidget {
  const _ItemRoupa({required this.roupa, required this.agora, required this.minha, this.onPegar});
  final RoupaRetirada roupa;
  final DateTime agora;
  final bool minha;
  final VoidCallback? onPegar;
  @override
  Widget build(BuildContext context) {
    final textos = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 6, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text('${roupa.maquinaNome} → ${roupa.localTexto}', style: const TextStyle(fontWeight: FontWeight.w800, height: 1.25)),
        if (minha) const Selo(cor: Cores.semRegistro, texto: 'Suas', forte: true),
      ]),
      Text('desde ${Fmt.hora(roupa.desde)} (${Fmt.relativo(roupa.desde, agora)})${roupa.donoConhecido ? '' : ' · dono desconhecido'}',
          style: const TextStyle(color: Cores.textoSuave, fontSize: 12.5)),
    ]);
    final botao = onPegar == null ? null : TextButton(onPressed: onPegar, child: Text(minha ? 'Já peguei' : 'São minhas'));
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: minha ? Cores.fundoDe(Cores.semRegistro) : Cores.fundo,
        borderRadius: BorderRadius.circular(Medidas.raioMedio),
        border: Border.all(color: minha ? Cores.semRegistro.withValues(alpha: 0.4) : Cores.borda),
      ),
      child: LayoutBuilder(builder: (context, c) {
        // Coluna estreita (tablet): o botão desce, em vez de espremer o texto.
        final estreita = c.maxWidth < 320;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            IconeLocal(roupa.local, cor: Cores.semRegistro),
            const SizedBox(width: 10),
            Expanded(child: textos),
            if (!estreita) ?botao,
          ]),
          if (estreita && botao != null) Align(alignment: Alignment.centerRight, child: botao),
        ]);
      }),
    );
  }
}
