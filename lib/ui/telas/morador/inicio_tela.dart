import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/texto.dart' show qtd;
import '../../dominio.dart';
import '../../estado.dart';
import '../../fluxos/fluxos.dart';
import '../../tema/tema.dart';
import '../../util/fmt.dart';
import '../../util/navegacao.dart';
import '../../widgets/base.dart';
import '../../widgets/maquina_widgets.dart';
import '../../widgets/reserva_widgets.dart';
import '../../widgets/roupa_widgets.dart';
import 'shell_morador.dart';

class InicioTela extends ConsumerWidget {
  const InicioTela({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = ref.watch(sessaoProvider).morador;
    if (m == null) return const SizedBox();
    final agora = ref.horaDaTela();
    final maquinas = ref.watch(maquinasProvider).value ?? const <Maquina>[];
    final reservas = ref.watch(reservasDoAptoProvider(m.aptoId)).value ?? const <Reserva>[];
    final avisos = ref.watch(avisosProvider(m.aptoId)).value ?? const <Aviso>[];
    final fechamento = ref.watch(fechamentoProvider).value;
    final marcados = ref.watch(fechamentosProgramadosProvider).value ?? const <Fechamento>[];
    final conduta = (ref.watch(avisosCondutaProvider(m.aptoId)).value ?? const <Ocorrencia>[]).where((o) => o.aberta && o.respostaApto == null).length;
    final ativo = ref.watch(aptoAtivoProvider);
    final roupas = ref.watch(roupasRetiradasProvider).value ?? const <RoupaRetirada>[];
    final noticias = ref.watch(noticiasProvider).value ?? const <Noticia>[];
    final minhasRoupas = roupas.where((r) => r.donoApto == m.aptoId && r.recolhidaEm == null).toList();
    final urgente = noticias.where((n) => n.prioridade == PrioridadeNoticia.urgente && !n.lidaPor(m.id)).firstOrNull;
    final foco = reservaEmFoco(reservas, agora);
    final outrasPrecisam = reservas.where((r) => r.status == StatusReserva.precisaAcao && r.id != foco?.id).toList();
    final largura = MediaQuery.sizeOf(context).width;
    final largo = largura >= Medidas.breakDesktop;
    final naoLidos = avisos.where((a) => !a.lido).length;

    final alertas = <Widget>[
      if (fechamento != null)
        FaixaAlerta(cor: Cores.indisponivel, icone: Icons.lock_rounded, titulo: 'Lavanderia fechada', texto: '${fechamento.motivo}${fechamento.fim == null ? '' : ' · reabre ${Fmt.dia(fechamento.fim!, agora).toLowerCase()} às ${Fmt.hora(fechamento.fim!)}'}'),
      for (final f in marcados.take(2))
        FaixaAlerta(cor: Cores.indisponivel, icone: Icons.event_busy_rounded, titulo: 'Vai fechar: ${Fmt.periodo(f.inicio, f.fim, agora).toLowerCase()}', texto: f.motivo),
      if (!ativo)
        const FaixaAlerta(cor: Cores.problema, icone: Icons.block_rounded, titulo: 'A lavanderia não está ativa para o seu apartamento', texto: 'Você pode consultar o painel, as notícias e os tutoriais. Fale com o síndico.'),
      for (final r in outrasPrecisam)
        FaixaAlerta(cor: Cores.problema, icone: Icons.priority_high_rounded, titulo: 'Reserva das ${Fmt.hora(r.inicio)} precisa de ação', texto: r.mensagemAcao, onTap: () => abrirTela(context, '/m/reserva/${r.id}')),
      for (final r in minhasRoupas)
        FaixaAlerta(cor: Cores.semRegistro, icone: Icons.inventory_2_rounded, titulo: 'Suas roupas foram retiradas da ${r.maquinaNome}', texto: 'Estão em: ${r.localTexto} · desde ${Fmt.hora(r.desde)}', acao: 'Ver', onTap: () => abrirTela(context, '/m/roupas')),
      if (conduta > 0)
        FaixaAlerta(
          cor: Cores.problema,
          icone: Icons.gavel_rounded,
          titulo: conduta == 1 ? 'O síndico enviou um aviso de conduta' : 'O síndico enviou $conduta avisos de conduta',
          texto: 'Veja o que houve e conte a sua versão.',
          acao: 'Responder',
          onTap: () => abrirTela(context, '/m/conduta'),
        ),
      if (urgente != null)
        FaixaAlerta(cor: Cores.reservada, icone: Icons.campaign_rounded, titulo: urgente.titulo, texto: urgente.resumo, linhas: 2, onTap: () => abrirTela(context, '/m/noticia/${urgente.id}')),
    ];

    final colunaPrincipal = <Widget>[
      if (foco != null) ...[
        CartaoReservaFoco(reserva: foco, agora: agora, grande: largo, onDetalhes: () => abrirTela(context, '/m/reserva/${foco.id}')),
        const SizedBox(height: Medidas.espacoG),
      ] else if (ativo) ...[
        _SemReserva(onReservar: () => abrirTela(context, '/m/reservar')),
        const SizedBox(height: Medidas.espacoG),
      ],
      Wrap(spacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text('Máquinas agora', style: Theme.of(context).textTheme.titleLarge),
        const _PontoAoVivo(),
      ]),
      const SizedBox(height: Medidas.espacoP),
      SecaoMaquinas(tipo: TipoMaquina.lavadora, maquinas: maquinas, agora: agora, meuApto: m.aptoId, onTap: (x) => abrirTela(context, '/m/maquina/${x.id}')),
      const SizedBox(height: Medidas.espaco),
      SecaoMaquinas(tipo: TipoMaquina.secadora, maquinas: maquinas, agora: agora, meuApto: m.aptoId, onTap: (x) => abrirTela(context, '/m/maquina/${x.id}')),
    ];

    final colunaLateral = <Widget>[
      _ProximosLivres(agora: agora),
      const SizedBox(height: Medidas.espaco),
      const ListaRoupasRetiradas(rotaVerTodas: '/m/roupas'),
    ];

    final margem = Medidas.margemDe(context);
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        toolbarHeight: alturaCabecalho(context, comSubtitulo: true),
        titleSpacing: margem,
        title: TituloPagina('Olá, ${m.nome}', subtitulo: 'Ap ${m.aptoId} · ${largura < 480 ? Fmt.dataCurta(agora) : Fmt.dataLonga(agora)} · ${Fmt.hora(agora)}'),
        actions: [
          const _BotaoRelatar(),
          const SizedBox(width: Medidas.espacoP),
          IconButton.filledTonal(
            tooltip: naoLidos == 0 ? 'Avisos' : 'Avisos (${qtd(naoLidos, 'novo')})',
            onPressed: () => abrirTela(context, '/m/avisos'),
            icon: Contador(naoLidos, child: const Icon(Icons.notifications_rounded)),
          ),
          SizedBox(width: margem),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(margem, 4, margem, Medidas.fimDaLista),
        children: [
          ConteudoLimitado(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final a in alertas) Padding(padding: const EdgeInsets.only(bottom: Medidas.espacoM), child: a),
              if (largo)
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(flex: 7, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: colunaPrincipal)),
                  const SizedBox(width: Medidas.espacoG),
                  Expanded(flex: 3, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: colunaLateral)),
                ])
              else ...[
                ...colunaPrincipal,
                const SizedBox(height: Medidas.espacoG),
                ...colunaLateral,
              ],
            ]),
          ),
        ],
      ),
    );
  }
}

/// "Relatar" mora no cabeçalho: sempre à vista e sem cobrir cartões. Em tela
/// muito estreita ou com a letra aumentada, fica só o ícone.
class _BotaoRelatar extends StatelessWidget {
  const _BotaoRelatar();
  @override
  Widget build(BuildContext context) {
    void abrir() => abrirRelatar(context);
    if (MediaQuery.sizeOf(context).width < 350 || MediaQuery.textScalerOf(context).scale(10) > 13) {
      return IconButton.outlined(
        tooltip: 'Relatar',
        onPressed: abrir,
        style: IconButton.styleFrom(side: BorderSide(color: Cores.problema.withValues(alpha: 0.45), width: 1.5), backgroundColor: Colors.white),
        icon: const Icon(Icons.report_gmailerrorred_rounded, color: Cores.problema),
      );
    }
    return OutlinedButton.icon(
      onPressed: abrir,
      style: OutlinedButton.styleFrom(
        foregroundColor: Cores.problema,
        backgroundColor: Colors.white,
        minimumSize: const Size(Medidas.alvo, Medidas.alvo),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        side: BorderSide(color: Cores.problema.withValues(alpha: 0.45), width: 1.5),
      ),
      icon: const Icon(Icons.report_gmailerrorred_rounded, size: 20),
      label: const Text('Relatar'),
    );
  }
}

/// Estado vazio em destaque: deixa claro o que é reservar e oferece usar agora.
class _SemReserva extends ConsumerWidget {
  const _SemReserva({required this.onReservar});
  final VoidCallback onReservar;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final maquinas = ref.watch(maquinasProvider).value ?? const <Maquina>[];
    final ctx = ref.watch(contextoAcaoProvider);
    final livresLav = maquinasLivresAgora(maquinas, TipoMaquina.lavadora).length;
    final livresSec = maquinasLivresAgora(maquinas, TipoMaquina.secadora).length;
    final livres = livresLav + livresSec;
    final t = Theme.of(context).textTheme;
    final estreito = MediaQuery.sizeOf(context).width < 560;

    final botaoReservar = FilledButton.icon(
      style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Cores.marca),
      onPressed: onReservar,
      icon: const Icon(Icons.calendar_month_rounded, size: 22),
      label: const Text('Reservar um horário'),
    );
    final botaoUsar = OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        foregroundColor: Colors.white,
        disabledForegroundColor: Cores.claroSuave,
        side: const BorderSide(color: Colors.white70, width: 1.5),
      ),
      onPressed: livres == 0 || ctx == null
          ? null
          : () async {
              final m = await escolherMaquinaLivre(context, ref, null);
              if (m != null && context.mounted) await fluxoUsarAgora(context, ref, m, ctx);
            },
      icon: const Icon(Icons.play_circle_fill_rounded, size: 22),
      label: RotuloBotao(livres == 0 ? 'Nenhuma máquina livre agora' : 'Usar uma máquina agora (${qtd(livres, 'livre')})'),
    );

    return Container(
      padding: EdgeInsets.all(estreito ? Medidas.espaco : Medidas.espacoG),
      decoration: BoxDecoration(
        gradient: Cores.degradeMarca,
        borderRadius: BorderRadius.circular(Medidas.raio),
        boxShadow: Medidas.sombra(Cores.marca),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(Medidas.raioMedio)),
            child: const Icon(Icons.event_available_rounded, color: Colors.white, size: 26),
          ),
          const SizedBox(width: Medidas.espacoM),
          Expanded(child: Text('Você ainda não tem reserva', style: t.titleLarge?.copyWith(color: Colors.white, fontWeight: FontWeight.w900, height: 1.2))),
        ]),
        const SizedBox(height: 10),
        const Text(
          'Reserve um horário para garantir uma máquina só sua naquele horário, ou use agora uma máquina que está livre.',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600, height: 1.4),
        ),
        const SizedBox(height: 10),
        Wrap(spacing: Medidas.espaco, runSpacing: 4, children: [
          _Info(TipoMaquina.lavadora, qtd(livresLav, 'lavadora livre', 'lavadoras livres')),
          _Info(TipoMaquina.secadora, qtd(livresSec, 'secadora livre', 'secadoras livres')),
        ]),
        const SizedBox(height: Medidas.espaco),
        if (estreito) ...[botaoReservar, const SizedBox(height: Medidas.espacoP), botaoUsar]
        else Row(children: [Expanded(child: botaoReservar), const SizedBox(width: Medidas.espacoM), Expanded(child: botaoUsar)]),
      ]),
    );
  }
}

class _Info extends StatelessWidget {
  const _Info(this.tipo, this.texto);
  final TipoMaquina tipo;
  final String texto;
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        IconeTipo(tipo, cor: Cores.claroSuave, tamanho: 18),
        const SizedBox(width: 6),
        Flexible(child: Text(texto, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700))),
      ]);
}

class _PontoAoVivo extends StatelessWidget {
  const _PontoAoVivo();
  @override
  Widget build(BuildContext context) => const Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.circle, size: 9, color: Cores.livre),
        SizedBox(width: 6),
        Text('ao vivo', style: TextStyle(color: Cores.livre, fontWeight: FontWeight.w800, fontSize: 12.5)),
      ]);
}

class _ProximosLivres extends ConsumerWidget {
  const _ProximosLivres({required this.agora});
  final DateTime agora;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hoje = dataComo(agora, agora.year, agora.month, agora.day);
    Widget linha(TipoMaquina tipo) {
      final grade = ref.watch(gradeProvider((hoje, tipo))).value ?? const <SlotGrade>[];
      final livres = grade.where((s) => !s.passado && !s.fechado && s.livres > 0 && s.inicio.isAfter(agora)).take(4).toList();
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          IconeTipo(tipo, cor: Cores.marca, tamanho: 20),
          const SizedBox(width: Medidas.espacoP),
          Padding(padding: const EdgeInsets.only(right: Medidas.espacoP), child: Text(verboTipo(tipo), style: const TextStyle(fontWeight: FontWeight.w800))),
          Expanded(
            child: livres.isEmpty
                ? const Text('Sem horários hoje', style: TextStyle(color: Cores.textoSuave))
                : GrupoChips(children: [
                    for (final s in livres)
                      ActionChip(
                        label: Text(Fmt.hora(s.inicio)),
                        onPressed: () => abrirTela(context, '/m/reservar?tipo=${tipo.name}'),
                      ),
                  ]),
          ),
        ]),
      );
    }

    return CartaoBase(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Próximos horários livres', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 6),
        linha(TipoMaquina.lavadora),
        linha(TipoMaquina.secadora),
      ]),
    );
  }
}
