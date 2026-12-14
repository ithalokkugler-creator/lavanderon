import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/texto.dart' show qtd;
import '../../dominio.dart';
import '../../estado.dart';
import '../../tema/tema.dart';
import '../../util/fmt.dart';
import '../../util/navegacao.dart';
import '../../fluxos/fluxos.dart';
import '../../widgets/base.dart';
import '../../widgets/kpi.dart';
import '../../widgets/reserva_widgets.dart';
import '../../widgets/roupa_widgets.dart';
import 'aviso_roupa_opcao.dart';
import 'shell_morador.dart';

class MaisTela extends ConsumerWidget {
  const MaisTela({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = ref.watch(sessaoProvider).morador;
    if (m == null) return const SizedBox();
    final avisos = ref.watch(avisosProvider(m.aptoId)).value ?? const <Aviso>[];
    final naoLidos = avisos.where((a) => !a.lido).length;
    final conduta = ref.watch(avisosCondutaProvider(m.aptoId)).value ?? const <Ocorrencia>[];
    final apto = (ref.watch(apartamentosProvider).value ?? const <Apartamento>[]).firstWhereOrNull((a) => a.id == m.aptoId);
    final conta = ref.watch(contaEquipeProvider);
    final ondeMora = [
      '${MediaQuery.sizeOf(context).width < MediaQuery.textScalerOf(context).scale(360) ? 'Ap' : 'Apartamento'} ${apto?.rotulo ?? m.aptoId}',
      if (apto?.bloco != null) 'Bloco ${apto!.bloco}',
      if ((apto?.andar ?? 0) > 0) '${apto!.andar}º andar',
    ].join(' · ');
    final itens = [
      (Icons.event_note_rounded, 'Minhas reservas', 'Próximas reservas do apartamento', '/m/reservas', 0),
      (Icons.history_rounded, 'Histórico', 'Lavagens e secagens, com resumo do mês', '/m/historico', 0),
      (Icons.notifications_rounded, 'Avisos', 'Tudo que o sistema te avisou', '/m/avisos', naoLidos),
      (Icons.inventory_2_rounded, 'Roupas retiradas', 'Roupas fora da máquina esperando o dono', '/m/roupas', 0),
      (Icons.assignment_rounded, 'Minhas ocorrências', 'Problemas que você relatou', '/m/ocorrencias', 0),
      // Só para quem recebeu algum: não assusta os outros.
      if (conduta.isNotEmpty)
        (Icons.gavel_rounded, 'Avisos de conduta', 'Do síndico, com espaço para a sua resposta', '/m/conduta', conduta.where((o) => o.aberta && o.respostaApto == null).length),
      (Icons.lightbulb_rounded, 'Sugestões', 'Ideias para o app e a lavanderia', '/m/sugestoes', 0),
    ];
    return PaginaMorador(titulo: 'Mais', filhos: [
      CartaoBase(
        padding: const EdgeInsets.all(20),
        child: Row(children: [
          CircleAvatar(radius: 28, backgroundColor: Cores.marca, child: Text(m.nome.characters.first, style: const TextStyle(fontSize: 24, color: Colors.white, fontWeight: FontWeight.w900))),
          const SizedBox(width: Medidas.espaco),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(m.nome, style: Theme.of(context).textTheme.titleLarge),
              TextoPartes(ondeMora, style: const TextStyle(color: Cores.textoSuave, fontWeight: FontWeight.w700)),
            ]),
          ),
          OutlinedButton.icon(
            onPressed: () {
              ref.read(sessaoProvider.notifier).sair();
              context.go('/entrar');
            },
            icon: const Icon(Icons.logout_rounded),
            label: const Text('Sair'),
          ),
        ]),
      ),
      const SizedBox(height: Medidas.espaco),
      LayoutBuilder(builder: (context, c) {
        final cols = c.maxWidth >= 900 ? 3 : (c.maxWidth >= 560 ? 2 : 1);
        return Wrap(spacing: 12, runSpacing: 12, children: [
          for (final (ic, t, s, rota, n) in itens)
            SizedBox(
              width: (c.maxWidth - (cols - 1) * 12) / cols,
              child: CartaoBase(
                onTap: () => abrirTela(context, rota),
                child: Row(children: [
                  Contador(n, child: Container(width: 46, height: 46, decoration: BoxDecoration(color: Cores.fundoDe(Cores.marca), borderRadius: BorderRadius.circular(Medidas.raioMedio)), child: Icon(ic, color: Cores.marca))),
                  const SizedBox(width: Medidas.espacoM),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(t, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5)), Text(s, style: const TextStyle(color: Cores.textoSuave, fontSize: 13))])),
                  const Icon(Icons.chevron_right),
                ]),
              ),
            ),
        ]);
      }),
      const SizedBox(height: Medidas.espacoM),
      const OpcaoAvisoRoupa(),
      const SizedBox(height: 20),
      const CartaoBase(
        cor: Color(0xFFF7F9FC),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Privacidade', style: TextStyle(fontWeight: FontWeight.w800)),
          SizedBox(height: 4),
          Text('Guardamos só o número do apartamento e o primeiro nome. Outros moradores veem apenas o número do apartamento nas reservas, nunca o nome. Fale com o síndico para corrigir ou excluir seus dados.', style: TextStyle(color: Cores.textoSuave, fontSize: 13.5)),
        ]),
      ),
      if (conta != null) ...[
        const SizedBox(height: Medidas.espacoM),
        Center(
          child: TextButton.icon(
            onPressed: () => conta.trocarCondominio(),
            icon: const Icon(Icons.swap_horiz_rounded),
            label: const Text('Trocar de condomínio neste aparelho'),
          ),
        ),
      ],
    ]);
  }
}

class MinhasReservasTela extends ConsumerWidget {
  const MinhasReservasTela({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = ref.watch(sessaoProvider).morador;
    if (m == null) return const SizedBox(); // Saindo da conta.
    final agora = ref.horaDaTela();
    final lista = (ref.watch(reservasDoAptoProvider(m.aptoId)).value ?? const <Reserva>[])
        .where((r) => (r.status == StatusReserva.agendada || r.status == StatusReserva.emUso || r.status == StatusReserva.precisaAcao) && r.fim.isAfter(agora))
        .sortedBy((r) => r.inicio);
    final ctx = ref.watch(contextoAcaoProvider);
    return PaginaMorador(titulo: 'Minhas reservas', subtitulo: 'Todas as pessoas do Ap ${m.aptoId}', voltar: true, filhos: [
      if (lista.isEmpty) EstadoVazio(icone: Icons.event_available_rounded, titulo: 'Nenhuma reserva futura', acao: 'Reservar', onAcao: () => abrirTela(context, '/m/reservar')),
      for (final r in lista)
        Padding(
          padding: const EdgeInsets.only(bottom: Medidas.entreCartoes),
          child: LinhaReserva(
            reserva: r,
            agora: agora,
            onTap: () => abrirTela(context, '/m/reserva/${r.id}'),
            onCancelar: ctx == null || r.status != StatusReserva.agendada ? null : () => fluxoCancelar(context, ref, r, ctx),
          ),
        ),
      if (lista.isNotEmpty) ...[
        const SizedBox(height: Medidas.espacoP),
        FilledButton.icon(onPressed: () => abrirTela(context, '/m/reservar'), icon: const Icon(Icons.add_rounded), label: const Text('Fazer nova reserva')),
      ],
    ]);
  }
}

class HistoricoTela extends ConsumerStatefulWidget {
  const HistoricoTela({super.key});
  @override
  ConsumerState<HistoricoTela> createState() => _HistoricoTelaState();
}

class _HistoricoTelaState extends ConsumerState<HistoricoTela> {
  bool _soMinhas = false;
  @override
  Widget build(BuildContext context) {
    final m = ref.watch(sessaoProvider).morador;
    if (m == null) return const SizedBox(); // Saindo da conta.
    final agora = ref.horaDaTela();
    final todas = (ref.watch(reservasDoAptoProvider(m.aptoId)).value ?? const <Reserva>[])
        .where((r) => r.status != StatusReserva.agendada && r.status != StatusReserva.emUso && r.status != StatusReserva.precisaAcao)
        .where((r) => !_soMinhas || r.criadaPorNome == m.nome)
        .sortedBy((r) => r.inicio)
        .reversed
        .toList();
    final mes = todas.where((r) => r.inicio.month == agora.month && r.inicio.year == agora.year).toList();
    final concl = mes.where((r) => r.status == StatusReserva.concluida).toList();
    final noShow = mes.where((r) => r.status == StatusReserva.naoCompareceu).length;
    // Sem nenhum uso no mês não há o que medir.
    final taxa = (concl.length + noShow) == 0 ? null : (concl.length * 100 / (concl.length + noShow)).round();
    final maisUsada = groupBy(concl, (Reserva r) => r.maquinaNome).entries.sortedBy<num>((e) => -e.value.length).firstOrNull?.key ?? '—';
    final horario = groupBy(concl, (Reserva r) => r.inicio.hour).entries.sortedBy<num>((e) => -e.value.length).firstOrNull?.key;
    final porMes = groupBy(todas, (Reserva r) => dataComo(r.inicio, r.inicio.year, r.inicio.month));

    return PaginaMorador(titulo: 'Histórico', voltar: true, sobDemanda: true, acoes: [
      FilterChip(label: const Text('Só as minhas'), selected: _soMinhas, onSelected: (v) => setState(() => _soMinhas = v)),
    ], filhos: [
      GradeKpis([
        Kpi(valor: '${concl.where((r) => r.tipo == TipoMaquina.lavadora).length} + ${concl.where((r) => r.tipo == TipoMaquina.secadora).length}', rotulo: 'lavagens + secagens no mês', icone: Icons.local_laundry_service_rounded, cor: Cores.marca),
        Kpi(valor: taxa == null ? '—' : '$taxa%', rotulo: noShow == 0 ? 'comparecimento' : 'comparecimento · ${qtd(noShow, 'falta')}', icone: Icons.verified_rounded, cor: taxa == null || taxa >= 80 ? Cores.livre : Cores.reservada),
        Kpi(valor: maisUsada, rotulo: 'máquina mais usada', icone: Icons.star_rounded, cor: Cores.reservada),
        Kpi(valor: horario == null ? '—' : '${horario.toString().padLeft(2, '0')}h', rotulo: 'horário preferido', icone: Icons.schedule_rounded, cor: Cores.aguaEscura),
      ]),
      const SizedBox(height: 10),
      if (todas.isEmpty) const EstadoVazio(icone: Icons.history_rounded, titulo: 'Sem histórico ainda'),
      for (final e in porMes.entries) ...[
        TituloSecao(Fmt.dataLonga(e.key).split(' de ').skip(1).join(' de ').replaceFirstMapped(RegExp(r'^\w'), (x) => x[0]!.toUpperCase()), subtitulo: qtd(e.value.length, 'registro')),
        for (final r in e.value) Padding(padding: const EdgeInsets.only(bottom: 8), child: LinhaReserva(reserva: r, agora: agora)),
      ],
    ]);
  }
}

(IconData, Color) visualAviso(CategoriaAviso c) => switch (c) {
      CategoriaAviso.reserva => (Icons.event_rounded, Cores.reservada),
      CategoriaAviso.cronometro => (Icons.timer_rounded, Cores.pronta),
      CategoriaAviso.roupa => (Icons.inventory_2_rounded, Cores.semRegistro),
      CategoriaAviso.conduta => (Icons.gavel_rounded, Cores.problema),
      CategoriaAviso.ocorrencia => (Icons.build_circle_rounded, Cores.emUso),
      CategoriaAviso.sistema => (Icons.info_rounded, Cores.marca),
      CategoriaAviso.sindico => (Icons.admin_panel_settings_rounded, Cores.marca),
    };

class AvisosTela extends ConsumerWidget {
  const AvisosTela({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = ref.watch(sessaoProvider).morador;
    if (m == null) return const SizedBox(); // Saindo da conta.
    final agora = ref.horaDaTela();
    final lista = (ref.watch(avisosProvider(m.aptoId)).value ?? const <Aviso>[]).sortedBy((a) => a.criadoEm).reversed.toList();
    final repo = ref.read(lavanderonRepositoryProvider);
    return PaginaMorador(
      titulo: 'Avisos',
      voltar: true,
      sobDemanda: true,
      acoes: [
        if (lista.any((a) => !a.lido))
          TextButton(
            onPressed: () async {
              try {
                await repo.marcarAvisosLidos([for (final a in lista) if (!a.lido) a.id]);
              } catch (e) {
                if (context.mounted) mostrarErro(context, e);
              }
            },
            // Na tela mais estreita o texto inteiro cortava o título.
            child: Text(MediaQuery.sizeOf(context).width < MediaQuery.textScalerOf(context).scale(360) ? 'Marcar lidos' : 'Marcar todos como lidos'),
          ),
      ],
      filhos: [
        if (lista.isEmpty) const EstadoVazio(icone: Icons.notifications_none_rounded, titulo: 'Nenhum aviso'),
        for (final a in lista)
          Padding(
            padding: const EdgeInsets.only(bottom: Medidas.entreCartoes),
            child: Builder(builder: (context) {
              final (ic, cor) = visualAviso(a.categoria);
              return CartaoBase(
                cor: a.lido ? Colors.white : const Color(0xFFF5F9FF),
                corBorda: a.lido ? null : Cores.marca.withValues(alpha: 0.25),
                onTap: () {
                  // Sem internet, o aviso só continua como não lido.
                  if (!a.lido) repo.marcarAvisoLido(a.id).ignore();
                  final rota = a.categoria == CategoriaAviso.conduta ? '/conduta' : a.rota;
                  if (rota != null) abrirTela(context, rota.startsWith('/m/') ? rota : '/m$rota');
                },
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Container(width: 40, height: 40, decoration: BoxDecoration(color: Cores.fundoDe(cor), borderRadius: BorderRadius.circular(Medidas.raioPequeno)), child: Icon(ic, color: cor, size: 22)),
                  const SizedBox(width: Medidas.espacoM),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(a.titulo, style: TextStyle(fontWeight: a.lido ? FontWeight.w700 : FontWeight.w900)),
                      const SizedBox(height: 2),
                      Text(a.corpoSemTitulo, style: const TextStyle(color: Cores.textoSuave, fontSize: 13.5)),
                      const SizedBox(height: 4),
                      Text(Fmt.relativo(a.criadoEm, agora), style: const TextStyle(color: Cores.textoFraco, fontSize: 12, fontWeight: FontWeight.w700)),
                    ]),
                  ),
                  if (!a.lido) Container(width: 9, height: 9, margin: const EdgeInsets.only(top: 6), decoration: const BoxDecoration(color: Cores.marca, shape: BoxShape.circle)),
                ]),
              );
            }),
          ),
      ],
    );
  }
}

class RoupasTela extends StatelessWidget {
  const RoupasTela({super.key});
  @override
  Widget build(BuildContext context) => const PaginaMorador(titulo: 'Roupas retiradas', voltar: true, filhos: [ListaRoupasRetiradas(limite: 50)]);
}

(String, Color) visualStatusOcorrencia(StatusOcorrencia s) => switch (s) {
      StatusOcorrencia.aberta => ('Aberta', Cores.problema),
      StatusOcorrencia.emAndamento => ('Em andamento', Cores.reservada),
      StatusOcorrencia.resolvida => ('Resolvida', Cores.livre),
      StatusOcorrencia.descartada => ('Descartada', Cores.indisponivel),
    };

String nomeTipoOcorrencia(TipoOcorrencia t) => switch (t) {
      TipoOcorrencia.maquina => 'Máquina',
      TipoOcorrencia.lavanderia => 'Lavanderia',
      TipoOcorrencia.usoIndevido => 'Uso indevido',
      TipoOcorrencia.roupaEsquecida => 'Roupa esquecida',
      TipoOcorrencia.roupaRetirada => 'Roupa retirada',
    };

class OcorrenciasMoradorTela extends ConsumerWidget {
  const OcorrenciasMoradorTela({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = ref.watch(sessaoProvider).morador;
    if (m == null) return const SizedBox(); // Saindo da conta.
    final agora = ref.horaDaTela();
    final lista = (ref.watch(ocorrenciasProvider).value ?? const <Ocorrencia>[]).where((o) => o.relatorApto == m.aptoId).sortedBy((o) => o.criadaEm).reversed.toList();
    return PaginaMorador(titulo: 'Minhas ocorrências', voltar: true, sobDemanda: true, filhos: [
      if (lista.isEmpty) const EstadoVazio(icone: Icons.assignment_turned_in_rounded, titulo: 'Nada relatado', texto: 'Quando você relatar um problema, ele aparece aqui com a resposta do síndico.'),
      for (final o in lista)
        Padding(
          padding: const EdgeInsets.only(bottom: Medidas.entreCartoes),
          child: Builder(builder: (context) {
            final (st, cor) = visualStatusOcorrencia(o.status);
            return CartaoBase(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Selo(cor: Cores.marca, texto: nomeTipoOcorrencia(o.tipo)),
                  const SizedBox(width: Medidas.espacoP),
                  Selo(cor: cor, texto: st),
                  const Spacer(),
                  Text(Fmt.relativo(o.criadaEm, agora), style: const TextStyle(color: Cores.textoFraco, fontSize: 12.5, fontWeight: FontWeight.w700)),
                ]),
                const SizedBox(height: 10),
                TextoPartes('${o.categoria}${o.maquinaNome == null ? '' : ' · ${o.maquinaNome}'}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5)),
                if (o.descricao != null) Text(o.descricao!, style: const TextStyle(color: Cores.textoSuave)),
                if (o.resposta != null) ...[
                  const SizedBox(height: 10),
                  _RespostaSindico(o.resposta!),
                ],
              ]),
            );
          }),
        ),
    ]);
  }
}

class _RespostaSindico extends StatelessWidget {
  const _RespostaSindico(this.texto);
  final String texto;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: Cores.fundoDe(Cores.marca), borderRadius: BorderRadius.circular(Medidas.raioPequeno)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.admin_panel_settings_rounded, color: Cores.marca, size: 20),
          const SizedBox(width: Medidas.espacoP),
          Expanded(child: Text('Síndico: $texto', style: const TextStyle(fontWeight: FontWeight.w600))),
        ]),
      );
}

String nomeStatusSugestao(StatusSugestao s) => switch (s) {
      StatusSugestao.recebida => 'Recebida',
      StatusSugestao.emAvaliacao => 'Em avaliação',
      StatusSugestao.planejada => 'Planejada',
      StatusSugestao.implementada => 'Implementada',
      StatusSugestao.recusada => 'Não será feita',
    };

Color corStatusSugestao(StatusSugestao s) => switch (s) {
      StatusSugestao.recebida => Cores.textoSuave,
      StatusSugestao.emAvaliacao => Cores.reservada,
      StatusSugestao.planejada => Cores.marcaClara,
      StatusSugestao.implementada => Cores.livre,
      StatusSugestao.recusada => Cores.indisponivel,
    };

class SugestoesTela extends ConsumerWidget {
  const SugestoesTela({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ctx = ref.watch(contextoAcaoProvider);
    final sugestoes = ref.watch(sugestoesProvider);
    final lista = (sugestoes.value ?? const <Sugestao>[]).sortedBy<num>((s) => -s.votos);
    return PaginaMorador(
      titulo: 'Sugestões',
      subtitulo: 'Vote nas ideias que você quer ver',
      voltar: true,
      filhos: [
        if (ctx != null)
          Padding(
            padding: const EdgeInsets.only(bottom: Medidas.espacoM),
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(foregroundColor: Cores.marca),
              onPressed: () => _nova(context, ref, ctx),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Nova sugestão'),
            ),
          ),
        if (lista.isEmpty)
          CarregandoOuNada(
            carregando: sugestoes.isLoading && !sugestoes.hasValue,
            vazio: const EstadoVazio(icone: Icons.lightbulb_outline_rounded, titulo: 'Nenhuma sugestão ainda', texto: 'Toque em "Nova sugestão" para dar a primeira ideia.'),
          ),
        for (final s in lista)
          Padding(
            padding: const EdgeInsets.only(bottom: Medidas.entreCartoes),
            child: CartaoBase(
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Column(children: [
                  IconButton.filledTonal(
                    isSelected: s.votadaPor(ctx?.quem.id),
                    selectedIcon: const Icon(Icons.thumb_up_alt_rounded),
                    icon: const Icon(Icons.thumb_up_alt_outlined),
                    tooltip: s.votadaPor(ctx?.quem.id) ? 'Tirar meu voto' : 'Votar nesta ideia',
                    onPressed: ctx == null
                        ? null
                        : () async {
                            try {
                              await ref.read(lavanderonRepositoryProvider).votarSugestao(s.id, ctx.quem);
                            } catch (e) {
                              if (context.mounted) mostrarErro(context, e);
                            }
                          },
                  ),
                  Text('${s.votos}', style: const TextStyle(fontWeight: FontWeight.w900)),
                ]),
                const SizedBox(width: Medidas.espacoM),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Wrap(spacing: 8, runSpacing: 6, children: [Selo(cor: corStatusSugestao(s.status), texto: nomeStatusSugestao(s.status)), Selo(cor: Cores.marca, texto: s.categoria)]),
                    const SizedBox(height: Medidas.espacoP),
                    Text(s.titulo, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5)),
                    Text(s.descricao, style: const TextStyle(color: Cores.textoSuave)),
                    if (s.resposta != null) ...[const SizedBox(height: 10), _RespostaSindico(s.resposta!)],
                  ]),
                ),
              ]),
            ),
          ),
      ],
    );
  }

  void _nova(BuildContext context, WidgetRef ref, ContextoAcao ctx) {
    final t = TextEditingController(), d = TextEditingController();
    var cat = 'Aplicativo';
    showDialog(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          scrollable: true,
          title: const Text('Nova sugestão'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              GrupoChips(children: [
                for (final x in ['Aplicativo', 'Lavanderia', 'Regras', 'Outro']) ChoiceChip(label: Text(x), selected: cat == x, onSelected: (_) => set(() => cat = x)),
              ]),
              const SizedBox(height: Medidas.espacoM),
              TextField(controller: t, maxLength: 80, decoration: const InputDecoration(labelText: 'Título', counterText: '')),
              const SizedBox(height: 10),
              TextField(controller: d, maxLines: 3, maxLength: 1000, decoration: const InputDecoration(labelText: 'Descreva a ideia', counterText: '')),
            ])),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
            BotaoAcao(
              rotulo: 'Enviar',
              expandir: false,
              onPressed: () async {
                if (t.text.trim().isEmpty) throw const AppErro('TITULO', 'Escreva um título para a sugestão.');
                await ref.read(lavanderonRepositoryProvider).criarSugestao(quem: ctx.quem, titulo: t.text.trim(), descricao: d.text.trim(), categoria: cat);
                if (c.mounted) Navigator.pop(c);
                return true;
              },
              sucesso: 'Sugestão enviada!',
            ),
          ],
        ),
      ),
    );
  }
}
