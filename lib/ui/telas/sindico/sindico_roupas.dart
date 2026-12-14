import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/texto.dart' show qtd;
import '../../dominio.dart';
import '../../fluxos/relatar_paginas.dart' show IconeLocal;
import '../../tema/tema.dart';
import '../../util/fmt.dart';
import '../../widgets/base.dart';
import 'sindico_shell.dart';

/// Roupas que alguém tirou da máquina e ninguém buscou ainda. O síndico vê de quem
/// parecem ser e dá baixa quando são entregues.
class RoupasSindicoTela extends ConsumerWidget {
  const RoupasSindicoTela({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final agora = ref.horaDaTela();
    final dados = ref.watch(roupasRetiradasProvider);
    final todas = dados.value ?? const <RoupaRetirada>[];
    final esperando = todas.where((r) => !r.recolhida).sortedBy<DateTime>((r) => r.desde).toList();
    final pode = ref.watch(sessaoProvider).pode(Permissoes.ocorrenciasResolver);
    return PaginaSindico(
      titulo: 'Roupas retiradas',
      subtitulo: dados.hasValue ? (esperando.isEmpty ? 'Nenhuma esperando o dono' : '${qtd(esperando.length, 'roupa')} esperando o dono') : null,
      filhos: [
        if (esperando.isEmpty)
          dados.hasError
              ? ErroAmigavel(erro: dados.error!, onTentar: () => ref.invalidate(roupasRetiradasProvider))
              : CarregandoOuNada(
                  carregando: !dados.hasValue,
                  vazio: const EstadoVazio(
                    icone: Icons.inventory_2_rounded,
                    titulo: 'Nenhuma roupa esperando',
                    texto: 'Quando alguém tirar a roupa de outra pessoa da máquina, ela aparece aqui até ser buscada.',
                  ),
                ),
        for (final r in esperando) _Linha(r, agora, onBaixa: pode ? () => _baixa(context, ref, r) : null),
      ],
    );
  }

  Future<void> _baixa(BuildContext context, WidgetRef ref, RoupaRetirada r) async {
    final ok = await confirmar(
      context,
      titulo: 'Dar baixa nesta roupa?',
      texto: '${r.maquinaNome}, ${r.localTexto}. Use quando a roupa foi entregue ao dono ou deixada na portaria. Ela sai da lista de todos.',
      sim: 'Dar baixa',
    );
    if (!ok) return;
    try {
      await ref.read(lavanderonRepositoryProvider).darBaixaRoupa(r.id);
      if (context.mounted) mostrarSucesso(context, 'Baixa registrada.');
    } catch (e) {
      if (context.mounted) mostrarErro(context, e);
    }
  }
}

class _Linha extends StatelessWidget {
  const _Linha(this.r, this.agora, {this.onBaixa});
  final RoupaRetirada r;
  final DateTime agora;
  final VoidCallback? onBaixa;

  @override
  Widget build(BuildContext context) {
    final atrasada = agora.difference(r.desde).inHours >= 24;
    final cor = atrasada ? Cores.problema : Cores.semRegistro;
    final texto = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('${r.maquinaNome} → ${r.localTexto}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
      Text(r.donoConhecido && r.donoApto != null ? 'Parece ser do Ap ${r.donoApto}' : 'Dono desconhecido', style: const TextStyle(fontWeight: FontWeight.w600)),
      Text(
        'Desde ${Fmt.dia(r.desde, agora).toLowerCase()}, ${Fmt.hora(r.desde)} (${Fmt.relativo(r.desde, agora)})',
        style: const TextStyle(color: Cores.textoSuave, fontSize: 13),
      ),
      if (r.antecipada || atrasada) ...[
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 4, children: [
          if (atrasada) const Selo(cor: Cores.problema, texto: 'Mais de 24 h'),
          if (r.antecipada) const Selo(cor: Cores.reservada, texto: 'Retirada antes do prazo'),
        ]),
      ],
    ]);
    final botao = onBaixa == null
        ? null
        : OutlinedButton.icon(onPressed: onBaixa, icon: const Icon(Icons.task_alt_rounded, size: 20), label: const Text('Dar baixa'));
    return Padding(
      padding: const EdgeInsets.only(bottom: Medidas.entreCartoes),
      child: CartaoBase(
        padding: const EdgeInsets.all(14),
        child: LayoutBuilder(
          builder: (context, c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(color: Cores.fundoDe(cor), borderRadius: BorderRadius.circular(Medidas.raioMedio)),
                alignment: Alignment.center,
                child: IconeLocal(r.local, cor: cor),
              ),
              const SizedBox(width: Medidas.espacoM),
              Expanded(child: texto),
              if (botao != null && c.maxWidth >= 520) botao,
            ]),
            if (botao != null && c.maxWidth < 520) ...[const SizedBox(height: Medidas.espacoM), botao],
          ]),
        ),
      ),
    );
  }
}
