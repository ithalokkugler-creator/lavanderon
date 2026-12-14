import 'package:flutter/material.dart';

import '../tema/tema.dart';
import 'base.dart';
import 'maquina_widgets.dart' show LinhasIguais, colunasPara;

/// Um número do painel: valor grande, o que ele conta e um ícone.
class Kpi {
  const Kpi({required this.valor, required this.rotulo, required this.icone, required this.cor, this.sub});
  final String valor, rotulo;
  final String? sub;
  final IconData icone;
  final Color cor;
}

/// Cartões de números em linha, todos com a mesma altura. No celular, dois
/// por linha (um, com a letra do aparelho bem aumentada).
class GradeKpis extends StatelessWidget {
  const GradeKpis(this.kpis, {super.key});
  final List<Kpi> kpis;

  @override
  Widget build(BuildContext context) {
    final letra = (MediaQuery.textScalerOf(context).scale(10) / 10).clamp(1.0, 2.0);
    return LayoutBuilder(builder: (context, c) {
      final cabem = ((c.maxWidth + Medidas.espacoM) / (215 * letra + Medidas.espacoM)).floor();
      final colunas = colunasPara(kpis.length, letra > 1.35 ? cabem : (cabem < 2 ? 2 : cabem));
      // Estreito: ícone ao lado do número e o texto embaixo, na largura toda.
      final estreito = c.maxWidth / colunas < 215;
      return LinhasIguais(colunas: colunas, children: [for (final k in kpis) _CartaoKpi(k, estreito: estreito)]);
    });
  }
}

class _CartaoKpi extends StatelessWidget {
  const _CartaoKpi(this.k, {required this.estreito});
  final Kpi k;
  final bool estreito;

  @override
  Widget build(BuildContext context) {
    final tam = estreito ? 36.0 : 44.0;
    final icone = Container(
      width: tam,
      height: tam,
      decoration: BoxDecoration(color: Cores.fundoDe(k.cor), borderRadius: BorderRadius.circular(Medidas.raioPequeno)),
      child: Icon(k.icone, color: k.cor, size: tam * 0.55),
    );
    final valor = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Text(k.valor, maxLines: 1, style: Theme.of(context).textTheme.headlineSmall?.copyWith(height: 1.15)),
    );
    final textos = [
      Text(k.rotulo, style: const TextStyle(color: Cores.textoSuave, fontWeight: FontWeight.w700, fontSize: 13, height: 1.3)),
      if (k.sub != null) Text(k.sub!, style: TextStyle(color: k.cor, fontWeight: FontWeight.w800, fontSize: 12.5, height: 1.3)),
    ];
    return CartaoBase(
      padding: EdgeInsets.all(estreito ? 12 : Medidas.espaco),
      child: estreito
          ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [icone, const SizedBox(width: 10), Expanded(child: valor)]),
              const SizedBox(height: Medidas.espacoP),
              ...textos,
            ])
          : Row(children: [
              icone,
              const SizedBox(width: Medidas.espacoM),
              Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [valor, ...textos])),
            ]),
    );
  }
}
