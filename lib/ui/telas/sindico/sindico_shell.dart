import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart' show permissaoDaRota;
import '../../dominio.dart';
import '../../tema/tema.dart';
import '../../util/fmt.dart';
import '../../widgets/base.dart';
import '../../widgets/faixa_estado.dart';
import '../../widgets/kpi.dart';
import '../../widgets/logo.dart';
import '../../widgets/maquina_widgets.dart';
import '../morador/shell_morador.dart' show TituloPagina, alturaCabecalho;
import '../../../core/texto.dart' show qtd;
import 'sindico_fechamento.dart';
import 'sindico_maquinas.dart';
import 'sindico_operacao.dart';
import 'suporte.dart';

class _ItemS {
  const _ItemS(this.rota, this.rotulo, this.icone);
  final String rota, rotulo;
  final IconData icone;
}

const _itens = [
  _ItemS('/sindico/painel', 'Painel', Icons.space_dashboard_rounded),
  _ItemS('/sindico/agenda', 'Agenda', Icons.calendar_view_week_rounded),
  _ItemS('/sindico/maquinas', 'Máquinas', Icons.local_laundry_service_rounded),
  _ItemS('/sindico/ocorrencias', 'Ocorrências', Icons.assignment_late_rounded),
  _ItemS('/sindico/roupas', 'Roupas retiradas', Icons.inventory_2_rounded),
  _ItemS('/sindico/sugestoes', 'Sugestões', Icons.lightbulb_rounded),
  _ItemS('/sindico/apartamentos', 'Apartamentos', Icons.apartment_rounded),
  _ItemS('/sindico/moradores', 'Moradores', Icons.people_alt_rounded),
  _ItemS('/sindico/comunicados', 'Comunicados', Icons.campaign_rounded),
  _ItemS('/sindico/estatisticas', 'Estatísticas', Icons.insights_rounded),
  _ItemS('/sindico/config', 'Configurações', Icons.tune_rounded),
  _ItemS('/sindico/equipe', 'Equipe', Icons.groups_rounded),
];

class ShellSindico extends ConsumerWidget {
  const ShellSindico({super.key, required this.child, required this.local});
  final Widget child;
  final String local;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final largo = MediaQuery.sizeOf(context).width >= Medidas.breakDesktop;
    final sessao = ref.watch(sessaoProvider);
    final nome = sessao.adminNome ?? 'Síndico';
    final temPlataforma = ref.watch(plataformaRepositoryProvider) != null;
    // Dono/suporte abrindo a área do síndico pela plataforma.
    final suporte = temPlataforma && (sessao.membro?.plataforma ?? false);
    final conteudo = ComFaixaEstado(child: suporte ? Column(children: [_FaixaSuporte(), Expanded(child: child)]) : child);

    Widget menu({bool fecharAoTocar = false}) => ColunaQueRola(
          rodape: _rodapeMenu(context, ref, sessao, nome),
          child: _conteudoMenu(context, ref, sessao, fecharAoTocar),
        );

    if (largo) {
      return Scaffold(
        body: Row(children: [
          Container(width: 256, decoration: const BoxDecoration(color: Colors.white, border: Border(right: BorderSide(color: Cores.borda))), child: SafeArea(child: menu())),
          Expanded(child: conteudo),
        ]),
      );
    }
    return Scaffold(
      drawer: Drawer(backgroundColor: Colors.white, child: SafeArea(child: menu(fecharAoTocar: true))),
      body: conteudo,
    );
  }

  /// O que espera por alguém em cada item do menu.
  int _pendentes(WidgetRef ref, String rota) => switch (rota) {
        '/sindico/ocorrencias' => (ref.watch(ocorrenciasProvider).value ?? const <Ocorrencia>[]).where((o) => o.aberta).length,
        '/sindico/sugestoes' => (ref.watch(sugestoesProvider).value ?? const <Sugestao>[]).where((s) => s.status == StatusSugestao.recebida).length,
        '/sindico/moradores' => ref.watch(pedidosAcessoProvider).value?.length ?? 0,
        _ => 0,
      };

  bool _ativo(String rota) => local.startsWith(rota) || (rota == '/sindico/maquinas' && local == '/sindico/qr');

  Widget _conteudoMenu(BuildContext context, WidgetRef ref, Sessao sessao, bool fecharAoTocar) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Padding(padding: EdgeInsets.fromLTRB(22, 24, 22, 4), child: LogoCicloCerto(altura: 24)),
          const Padding(
            padding: EdgeInsets.fromLTRB(22, 0, 22, 18),
            child: Text('ÁREA DO SÍNDICO', style: TextStyle(fontSize: 11.5, letterSpacing: 1.3, fontWeight: FontWeight.w900, color: Cores.textoFraco)),
          ),
          for (final i in _itens.where((i) =>
              (permissaoDaRota(i.rota) == null || sessao.pode(permissaoDaRota(i.rota)!)) &&
              (i.rota != '/sindico/equipe' || ref.watch(plataformaRepositoryProvider) != null)))
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
              child: Material(
                color: _ativo(i.rota) ? Cores.fundoDe(Cores.marca) : Colors.transparent,
                borderRadius: BorderRadius.circular(Medidas.raioPequeno),
                child: ListTile(
                  dense: true,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Medidas.raioPequeno)),
                  leading: Contador(_pendentes(ref, i.rota), child: Icon(i.icone, color: _ativo(i.rota) ? Cores.marca : Cores.textoSuave)),
                  title: Text(i.rotulo, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: _ativo(i.rota) ? Cores.marca : Cores.texto)),
                  onTap: () {
                    if (fecharAoTocar) Navigator.pop(context);
                    context.go(i.rota);
                  },
                ),
              ),
            ),
        ]);

  Widget _rodapeMenu(BuildContext context, WidgetRef ref, Sessao sessao, String nome) =>
      Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(14, 10, 14, 0),
            child: Align(alignment: Alignment.centerLeft, child: BotaoSuporte()),
          ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: CartaoBase(
              cor: Cores.fundo,
              padding: const EdgeInsets.all(12),
              child: Row(children: [
                const CircleAvatar(backgroundColor: Cores.marca, child: Icon(Icons.admin_panel_settings_rounded, color: Colors.white, size: 20)),
                const SizedBox(width: 10),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(nome, style: const TextStyle(fontWeight: FontWeight.w800)), Text(sessao.membro?.papelLegivel ?? 'Síndico', style: const TextStyle(color: Cores.textoSuave, fontSize: 12.5))])),
                IconButton(
                  tooltip: 'Sair',
                  icon: const Icon(Icons.logout_rounded, size: 20),
                  onPressed: () async {
                    final conta = ref.read(contaEquipeProvider);
                    if (conta != null && sessao.membro != null) {
                      // Nuvem: sai da conta e o app reabre como aparelho comum.
                      await conta.sair();
                      return;
                    }
                    ref.read(sessaoProvider.notifier).sair();
                    if (context.mounted) context.go('/entrar');
                  },
                ),
              ]),
            ),
          ),
        ]);
}

/// Faixa do modo suporte: a plataforma está dentro da área do síndico.
class _FaixaSuporte extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(condominioProvider).value;
    final condo = ref.watch(condoAbertoProvider);
    return Material(
      color: Cores.semRegistro,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
          child: Row(children: [
            const Icon(Icons.support_agent_rounded, color: Colors.white, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Modo suporte · ${info?.nome ?? ''} · tudo fica registrado',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
              ),
            ),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.45),
              child: TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: Colors.white),
                onPressed: () => context.go('/plataforma/condominio/$condo'),
                icon: const Icon(Icons.arrow_back_rounded, size: 18),
                label: const Text('Voltar à plataforma'),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Página padrão da área do síndico e da plataforma.
class PaginaSindico extends StatelessWidget {
  const PaginaSindico({super.key, required this.titulo, required this.filhos, this.subtitulo, this.acoes, this.sobDemanda = false});
  final String titulo;
  final String? subtitulo;
  final List<Widget> filhos;
  final List<Widget>? acoes;

  /// Listas longas: cada item só é montado quando chega perto da tela.
  final bool sobDemanda;
  @override
  Widget build(BuildContext context) {
    final largo = MediaQuery.sizeOf(context).width >= Medidas.breakDesktop;
    final margem = Medidas.margemDe(context);
    final botoes = [for (final a in acoes ?? const <Widget>[]) Theme(data: temaAcoes(Theme.of(context)), child: a)];
    // O menu (gaveta) é do Scaffold da ShellSindico, acima deste.
    final shell = context.findAncestorStateOfType<ScaffoldState>();
    if (!largo) {
      // Celular: título enxuto na barra; subtítulo e ações descem para o conteúdo.
      return Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          titleSpacing: 0,
          leadingWidth: margem + 36,
          toolbarHeight: alturaCabecalho(context),
          leading: shell != null && shell.hasDrawer
              ? IconButton(tooltip: 'Menu', icon: const Icon(Icons.menu_rounded), onPressed: shell.openDrawer)
              : null,
          title: Text(titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleLarge),
        ),
        body: ListView(
          padding: EdgeInsets.fromLTRB(margem, 0, margem, Medidas.fimDaLista),
          children: [
            if (subtitulo != null)
              Padding(
                padding: const EdgeInsets.only(bottom: Medidas.espacoM),
                child: TextoPartes(subtitulo!, style: const TextStyle(fontSize: 13, color: Cores.textoSuave, fontWeight: FontWeight.w700)),
              ),
            if (botoes.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: Medidas.espacoM),
                child: Wrap(spacing: Medidas.espacoP, runSpacing: Medidas.espacoP, crossAxisAlignment: WrapCrossAlignment.center, children: botoes),
              ),
            ...filhos,
          ],
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        toolbarHeight: alturaCabecalho(context, comSubtitulo: subtitulo != null),
        titleSpacing: margem,
        title: TituloPagina(titulo, subtitulo: subtitulo),
        actions: [
          for (final (i, b) in botoes.indexed) ...[if (i > 0) const SizedBox(width: Medidas.espacoP), Center(child: b)],
          SizedBox(width: margem),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(margem, 4, margem, Medidas.fimDaLista),
        children: sobDemanda
            ? [for (final f in filhos) ConteudoLimitado(largura: 1320, child: SizedBox(width: double.infinity, child: f))]
            : [ConteudoLimitado(largura: 1320, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: filhos))],
      ),
    );
  }
}

/// Linha de colunas responsiva.
class LinhaResponsiva extends StatelessWidget {
  const LinhaResponsiva({super.key, required this.filhos, this.minLargura = 230, this.espaco = 14});
  final List<Widget> filhos;
  final double minLargura, espaco;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        // No celular, no mínimo 2 colunas (os cartões se compactam sozinhos).
        final minimo = c.maxWidth >= 300 && minLargura <= 230 && filhos.length >= 2 ? 2 : 1;
        final cols = (c.maxWidth / minLargura).floor().clamp(minimo, math.max(minimo, filhos.length));
        final w = (c.maxWidth - (cols - 1) * espaco) / cols;
        return Wrap(spacing: espaco, runSpacing: espaco, children: [for (final f in filhos) SizedBox(width: w, child: f)]);
      });
}

// ───────────────────────── Painel ─────────────────────────

class PainelSindicoTela extends ConsumerWidget {
  const PainelSindicoTela({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final agora = ref.horaDaTela();
    final maquinas = ref.watch(maquinasProvider).value ?? const <Maquina>[];
    final ocorr = ref.watch(ocorrenciasProvider).value ?? const <Ocorrencia>[];
    final roupas = ref.watch(roupasRetiradasProvider).value ?? const <RoupaRetirada>[];
    final fech = ref.watch(fechamentoProvider).value;
    final hoje = dataComo(agora, agora.year, agora.month, agora.day);
    final reservasHoje = ref.watch(reservasDoDiaProvider(hoje)).value ?? const <Reserva>[];
    final abertas = ocorr.where((o) => o.aberta).sortedBy((o) => o.criadaEm).reversed.toList()
      ..sort((a, b) => (b.urgente ? 1 : 0) - (a.urgente ? 1 : 0));
    final validas = reservasHoje.where((r) => r.status != StatusReserva.cancelada).toList();
    final checkins = validas.where((r) => r.checkinEm != null).length;
    final noShow = validas.where((r) => r.status == StatusReserva.naoCompareceu).length;
    // Máquina desativada não está na lavanderia: não entra na conta.
    final ativas = maquinas.where((m) => m.status != StatusMaquina.desativada).toList();
    final emUso = ativas.where((m) => m.situacao == SituacaoMaquina.emUso).length;
    final indisp = ativas.where((m) => m.status != StatusMaquina.disponivel).length;
    final sugestoesNovas = (ref.watch(sugestoesProvider).value ?? const <Sugestao>[]).where((s) => s.status == StatusSugestao.recebida).length;
    final roupasAntigas = roupas.where((r) => r.recolhidaEm == null && agora.difference(r.desde).inHours >= 24).length;

    return PaginaSindico(
      titulo: 'Painel',
      subtitulo: '${Fmt.dataLonga(agora)} · ${Fmt.hora(agora)}',
      filhos: [
        InterruptorLavanderia(fechamento: fech),
        const ProximosFechamentos(),
        const SizedBox(height: Medidas.espaco),
        GradeKpis([
          Kpi(valor: '${validas.length}', rotulo: 'reservas hoje', icone: Icons.event_rounded, cor: Cores.marca),
          Kpi(valor: '$checkins', rotulo: 'usos confirmados', icone: Icons.task_alt_rounded, cor: Cores.livre),
          Kpi(valor: '$noShow', rotulo: 'não compareceram', icone: Icons.person_off_rounded, cor: Cores.problema),
          Kpi(valor: '$emUso/${ativas.length}', rotulo: 'máquinas em uso agora', icone: Icons.autorenew_rounded, cor: Cores.emUso, sub: indisp > 0 ? qtd(indisp, 'indisponível', 'indisponíveis') : null),
        ]),
        const SizedBox(height: Medidas.espacoG),
        LayoutBuilder(builder: (context, c) {
          final duas = c.maxWidth >= 900;
          final esquerda = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TituloSecao('Máquinas agora', acao: 'Gerenciar', onAcao: () => context.go('/sindico/maquinas')),
            SecaoMaquinas(tipo: TipoMaquina.lavadora, maquinas: ativas, agora: agora, onTap: (m) => acoesMaquina(context, ref, m)),
            const SizedBox(height: Medidas.espacoM),
            SecaoMaquinas(tipo: TipoMaquina.secadora, maquinas: ativas, agora: agora, onTap: (m) => acoesMaquina(context, ref, m)),
          ]);
          final direita = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TituloSecao('Ocorrências abertas', acao: 'Ver todas', onAcao: () => context.go('/sindico/ocorrencias')),
            if (abertas.isEmpty) const CartaoBase(child: Text('Nenhuma ocorrência aberta.', style: TextStyle(fontWeight: FontWeight.w700))),
            for (final o in abertas.take(duas ? 5 : 3)) Padding(padding: const EdgeInsets.only(bottom: Medidas.entreCartoes), child: CartaoOcorrencia(ocorrencia: o, agora: agora, compacto: true)),
            const SizedBox(height: 10),
            const TituloSecao('Pendências'),
            CartaoBase(
              child: Column(children: [
                InkWell(
                  onTap: ref.watch(sessaoProvider).pode(Permissoes.moradoresGerenciar) ? () => context.go('/sindico/moradores') : null,
                  child: _Pendencia(Icons.person_add_alt_1_rounded, 'Pedidos de acesso', switch (ref.watch(pedidosAcessoProvider).value?.length ?? 0) { 0 => 'nenhum', 1 => '1 aguardando', final n => '$n aguardando' }, Cores.marca),
                ),
                InkWell(
                  onTap: () => context.go('/sindico/roupas'),
                  child: _Pendencia(Icons.inventory_2_rounded, 'Roupas retiradas há mais de 24 h', roupasAntigas == 0 ? 'nenhuma' : '$roupasAntigas', Cores.semRegistro),
                ),
                InkWell(
                  onTap: () => context.go('/sindico/sugestoes'),
                  child: _Pendencia(Icons.lightbulb_rounded, 'Sugestões novas', sugestoesNovas == 0 ? 'nenhuma' : '$sugestoesNovas', Cores.reservada),
                ),
              ]),
            ),
          ]);
          return duas
              ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(flex: 3, child: esquerda), const SizedBox(width: Medidas.espacoG), Expanded(flex: 2, child: direita)])
              // Uma coluna só: o que pede resposta vem antes das máquinas.
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [direita, const SizedBox(height: Medidas.espacoG), esquerda]);
        }),
      ],
    );
  }
}

class _Pendencia extends StatelessWidget {
  const _Pendencia(this.icone, this.texto, this.valor, this.cor);
  final IconData icone;
  final String texto, valor;
  final Color cor;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(children: [
          Icon(icone, color: cor, size: 20),
          const SizedBox(width: Medidas.espacoM),
          Expanded(child: Text(texto, style: const TextStyle(fontWeight: FontWeight.w700))),
          Text(valor, style: TextStyle(fontWeight: FontWeight.w900, color: cor)),
        ]),
      );
}

class InterruptorLavanderia extends ConsumerWidget {
  const InterruptorLavanderia({super.key, required this.fechamento});
  final Fechamento? fechamento;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final aberta = fechamento == null;
    final suspensa = fechamento?.plataforma ?? false;
    final cor = aberta ? Cores.livre : (suspensa ? Cores.problema : Cores.indisponivel);
    final textos = Row(children: [
      Icon(aberta ? Icons.lock_open_rounded : Icons.lock_rounded, color: cor, size: 32),
      const SizedBox(width: Medidas.espacoM),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(aberta ? 'Lavanderia aberta' : (suspensa ? 'Suspensa pela CicloCerto' : 'Lavanderia fechada'), style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18, color: cor)),
          Text(aberta ? 'Feche para manutenção, limpeza ou emergência. Os moradores afetados são avisados.' : fechamento!.motivo, style: const TextStyle(fontWeight: FontWeight.w600)),
          if (!aberta && !suspensa && fechamento!.fim != null)
            Text('Reabre ${Fmt.dia(fechamento!.fim!, ref.read(lavanderonRepositoryProvider).agoraAtual).toLowerCase()}, ${Fmt.hora(fechamento!.fim!)}', style: const TextStyle(color: Cores.textoSuave)),
          if (suspensa) const Text('Para reabrir, fale com o suporte da CicloCerto.', style: TextStyle(color: Cores.textoSuave)),
        ]),
      ),
    ]);
    // Sem a permissão (zelador, conselho), só vê a situação.
    final podeMudar = ref.watch(sessaoProvider).pode(Permissoes.lavanderiaAbrirFechar);
    final botao = suspensa
        ? const BotaoSuporte(contorno: true)
        : !podeMudar
        ? const SizedBox.shrink()
        : aberta
        ? Theme(data: temaAcoes(Theme.of(context)), child: Wrap(spacing: Medidas.espacoP, runSpacing: Medidas.espacoP, children: [
            FilledButton.icon(style: FilledButton.styleFrom(backgroundColor: Cores.indisponivel, minimumSize: const Size(0, Medidas.alvo), padding: const EdgeInsets.symmetric(horizontal: 14)), onPressed: () => _fechar(context, ref), icon: const Icon(Icons.lock_rounded), label: const Text('Fechar agora')),
            OutlinedButton.icon(onPressed: () => marcarFechamento(context, ref), icon: const Icon(Icons.event_busy_rounded), label: const Text('Marcar fechamento')),
          ]))
        : BotaoAcao(rotulo: 'Reabrir', icone: Icons.lock_open_rounded, expandir: false, cor: Cores.livre, sucesso: 'Lavanderia reaberta.', onPressed: () async {
            await ref.read(lavanderonRepositoryProvider).reabrirLavanderia();
            return true;
          });
    return CartaoBase(
      corBorda: cor.withValues(alpha: 0.4),
      cor: Cores.fundoDe(cor),
      child: LayoutBuilder(
        builder: (context, c) => c.maxWidth < 860
            // Celular: botão embaixo, na largura toda.
            ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [textos, const SizedBox(height: Medidas.espacoM), botao])
            : Row(children: [Expanded(child: textos), const SizedBox(width: Medidas.espacoM), botao]),
      ),
    );
  }

  Future<void> _fechar(BuildContext context, WidgetRef ref) async {
    final repo = ref.read(lavanderonRepositoryProvider);
    final motivo = TextEditingController(text: 'Manutenção hidráulica');
    var horas = 2;
    await showDialog<void>(
      context: context,
      builder: (c) => StatefulBuilder(builder: (c, set) {
        final ate = horas == 0 ? null : repo.agoraAtual.add(Duration(hours: horas));
        return AlertDialog(
          scrollable: true,
          title: const Text('Fechar a lavanderia'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              const SizedBox(height: 6),
              TextField(controller: motivo, maxLength: 80, decoration: const InputDecoration(labelText: 'Motivo (todos veem)', counterText: '')),
              const SizedBox(height: Medidas.espacoM),
              const Text('Por quanto tempo?', style: TextStyle(fontWeight: FontWeight.w800)),
              GrupoChips(children: [
                for (final h in [1, 2, 4, 8, 0]) ChoiceChip(label: Text(h == 0 ? 'Até eu reabrir' : '$h h'), selected: horas == h, onSelected: (_) => set(() => horas = h)),
              ]),
              const SizedBox(height: Medidas.espacoM),
              PreviaFechamento(ate: ate),
            ])),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Voltar')),
            BotaoAcao(
              rotulo: 'Fechar agora',
              expandir: false,
              cor: Cores.problema,
              onPressed: () async {
                final n = await repo.fecharLavanderia(motivo.text.trim().isEmpty ? 'Manutenção' : motivo.text.trim(), ate: ate);
                if (c.mounted) {
                  Navigator.pop(c);
                  mostrarSucesso(context, n == 0 ? 'Lavanderia fechada. Nenhuma reserva foi cancelada.' : 'Lavanderia fechada. ${qtd(n, 'reserva cancelada e morador avisado', 'reservas canceladas e moradores avisados')}.');
                }
                return true;
              },
            ),
          ],
        );
      }),
    );
  }
}
