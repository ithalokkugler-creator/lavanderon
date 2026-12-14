import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/texto.dart' show normalizarTexto, qtd;
import '../../dominio.dart';
import '../../tema/tema.dart';
import '../../util/fmt.dart';
import '../../widgets/base.dart';
import '../../widgets/kpi.dart';
import '../morador/conteudo_telas.dart';
import 'sindico_exportar.dart';
import 'sindico_shell.dart';

// ───────────────────────── Apartamentos ─────────────────────────

class ApartamentosSindicoTela extends ConsumerStatefulWidget {
  const ApartamentosSindicoTela({super.key});
  @override
  ConsumerState<ApartamentosSindicoTela> createState() => _ApartamentosState();
}

class _ApartamentosState extends ConsumerState<ApartamentosSindicoTela> {
  String? _sel;
  @override
  Widget build(BuildContext context) {
    final aptos = ref.watch(apartamentosProvider).value ?? const <Apartamento>[];
    final moradores = ref.watch(moradoresProvider).value ?? const <Morador>[];
    final existentes = aptos.where((a) => a.existe).toList();
    final ativos = existentes.where((a) => a.ativo).length;
    final sel = aptos.firstWhereOrNull((a) => a.id == _sel);
    final repo = ref.read(lavanderonRepositoryProvider);

    final grade = CartaoBase(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Toque num apartamento para ver os moradores e ativar ou suspender o acesso.', style: TextStyle(color: Cores.textoSuave)),
        const SizedBox(height: Medidas.espacoM),
        // Uma linha por andar (e por bloco), montada pela estrutura do
        // condomínio. Casas (sem andar) ficam numa linha só.
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final linha in _linhas(aptos))
              Row(children: [
                SizedBox(
                  width: 64,
                  child: Text(linha.$1, style: const TextStyle(fontWeight: FontWeight.w900, color: Cores.textoSuave)),
                ),
                for (final a in linha.$2)
                  Builder(builder: (_) {
                    final id = a.id;
                    final existe = a.existe;
                    final ativo = a.ativo;
                    final cor = !existe ? Cores.borda : (ativo ? Cores.livre : Cores.problema);
                    final texto = a.bloco != null && a.rotulo.startsWith('${a.bloco}-') ? a.rotulo.substring(a.bloco!.length + 1) : a.rotulo;
                    return Padding(
                      padding: const EdgeInsets.all(2),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: existe ? () => setState(() => _sel = id) : null,
                        child: Container(
                          constraints: const BoxConstraints(minWidth: Medidas.alvo),
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          height: MediaQuery.sizeOf(context).width < Medidas.breakTablet ? Medidas.alvo : 36,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: !existe ? const Color(0xFFF1F3F7) : Cores.fundoDe(cor),
                            border: Border.all(color: _sel == id ? Cores.marca : cor.withValues(alpha: existe ? 0.6 : 1), width: _sel == id ? 2.5 : 1),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(texto, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: existe ? cor : Cores.textoFraco)),
                        ),
                      ),
                    );
                  }),
              ]),
          ]),
        ),
        const SizedBox(height: Medidas.espacoM),
        const Wrap(spacing: 14, children: [
          _Ponto(Cores.livre, 'Ativo'),
          _Ponto(Cores.problema, 'Suspenso'),
          _Ponto(Cores.textoFraco, 'Número não existe'),
        ]),
      ]),
    );

    final detalhe = sel == null
        ? const CartaoBase(child: EstadoVazio(icone: Icons.touch_app_rounded, titulo: 'Selecione um apartamento'))
        : CartaoBase(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, spacing: Medidas.espacoP, runSpacing: 4, children: [
                Text('Apartamento ${sel.rotulo}', style: Theme.of(context).textTheme.titleLarge),
                Selo(cor: sel.ativo ? Cores.livre : Cores.problema, texto: sel.ativo ? 'Ativo' : 'Suspenso', forte: true),
              ]),
              TextoPartes([if (sel.bloco != null) 'Bloco ${sel.bloco}', if (sel.andar > 0) '${sel.andar}º andar'].join(' · '), style: const TextStyle(color: Cores.textoSuave, fontWeight: FontWeight.w700)),
              const SizedBox(height: Medidas.espacoM),
              const Text('Moradores', style: TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              for (final m in moradores.where((m) => m.aptoId == sel.id)) LinhaInfo(Icons.person_rounded, m.nome),
              if (!moradores.any((m) => m.aptoId == sel.id)) const Text('Nenhum morador cadastrado.', style: TextStyle(color: Cores.textoSuave)),
              const SizedBox(height: Medidas.espaco),
              BotaoAcao(
                rotulo: sel.ativo ? 'Suspender (não pagou)' : 'Ativar (pagou a mensalidade)',
                icone: sel.ativo ? Icons.block_rounded : Icons.check_circle_rounded,
                cor: sel.ativo ? Cores.problema : Cores.livre,
                onPressed: () async {
                  await repo.definirAptoAtivo(sel.id, !sel.ativo);
                  return true;
                },
                sucesso: sel.ativo ? 'Ap ${sel.rotulo} suspenso.' : 'Ap ${sel.rotulo} ativado.',
              ),
            ]),
          );

    return PaginaSindico(
      titulo: 'Apartamentos',
      subtitulo: [
        qtd(existentes.length, 'apartamento'),
        qtd(ativos, 'ativo'),
        qtd(existentes.length - ativos, 'suspenso'),
        qtd(moradores.length, 'morador', 'moradores'),
      ].join(' · '),
      filhos: [
        LayoutBuilder(builder: (context, c) {
          if (c.maxWidth >= 1150) {
            return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(flex: 3, child: grade), const SizedBox(width: Medidas.espaco), SizedBox(width: 340, child: detalhe)]);
          }
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [grade, const SizedBox(height: Medidas.espacoM), detalhe]);
        }),
      ],
    );
  }
}

/// Linhas da grade: (rótulo, apartamentos), do andar mais alto para o mais
/// baixo, bloco por bloco.
List<(String, List<Apartamento>)> _linhas(List<Apartamento> aptos) {
  final ordenados = [...aptos]..sort((a, b) => a.ordem != b.ordem ? a.ordem.compareTo(b.ordem) : a.id.compareTo(b.id));
  final blocos = ordenados.map((a) => a.bloco ?? '').toSet().toList()..sort();
  final linhas = <(String, List<Apartamento>)>[];
  for (final b in blocos) {
    final doBloco = ordenados.where((a) => (a.bloco ?? '') == b).toList();
    final andares = doBloco.map((a) => a.andar).toSet().toList()..sort((x, y) => y.compareTo(x));
    for (final andar in andares) {
      final rotulo = [if (b.isNotEmpty) b, andar > 0 ? '$andarº' : 'Casas'].join(' · ');
      linhas.add((rotulo, doBloco.where((a) => a.andar == andar).toList()));
    }
  }
  return linhas;
}

class _Ponto extends StatelessWidget {
  const _Ponto(this.cor, this.t);
  final Color cor;
  final String t;
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 12, height: 12, decoration: BoxDecoration(color: Cores.fundoDe(cor), border: Border.all(color: cor), borderRadius: BorderRadius.circular(3))),
        const SizedBox(width: 6),
        Text(t, style: const TextStyle(color: Cores.textoSuave, fontWeight: FontWeight.w700, fontSize: 12.5)),
      ]);
}

// ───────────────────────── Comunicados ─────────────────────────

class ComunicadosSindicoTela extends ConsumerWidget {
  const ComunicadosSindicoTela({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final agora = ref.horaDaTela();
    final todas = ref.watch(noticiasProvider).value ?? const <Noticia>[];
    // Fixados primeiro, depois os mais recentes.
    final lista = [...todas]..sort((a, b) {
        if (a.fixada != b.fixada) return a.fixada ? -1 : 1;
        return b.publicadaEm.compareTo(a.publicadaEm);
      });
    final repo = ref.read(lavanderonRepositoryProvider);
    Future<void> acao(Future<void> Function() f, String ok) async {
      try {
        await f();
        if (context.mounted) mostrarSucesso(context, ok);
      } catch (e) {
        if (context.mounted) mostrarErro(context, e);
      }
    }

    return PaginaSindico(
      titulo: 'Comunicados',
      subtitulo: 'Aparecem na aba Notícias dos moradores',
      acoes: [FilledButton.icon(onPressed: () => _formulario(context, ref), icon: const Icon(Icons.edit_rounded), label: const Text('Novo comunicado'))],
      filhos: [
        if (lista.isEmpty) const EstadoVazio(icone: Icons.campaign_rounded, titulo: 'Nenhum comunicado', texto: 'Toque em "Novo comunicado" para avisar os moradores.'),
        for (final n in lista)
          Padding(
            padding: const EdgeInsets.only(bottom: Medidas.entreCartoes),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              CartaoNoticia(noticia: n, agora: agora, onTap: () => _formulario(context, ref, existente: n)),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
                child: Builder(builder: (context) {
                  // No celular, sem ícones: as quatro ações cabem numa linha.
                  final celular = MediaQuery.sizeOf(context).width < Medidas.breakTablet;
                  Widget botao(IconData icone, String rotulo, VoidCallback onTap, {Color? cor}) {
                    final estilo = TextButton.styleFrom(foregroundColor: cor, padding: EdgeInsets.symmetric(horizontal: celular ? 8 : 12));
                    return celular
                        ? TextButton(style: estilo, onPressed: onTap, child: Text(rotulo))
                        : TextButton.icon(style: estilo, onPressed: onTap, icon: Icon(icone, size: 18), label: Text(rotulo));
                  }

                  final leituras = Padding(
                    padding: const EdgeInsets.symmetric(horizontal: Medidas.espacoP),
                    child: Text(
                      '${qtd(n.leituras, 'leitura')}${n.editadaEm != null ? ' · editado ${Fmt.relativo(n.editadaEm!, agora)}' : ''}',
                      style: const TextStyle(color: Cores.textoSuave, fontWeight: FontWeight.w800, fontSize: 12.5),
                    ),
                  );
                  final acoes = Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
                    if (!celular) leituras,
                    botao(Icons.edit_rounded, 'Editar', () => _formulario(context, ref, existente: n)),
                    botao(n.fixada ? Icons.push_pin_outlined : Icons.push_pin_rounded, n.fixada ? 'Desafixar' : 'Fixar no topo',
                        () => acao(() => repo.fixarNoticia(n.id, !n.fixada), n.fixada ? 'Comunicado solto do topo.' : 'Comunicado fixado no topo.')),
                    botao(Icons.copy_rounded, 'Duplicar', () => _formulario(context, ref, copiaDe: n)),
                    botao(Icons.delete_outline_rounded, 'Apagar', cor: Cores.problema, () async {
                      final ok = await confirmar(context, titulo: 'Apagar comunicado?', texto: '"${n.titulo}" some da aba Notícias de todos os moradores. Não dá para desfazer.', sim: 'Apagar', perigo: true);
                      if (ok) await acao(() => repo.apagarNoticia(n.id), 'Comunicado apagado.');
                    }),
                  ]);
                  return celular ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [leituras, acoes]) : acoes;
                }),
              ),
            ]),
          ),
      ],
    );
  }

  /// Novo comunicado, edição de um existente ou cópia de outro.
  void _formulario(BuildContext context, WidgetRef ref, {Noticia? existente, Noticia? copiaDe}) {
    final base = existente ?? copiaDe;
    final titulo = TextEditingController(text: base == null ? '' : (copiaDe != null ? '${base.titulo} (cópia)' : base.titulo));
    final corpo = TextEditingController(text: base?.corpo ?? '');
    var prio = base?.prioridade ?? PrioridadeNoticia.informativo;
    var fixar = base?.fixada ?? false;
    var avisarDeNovo = false;
    final editando = existente != null;
    showDialog<void>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          scrollable: true,
          title: Text(editando ? 'Editar comunicado' : 'Novo comunicado'),
          content: SizedBox(
            width: 620,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                GrupoChips(children: [
                  for (final p in PrioridadeNoticia.values)
                    ChoiceChip(label: Text(visualPrioridade(p).$3), selected: prio == p, onSelected: (_) => set(() => prio = p)),
                  FilterChip(label: const Text('Fixar no topo'), selected: fixar, onSelected: (v) => set(() => fixar = v)),
                ]),
                const SizedBox(height: Medidas.espacoM),
                TextField(controller: titulo, maxLength: 120, decoration: const InputDecoration(labelText: 'Título', counterText: '')),
                const SizedBox(height: 10),
                TextField(
                  controller: corpo,
                  maxLines: 8,
                  decoration: const InputDecoration(labelText: 'Texto', hintText: 'Use linha em branco entre parágrafos, "## " para subtítulo e "- " para lista.', alignLabelWithHint: true),
                ),
                const SizedBox(height: 10),
                if (editando)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: avisarDeNovo,
                    onChanged: (v) => set(() => avisarDeNovo = v ?? false),
                    title: const Text('Avisar os moradores da mudança', style: TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: const Text('Manda uma notificação "Comunicado atualizado". Use para mudanças importantes, como data ou horário.'),
                  )
                else
                  Text(prio == PrioridadeNoticia.urgente ? 'Urgente: todos recebem notificação e uma faixa aparece no início até lerem.' : 'Os moradores recebem notificação (informativos respeitam o horário silencioso das 22:00 às 07:00).',
                      style: const TextStyle(color: Cores.textoSuave, fontSize: 12.5)),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
            BotaoAcao(
              rotulo: editando ? 'Salvar alterações' : 'Publicar',
              expandir: false,
              onPressed: () async {
                if (titulo.text.trim().isEmpty) throw const AppErro('NAO_PERMITIDO', 'Escreva um título.');
                final repo = ref.read(lavanderonRepositoryProvider);
                if (editando) {
                  await repo.editarNoticia(id: existente.id, titulo: titulo.text.trim(), corpo: corpo.text.trim(), prioridade: prio, fixada: fixar, avisarDeNovo: avisarDeNovo);
                } else {
                  await repo.publicarNoticia(titulo: titulo.text.trim(), corpo: corpo.text.trim(), prioridade: prio, fixada: fixar);
                }
                if (c.mounted) Navigator.pop(c);
                return true;
              },
              sucesso: editando ? 'Comunicado atualizado.' : 'Comunicado publicado.',
            ),
          ],
        ),
      ),
    );
  }
}

// ───────────────────────── Estatísticas ─────────────────────────

class EstatisticasSindicoTela extends ConsumerWidget {
  const EstatisticasSindicoTela({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final est = ref.watch(estatisticasProvider);
    return PaginaSindico(
      titulo: 'Estatísticas',
      subtitulo: 'Últimos 30 dias',
      acoes: [
        if (ref.watch(sessaoProvider).pode(Permissoes.dadosExportar))
          OutlinedButton.icon(onPressed: () => exportarReservas(context), icon: const Icon(Icons.download_rounded), label: const Text('Exportar CSV')),
      ],
      filhos: [
        est.when(
          loading: () => const Padding(padding: EdgeInsets.all(60), child: Center(child: CircularProgressIndicator())),
          error: (e, _) => ErroAmigavel(erro: e, titulo: 'Não deu para calcular as estatísticas', onTentar: () => ref.invalidate(estatisticasProvider)),
          data: (e) => _Conteudo(e),
        ),
      ],
    );
  }
}

class _Conteudo extends StatelessWidget {
  const _Conteudo(this.e);
  final Estatisticas e;
  @override
  Widget build(BuildContext context) {
    final total = e.reservas30d.fold<int>(0, (s, x) => s + x.$2);
    final abertas = e.ocorrenciasAbertas.values.fold<int>(0, (s, x) => s + x);
    final comparecimento = e.taxaComparecimento30d;
    // A maior barra ocupa a linha toda e as outras são proporcionais a ela.
    final maisUsa = e.topAptos.fold<int>(1, (m, x) => math.max(m, x.$2));
    String porcento(double? v) => v == null ? '—' : '${(v * 100).round()}%';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      GradeKpis([
        Kpi(valor: '$total', rotulo: 'reservas em 30 dias', icone: Icons.event_rounded, cor: Cores.marca),
        Kpi(
          valor: porcento(comparecimento),
          rotulo: comparecimento == null ? 'comparecimento (sem usos ainda)' : 'comparecimento',
          icone: Icons.verified_rounded,
          cor: comparecimento == null || comparecimento >= 0.8 ? Cores.livre : Cores.reservada,
        ),
        Kpi(valor: porcento(e.ocupacaoHoje), rotulo: 'dos horários de hoje ocupados', icone: Icons.donut_large_rounded, cor: Cores.aguaEscura),
        Kpi(valor: '$abertas', rotulo: abertas == 1 ? 'ocorrência aberta' : 'ocorrências abertas', icone: Icons.assignment_late_rounded, cor: Cores.problema),
      ]),
      const SizedBox(height: Medidas.espaco),
      CartaoBase(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Reservas por dia', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: Medidas.espaco),
          SizedBox(
            height: 220,
            child: BarChart(BarChartData(
              maxY: (e.reservas30d.fold<int>(1, (m, x) => math.max(m, x.$2)) * 1.2).ceilToDouble(),
              borderData: FlBorderData(show: false),
              gridData: FlGridData(show: true, drawVerticalLine: false, getDrawingHorizontalLine: (_) => const FlLine(color: Cores.borda, strokeWidth: 1)),
              titlesData: FlTitlesData(
                topTitles: const AxisTitles(),
                rightTitles: const AxisTitles(),
                leftTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 30,
                    getTitlesWidget: (v, meta) => v == meta.max ? const SizedBox() : Text(v.toInt().toString(), style: const TextStyle(fontSize: 11, color: Cores.textoSuave)),
                  ),
                ),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    interval: 5,
                    getTitlesWidget: (v, _) {
                      final i = v.toInt();
                      if (i < 0 || i >= e.reservas30d.length || (e.reservas30d.length - 1 - i) % 5 != 0) return const SizedBox();
                      final d = e.reservas30d[i].$1;
                      return Padding(padding: const EdgeInsets.only(top: 6), child: Text('${d.day}/${d.month}', style: const TextStyle(fontSize: 11, color: Cores.textoSuave)));
                    },
                  ),
                ),
              ),
              barGroups: [
                for (final (i, x) in e.reservas30d.indexed)
                  BarChartGroupData(x: i, barRods: [BarChartRodData(toY: x.$2.toDouble(), color: Cores.marca, width: 9, borderRadius: BorderRadius.circular(3))]),
              ],
            )),
          ),
        ]),
      ),
      const SizedBox(height: Medidas.espaco),
      LayoutBuilder(builder: (context, c) {
        final mapa = _MapaCalor(e.mapaCalor);
        final uso = _UsoMaquinas(e.usoPorMaquina30d);
        return c.maxWidth >= 1000
            ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(flex: 3, child: mapa), const SizedBox(width: Medidas.espaco), Expanded(flex: 2, child: uso)])
            : Column(children: [mapa, const SizedBox(height: Medidas.espaco), uso]);
      }),
      const SizedBox(height: Medidas.espaco),
      CartaoBase(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Apartamentos que mais usam', style: Theme.of(context).textTheme.titleMedium),
          const Text('Reservas em 30 dias', style: TextStyle(color: Cores.textoSuave, fontSize: 13)),
          const SizedBox(height: 10),
          if (e.topAptos.isEmpty) const Text('Ninguém reservou nos últimos 30 dias.', style: TextStyle(fontWeight: FontWeight.w600)),
          for (final (i, (apto, n, ns)) in e.topAptos.take(8).indexed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(children: [
                SizedBox(width: 28, child: Text('${i + 1}º', style: const TextStyle(fontWeight: FontWeight.w900, color: Cores.textoSuave))),
                SizedBox(width: 70, child: Text('Ap $apto', style: const TextStyle(fontWeight: FontWeight.w800))),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(minHeight: 10, value: n / maisUsa, color: Cores.marca, backgroundColor: Cores.fundo),
                  ),
                ),
                const SizedBox(width: Medidas.espacoP),
                // Largura fixa: todas as barras têm o mesmo tamanho.
                SizedBox(
                  width: 92,
                  child: Text.rich(
                    TextSpan(children: [
                      TextSpan(text: '$n', style: const TextStyle(fontWeight: FontWeight.w800)),
                      if (ns > 0) TextSpan(text: ' · ${qtd(ns, 'falta')}', style: const TextStyle(color: Cores.problema, fontWeight: FontWeight.w800)),
                    ]),
                    textAlign: TextAlign.right,
                  ),
                ),
              ]),
            ),
        ]),
      ),
    ]);
  }
}

class _MapaCalor extends StatelessWidget {
  const _MapaCalor(this.dados);
  final List<List<int>> dados;
  static const _dias = ['Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb', 'Dom'];
  @override
  Widget build(BuildContext context) {
    final max = dados.expand((x) => x).fold<int>(1, math.max);
    return CartaoBase(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Quando a lavanderia lota', style: Theme.of(context).textTheme.titleMedium),
        const Text('Reservas por dia da semana e hora. Bom para escolher horário de manutenção.', style: TextStyle(color: Cores.textoSuave, fontSize: 13)),
        const SizedBox(height: Medidas.espacoM),
        LayoutBuilder(builder: (context, c) {
          final cel = ((c.maxWidth - 40) / 24).clamp(8.0, 30.0);
          return Column(children: [
            for (var d = 0; d < 7; d++)
              Row(children: [
                SizedBox(width: 40, child: Text(_dias[d], style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12, color: Cores.textoSuave))),
                for (var h = 0; h < 24; h++)
                  Tooltip(
                    message: '${_dias[d]} ${h.toString().padLeft(2, '0')}h: ${qtd(d < dados.length && h < dados[d].length ? dados[d][h] : 0, 'reserva')}',
                    child: Container(
                      width: cel - 2,
                      height: 20,
                      margin: const EdgeInsets.all(1),
                      decoration: BoxDecoration(
                        color: Color.lerp(const Color(0xFFEFF4FB), Cores.marca, (d < dados.length && h < dados[d].length ? dados[d][h] : 0) / max),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
              ]),
            const SizedBox(height: 4),
            Row(children: [
              const SizedBox(width: 40),
              for (final h in [0, 6, 12, 18]) SizedBox(width: cel * 6, child: Text('${h}h', style: const TextStyle(fontSize: 11, color: Cores.textoSuave))),
            ]),
          ]);
        }),
      ]),
    );
  }
}

class _UsoMaquinas extends StatelessWidget {
  const _UsoMaquinas(this.uso);
  final Map<String, int> uso;
  @override
  Widget build(BuildContext context) {
    final lista = uso.entries;
    final max = lista.fold<int>(1, (m, e) => math.max(m, e.value));
    return CartaoBase(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Uso por máquina', style: Theme.of(context).textTheme.titleMedium),
        const Text('Equilíbrio de desgaste', style: TextStyle(color: Cores.textoSuave, fontSize: 13)),
        const SizedBox(height: Medidas.espacoM),
        for (final e in lista)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [
              SizedBox(width: 96, child: Text(e.key, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13))),
              Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(99), child: LinearProgressIndicator(minHeight: 9, value: e.value / max, color: Cores.agua, backgroundColor: Cores.fundo))),
              SizedBox(width: 36, child: Text('${e.value}', textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w800))),
            ]),
          ),
      ]),
    );
  }
}

// ───────────────────────── Configurações ─────────────────────────

/// Uma regra editável: rótulo, explicação, valor e o que fazer ao tocar.
typedef _Item = (String rotulo, String? ajuda, String valor, Future<void> Function() editar, {String? trava, bool travada});

class ConfigSindicoTela extends ConsumerWidget {
  const ConfigSindicoTela({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ref.watch(configProvider).value;
    if (c == null) return const PaginaSindico(titulo: 'Configurações', filhos: []);
    final repo = ref.read(lavanderonRepositoryProvider);
    final travas = ref.watch(condominioProvider).value?.travas ?? const TravasRegras();
    // Dono/suporte em modo suporte: passa por cima das faixas (fica registrado).
    final plataforma = ref.watch(sessaoProvider).membro?.plataforma ?? false;

    Future<void> salvar(ConfigRegras nova) async {
      try {
        if (plataforma) {
          await repo.atualizarConfigPlataforma(nova);
          await ref.read(plataformaRepositoryProvider)?.registrar('suporte.regras', 'Mudou regras em modo suporte', condoId: ref.read(condoAbertoProvider));
        } else {
          await repo.atualizarConfig(nova);
        }
        if (context.mounted) mostrarSucesso(context, 'Salvo. A regra já vale para todos.');
      } catch (e) {
        if (context.mounted) mostrarErro(context, e);
      }
    }

    // Número com − / +, dentro da faixa que a CicloCerto liberou.
    _Item numero(String chave, String rotulo, String? ajuda, int valor, String Function(int) fmt, int min, int max, ConfigRegras Function(int) aplicar, {int passo = 1}) {
      final f = travas.de(chave);
      final travada = !plataforma && (f?.travada ?? false);
      if (!plataforma && f != null && !f.travada) {
        min = f.min.clamp(min, max);
        max = f.max.clamp(min, max);
      }
      return (
        rotulo,
        ajuda,
        fmt(valor),
        () async {
          if (travada) {
            await showDialog<void>(
              context: context,
              builder: (d) => AlertDialog(
                icon: const Icon(Icons.lock_rounded),
                title: Text(rotulo),
                content: const Text('Esta regra é definida pela CicloCerto para todos os condomínios. Se precisar mudar, fale com o suporte.'),
                actions: [FilledButton(onPressed: () => Navigator.pop(d), child: const Text('Entendi'))],
              ),
            );
            return;
          }
          final v = await _pedirNumero(context, titulo: rotulo, ajuda: ajuda, inicial: valor, min: min, max: max, passo: passo, fmt: fmt);
          if (v != null && v != valor) await salvar(aplicar(v));
        },
        trava: travada
            ? 'Definida pela CicloCerto'
            : (!plataforma && f != null ? 'Pode ficar entre ${fmt(min)} e ${fmt(max)}' : null),
        travada: travada,
      );
    }
    String vezes(int n) => qtd(n, 'vez', 'vezes');
    String min(int n) => Fmt.minutos(n);
    String antes(int n) => n == 0 ? 'só no horário' : '${Fmt.minutos(n)} antes';

    Future<void> hora(bool de) async {
      final atual = de ? c.bloqueioNoturnoDe : c.bloqueioNoturnoAte;
      final p = atual.split(':');
      final t = await showTimePicker(
        context: context,
        initialTime: TimeOfDay(hour: int.parse(p[0]), minute: int.parse(p[1])),
        helpText: de ? 'Bloqueio noturno começa às' : 'Bloqueio noturno vai até',
        builder: (c, child) => MediaQuery(data: MediaQuery.of(c).copyWith(alwaysUse24HourFormat: true), child: child!),
      );
      if (t == null) return;
      final s = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
      await salvar(de ? c.copyWith(bloqueioNoturnoDe: s) : c.copyWith(bloqueioNoturnoAte: s));
    }

    String progs(TipoMaquina t) => (c.programas[t] ?? const <Programa>[]).map((p) => '${p.nome} ${p.minutos}').join(' · ');
    _Item ciclos(TipoMaquina t) => (
          t == TipoMaquina.lavadora ? 'Ciclos da lavadora' : 'Ciclos da secadora',
          'Aparecem como opção ao reservar e ao confirmar o uso.',
          progs(t),
          () async {
            final nova = await _editarCiclos(context, t, c.programas[t] ?? const [], c.duracaoMaxMin);
            if (nova != null) await salvar(c.copyWith(programas: {...c.programas, t: nova}));
          },
          trava: null,
          travada: false,
        );

    return PaginaSindico(
      titulo: 'Configurações',
      subtitulo: 'Toque numa regra para mudar. Vale na hora para todos.',
      filhos: [
        LinhaResponsiva(minLargura: 380, filhos: [
          _Grupo('Limites por apartamento', Icons.apartment_rounded, [
            numero('lavagensSemana', 'Lavagens por semana', 'De segunda a domingo.', c.lavagensSemana, vezes, 1, 50, (v) => c.copyWith(lavagensSemana: v)),
            numero('secagensSemana', 'Secagens por semana', 'De segunda a domingo.', c.secagensSemana, vezes, 1, 50, (v) => c.copyWith(secagensSemana: v)),
            numero('lavagensDia', 'Lavagens por dia', null, c.lavagensDia, vezes, 1, 20, (v) => c.copyWith(lavagensDia: v)),
            numero('secagensDia', 'Secagens por dia', null, c.secagensDia, vezes, 1, 20, (v) => c.copyWith(secagensDia: v)),
            numero('futurasMax', 'Reservas futuras ao mesmo tempo', null, c.futurasMax, (n) => '$n', 1, 30, (v) => c.copyWith(futurasMax: v)),
          ]),
          _Grupo('Tempo de cada reserva', Icons.hourglass_bottom_rounded, [
            numero('duracaoMaxMin', 'Tempo máximo por reserva', 'O ciclo mais longo que alguém pode reservar de uma vez. Uma reserva ocupa quantos horários o ciclo precisar.', c.duracaoMaxMin, min, 30, 360, (v) => c.copyWith(duracaoMaxMin: v), passo: 15),
            numero('slotMin', 'Duração de cada horário', 'Tamanho dos horários da grade (60 min = 1 horário por hora).', c.slotMin, min, 30, 120, (v) => c.copyWith(slotMin: v), passo: 30),
            numero('antecedenciaDias', 'Antecedência máxima', 'Até quantos dias antes dá para reservar.', c.antecedenciaDias, (n) => qtd(n, 'dia'), 1, 30, (v) => c.copyWith(antecedenciaDias: v)),
          ]),
          _Grupo('Confirmação de uso', Icons.task_alt_rounded, [
            numero('toleranciaMin', 'Tolerância para confirmar', 'Depois do início do horário. Sem confirmação nesse tempo, a reserva é perdida e a máquina liberada.', c.toleranciaMin, min, 5, 60, (v) => c.copyWith(toleranciaMin: v), passo: 5),
            numero('checkinAntesMin', 'Pode confirmar a partir de', 'Quanto antes do horário o morador já pode confirmar.', c.checkinAntesMin, antes, 0, 60, (v) => c.copyWith(checkinAntesMin: v), passo: 5),
            numero('avisoAntesMin', 'Aviso antes de ficar pronta', null, c.avisoAntesMin, min, 0, 30, (v) => c.copyWith(avisoAntesMin: v)),
          ]),
          _Grupo('Ciclos', Icons.timer_rounded, [ciclos(TipoMaquina.lavadora), ciclos(TipoMaquina.secadora)]),
          _Grupo('Roupas', Icons.inventory_2_rounded, [
            numero('prazoRetiradaMin', 'Prazo para retirar a roupa', 'Depois desse prazo, outro morador pode retirar a roupa pronta e deixar no balcão.', c.prazoRetiradaMin, min, 0, 120, (v) => c.copyWith(prazoRetiradaMin: v), passo: 5),
          ]),
          _Grupo('Problemas relatados à noite', Icons.nightlight_round, [
            ('A partir de', 'Problema relatado a partir desse horário deixa a máquina bloqueada até a manhã seguinte.', c.bloqueioNoturnoDe, () => hora(true), trava: null, travada: false),
            ('Bloqueada até', null, c.bloqueioNoturnoAte, () => hora(false), trava: null, travada: false),
          ]),
        ]),
        const SizedBox(height: Medidas.espaco),
        CartaoBase(
          cor: Cores.fundoDe(Cores.agua),
          child: const Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(Icons.info_outline_rounded, color: Cores.pronta),
            SizedBox(width: Medidas.espacoM),
            Expanded(
              child: Text(
                'Regras fixas: dá para reservar em qualquer hora do dia; advertências e suspensões nunca são automáticas (o morador só recebe o aviso "o síndico foi informado" quando a dedução é confiável); reservas afetadas por problemas são realocadas automaticamente.',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ]),
        ),
      ],
    );
  }
}

class _Grupo extends StatelessWidget {
  const _Grupo(this.titulo, this.icone, this.itens);
  final String titulo;
  final IconData icone;
  final List<_Item> itens;
  @override
  Widget build(BuildContext context) => CartaoBase(
        padding: const EdgeInsets.fromLTRB(16, 16, 8, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [Icon(icone, color: Cores.marca), const SizedBox(width: 10), Expanded(child: Text(titulo, style: Theme.of(context).textTheme.titleMedium))]),
          const SizedBox(height: 6),
          for (final (rotulo, ajuda, valor, editar, trava: trava, travada: travada) in itens)
            InkWell(
              borderRadius: BorderRadius.circular(Medidas.raioPequeno),
              onTap: editar,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(rotulo, style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text(valor, style: const TextStyle(fontWeight: FontWeight.w900, color: Cores.marca)),
                      if (ajuda != null) Text(ajuda, style: const TextStyle(color: Cores.textoSuave, fontSize: 12.5)),
                      if (trava != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            Icon(travada ? Icons.lock_rounded : Icons.straighten_rounded, size: 14, color: Cores.textoFraco),
                            const SizedBox(width: 4),
                            Flexible(child: Text(trava, style: const TextStyle(color: Cores.textoFraco, fontSize: 12, fontWeight: FontWeight.w700))),
                          ]),
                        ),
                    ]),
                  ),
                  const SizedBox(width: Medidas.espacoP),
                  OutlinedButton.icon(
                    onPressed: editar,
                    style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 12)),
                    icon: Icon(travada ? Icons.lock_rounded : Icons.edit_rounded, size: 18),
                    label: Text(travada ? 'Travada' : 'Mudar'),
                  ),
                ]),
              ),
            ),
        ]),
      );
}

Future<int?> _pedirNumero(BuildContext context,
    {required String titulo, String? ajuda, required int inicial, required int min, required int max, int passo = 1, required String Function(int) fmt}) {
  var v = inicial.clamp(min, max);
  return showDialog<int>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        scrollable: true,
        title: Text(titulo),
        content: SizedBox(
          width: 380,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (ajuda != null) ...[Text(ajuda, style: const TextStyle(color: Cores.textoSuave)), const SizedBox(height: Medidas.espaco)],
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              IconButton.filledTonal(iconSize: 28, onPressed: v > min ? () => set(() => v = (v - passo).clamp(min, max)) : null, icon: const Icon(Icons.remove)),
              Flexible(child: SizedBox(width: 150, child: Text(fmt(v), textAlign: TextAlign.center, style: Theme.of(c).textTheme.headlineSmall))),
              IconButton.filledTonal(iconSize: 28, onPressed: v < max ? () => set(() => v = (v + passo).clamp(min, max)) : null, icon: const Icon(Icons.add)),
            ]),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(c, v), child: const Text('Salvar')),
        ],
      ),
    ),
  );
}

/// Lista de ciclos (nome + minutos), com adicionar e remover.
Future<List<Programa>?> _editarCiclos(BuildContext context, TipoMaquina t, List<Programa> atuais, int maxMin) {
  final linhas = [for (final p in atuais) (TextEditingController(text: p.nome), p.minutos)];

  /// Confere antes de fechar: cada ciclo com nome, e nenhum nome repetido.
  List<Programa> conferidos() {
    final vistos = <String>{};
    return [
      for (final (nome, m) in linhas)
        if (nome.text.trim().isEmpty)
          throw const AppErro('CICLO', 'Todo ciclo precisa de um nome.')
        else if (!vistos.add(normalizarTexto(nome.text)))
          throw AppErro('CICLO', 'Há dois ciclos chamados "${nome.text.trim()}". Use nomes diferentes.')
        else
          Programa(nome.text.trim(), m),
    ];
  }

  /// "Novo ciclo", "Novo ciclo 2"...: nunca começa repetido.
  String nomeNovo() {
    final usados = {for (final (n, _) in linhas) normalizarTexto(n.text)};
    for (var i = 1;; i++) {
      final nome = i == 1 ? 'Novo ciclo' : 'Novo ciclo $i';
      if (!usados.contains(normalizarTexto(nome))) return nome;
    }
  }

  return showDialog<List<Programa>>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        scrollable: true,
        title: Text(t == TipoMaquina.lavadora ? 'Ciclos da lavadora' : 'Ciclos da secadora'),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Use o tempo que aparece no visor da máquina. Máximo: ${Fmt.minutos(maxMin)} (o tempo máximo por reserva).', style: const TextStyle(color: Cores.textoSuave)),
              const SizedBox(height: Medidas.espacoM),
              for (var i = 0; i < linhas.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: Medidas.entreCartoes),
                  child: Row(children: [
                    Expanded(child: TextField(controller: linhas[i].$1, maxLength: 24, decoration: const InputDecoration(labelText: 'Nome', isDense: true, counterText: ''))),
                    IconButton(
                      onPressed: linhas[i].$2 > 5 ? () => set(() => linhas[i] = (linhas[i].$1, linhas[i].$2 - 5)) : null,
                      icon: const Icon(Icons.remove_circle_outline_rounded),
                    ),
                    SizedBox(width: 64, child: Text(Fmt.minutos(linhas[i].$2), textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800))),
                    IconButton(
                      onPressed: linhas[i].$2 + 5 <= maxMin ? () => set(() => linhas[i] = (linhas[i].$1, linhas[i].$2 + 5)) : null,
                      icon: const Icon(Icons.add_circle_outline_rounded),
                    ),
                    IconButton(
                      tooltip: 'Remover',
                      onPressed: linhas.length > 1 ? () => set(() => linhas.removeAt(i)) : null,
                      icon: const Icon(Icons.delete_outline_rounded, color: Cores.problema),
                    ),
                  ]),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => set(() => linhas.add((TextEditingController(text: nomeNovo()), 60.clamp(5, maxMin)))),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Adicionar ciclo'),
                ),
              ),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
          BotaoAcao(
            rotulo: 'Salvar',
            expandir: false,
            onPressed: () async {
              Navigator.pop(c, conferidos());
              return true;
            },
          ),
        ],
      ),
    ),
  );
}
