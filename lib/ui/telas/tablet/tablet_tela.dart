import 'dart:async';
import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../dominio.dart';
import '../../estado.dart';
import '../../fluxos/fluxos.dart';
import '../../fluxos/relatar_paginas.dart';
import '../../tema/tema.dart';
import '../../util/fmt.dart';
import '../../widgets/base.dart';
import '../../widgets/faixa_estado.dart';
import '../../widgets/logo.dart';
import '../../widgets/maquina_widgets.dart';
import '../../widgets/mensagens.dart';
import '../../widgets/reserva_widgets.dart';
import '../../widgets/roupa_widgets.dart';
import '../morador/conteudo_telas.dart';
import '../morador/maquina_tela.dart';
import '../morador/reservar_tela.dart';
import 'identificacao_tablet.dart';
import 'saida_tablet.dart';

/// Sem toque nem digitação por este tempo, a sessão de quem se identificou
/// termina.
const _timeout = Duration(seconds: 60);

/// Sem ninguém identificado, uma tela esquecida aberta volta ao painel.
const _voltarAoPainel = Duration(seconds: 75);

/// Margem das telas do tablet: menor que a do computador, porque aqui cada
/// linha a mais é uma máquina que não aparece.
const _margem = 20.0;

/// Modo quiosque (seção 7): painel ao vivo + ações em nome de quem se identificar.
class TabletTela extends ConsumerStatefulWidget {
  const TabletTela({super.key});
  @override
  ConsumerState<TabletTela> createState() => _TabletTelaState();
}

class _TabletTelaState extends ConsumerState<TabletTela> {
  final _nav = GlobalKey<NavigatorState>();
  Timer? _timer;

  /// Segundos parado. Conta por tiques (e não pela hora) para não depender
  /// do relógio do aparelho.
  int _parado = 0;
  String? _digitado;

  int get _restante => _timeout.inSeconds - _parado;

  @override
  void initState() {
    super.initState();
    // Toques e teclas do aplicativo inteiro: janelas, folhas e menus abrem
    // fora desta tela e também contam como uso.
    GestureBinding.instance.pointerRouter.addGlobalRoute(_ponteiro);
    HardwareKeyboard.instance.addHandler(_tecla);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _verificar());
  }

  @override
  void dispose() {
    _timer?.cancel();
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_ponteiro);
    HardwareKeyboard.instance.removeHandler(_tecla);
    super.dispose();
  }

  void _ponteiro(PointerEvent e) {
    if (e is PointerDownEvent || e is PointerMoveEvent || e is PointerSignalEvent) _toque();
  }

  bool _tecla(KeyEvent e) {
    _toque();
    return false;
  }

  void _toque() => _parado = 0;

  /// O teclado da tela não gera eventos de tecla: olha se o texto do campo
  /// em uso mudou.
  void _conferirDigitacao() {
    final campo = FocusManager.instance.primaryFocus?.context?.findAncestorStateOfType<EditableTextState>();
    final texto = campo?.textEditingValue.text;
    if (texto != null && texto != _digitado) _toque();
    _digitado = texto;
  }

  void _verificar() {
    _parado++;
    _conferirDigitacao();
    if (ref.read(sessaoProvider).moradorTablet == null) {
      if (_parado >= _voltarAoPainel.inSeconds) {
        _fecharTudo();
        _toque();
      }
      return;
    }
    if (_restante <= 0) {
      _encerrar(motivo: 'Sessão encerrada por falta de uso.');
    } else {
      setState(() {});
    }
  }

  /// Fecha o que estiver aberto: diálogos, folhas e menus ficam no navegador
  /// principal; as páginas do tablet, no de dentro.
  void _fecharTudo() {
    Navigator.of(context, rootNavigator: true).popUntil((r) => r is! PopupRoute);
    _nav.currentState?.popUntil((r) => r.isFirst);
  }

  void _encerrar({String? motivo}) {
    // Primeiro a sessão: o que fechar depois já não encontra ninguém.
    ref.read(sessaoProvider.notifier).encerrarTablet();
    _fecharTudo();
    setState(_toque);
    if (motivo != null && mounted) mostrarSucesso(_nav.currentContext ?? context, motivo);
  }

  /// Garante identificação antes de uma ação; devolve o contexto ou null.
  Future<ContextoAcao?> _identificar() async {
    final atual = ref.read(contextoAcaoProvider);
    if (atual != null) return atual;
    final m = await mostrarIdentificacaoTablet(_nav.currentContext!);
    if (m == null || !mounted) return null;
    ref.read(sessaoProvider.notifier).identificarNoTablet(m);
    setState(_toque);
    return ref.read(contextoAcaoProvider);
  }

  void _aposAcao(bool ok) {
    final quem = ref.read(sessaoProvider).moradorTablet?.id;
    if (!ok || !mounted || quem == null) return;
    Future.delayed(const Duration(seconds: 6), () {
      // Só encerra se ninguém mexeu e ainda é a mesma pessoa.
      if (mounted && ref.read(sessaoProvider).moradorTablet?.id == quem && _parado >= 5) {
        _encerrar(motivo: 'Pronto! Sessão encerrada.');
      }
    });
  }

  Future<void> _sairDoModo() async {
    if (!await confirmarSaidaTablet(context, ref) || !mounted) return;
    ref.read(sessaoProvider.notifier).sair();
    context.go('/entrar');
  }

  @override
  Widget build(BuildContext context) {
    final sessao = ref.watch(sessaoProvider);
    final quem = sessao.moradorTablet;
    return Scaffold(
      backgroundColor: Cores.fundo,
      body: ComFaixaEstado(
        fechavel: false,
        mensagens: false,
        child: SafeArea(
          child: Column(children: [
            _BarraTopo(onSairModo: _sairDoModo),
            if (quem != null)
              _BarraSessao(
                morador: quem,
                restante: _restante,
                onContinuar: () => setState(_toque),
                onTrocar: () async {
                  _encerrar();
                  await _identificar();
                },
                onSair: () => _encerrar(),
              ),
            Expanded(
              child: Navigator(
                key: _nav,
                onGenerateRoute: (_) => MaterialPageRoute(builder: (_) => _PainelTablet(identificar: _identificar, aposAcao: _aposAcao)),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _BarraTopo extends ConsumerWidget {
  const _BarraTopo({required this.onSairModo});
  final VoidCallback onSairModo;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final agora = ref.horaDaTela();
    final fech = ref.watch(fechamentoProvider).value;
    final baixa = Medidas.baixa(context);
    final estreita = MediaQuery.sizeOf(context).width < 480;
    // Altura fixa (os cartões são medidos a partir dela): a letra do aparelho
    // só cresce aqui até onde cabe.
    return MediaQuery.withClampedTextScaling(maxScaleFactor: 1.2, child: Container(
      height: baixa ? 52 : 64,
      padding: const EdgeInsets.only(left: _margem, right: 4),
      decoration: const BoxDecoration(color: Colors.white, border: Border(bottom: BorderSide(color: Cores.borda))),
      child: Row(children: [
        Expanded(
          child: FaixaMensagem(
            noLugarDe: Row(children: [
              LogoCicloCerto(altura: estreita ? 17 : 26),
              SizedBox(width: estreita ? 6 : Medidas.espaco),
              Flexible(child: Selo(cor: fech == null ? Cores.livre : Cores.indisponivel, forte: true, icone: fech == null ? Icons.lock_open_rounded : Icons.lock_rounded, texto: fech == null ? 'ABERTA' : 'FECHADA')),
            ]),
          ),
        ),
        SizedBox(width: estreita ? 6 : Medidas.espaco),
        Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(Fmt.hora(agora), style: TextStyle(fontSize: baixa || estreita ? 24 : 32, fontWeight: FontWeight.w900, height: 1.05, fontFeatures: const [FontFeature.tabularFigures()])),
          Text(estreita ? Fmt.dataCurta(agora) : Fmt.dataLonga(agora), style: const TextStyle(color: Cores.textoSuave, fontWeight: FontWeight.w700, fontSize: 13, height: 1.2)),
        ]),
        PopupMenuButton<int>(
          tooltip: 'Opções do tablet',
          icon: const Icon(Icons.more_vert_rounded),
          itemBuilder: (_) => const [PopupMenuItem(value: 1, child: Text('Sair do modo tablet (síndico)'))],
          onSelected: (_) => onSairModo(),
        ),
      ]),
    ));
  }
}

class _BarraSessao extends StatelessWidget {
  const _BarraSessao({required this.morador, required this.restante, required this.onContinuar, required this.onTrocar, required this.onSair});
  final Morador morador;
  final int restante;
  final VoidCallback onContinuar, onTrocar, onSair;
  @override
  Widget build(BuildContext context) {
    final alerta = restante <= 10;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      color: alerta ? Cores.reservada : Cores.marca,
      padding: const EdgeInsets.symmetric(horizontal: _margem, vertical: 4),
      child: Row(children: [
        const Icon(Icons.person_rounded, color: Colors.white),
        const SizedBox(width: 10),
        Expanded(
          child: TextoPartes(alerta ? 'Ainda está aí? Saindo em $restante s' : 'Usando como: ${morador.nome} · Ap ${morador.aptoId}',
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16)),
        ),
        SizedBox.square(
          dimension: 28,
          child: CircularProgressIndicator(value: (restante / _timeout.inSeconds).clamp(0.0, 1.0), strokeWidth: 3, color: Colors.white, backgroundColor: Colors.white24),
        ),
        const SizedBox(width: Medidas.espacoM),
        if (alerta) ...[
          FilledButton.icon(
            onPressed: onContinuar,
            style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Cores.reservada, minimumSize: const Size(0, Medidas.alvo)),
            icon: const Icon(Icons.check_rounded),
            label: const Text('Continuar'),
          ),
          const SizedBox(width: 6),
        ],
        TextButton.icon(onPressed: onTrocar, style: TextButton.styleFrom(foregroundColor: Colors.white), icon: const Icon(Icons.swap_horiz_rounded), label: const Text('Trocar pessoa')),
        const SizedBox(width: 6),
        if (alerta)
          TextButton.icon(onPressed: onSair, style: TextButton.styleFrom(foregroundColor: Colors.white), icon: const Icon(Icons.logout_rounded), label: const Text('Sair'))
        else
          FilledButton.icon(onPressed: onSair, style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Cores.marca, minimumSize: const Size(0, Medidas.alvo)), icon: const Icon(Icons.logout_rounded), label: const Text('Sair')),
      ]),
    );
  }
}

class _PainelTablet extends ConsumerWidget {
  const _PainelTablet({required this.identificar, required this.aposAcao});
  final Future<ContextoAcao?> Function() identificar;
  final void Function(bool) aposAcao;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final agora = ref.horaDaTela();
    final maquinas = ref.watch(maquinasProvider).value ?? const <Maquina>[];
    final noticias = ref.watch(noticiasProvider).value ?? const <Noticia>[];
    final fech = ref.watch(fechamentoProvider).value;
    final marcado = ref.watch(fechamentosProgramadosProvider).value?.firstOrNull;
    final meuApto = ref.watch(contextoAcaoProvider)?.aptoId;
    final destaque = noticias.where((n) => n.fixada || n.prioridade == PrioridadeNoticia.urgente).firstOrNull;

    /// [usaMaquina]: usar, confirmar e reservar só valem com o apartamento
    /// ativo. Relatar problema e cuidar de roupa, qualquer um pode.
    Future<void> acao(Future<bool> Function(ContextoAcao) f, {bool usaMaquina = false}) async {
      final ctx = await identificar();
      if (ctx == null || !context.mounted) return;
      if (usaMaquina && !ref.read(aptoAtivoProvider)) {
        await avisarFaleComSindico(context);
        return;
      }
      aposAcao(await f(ctx));
    }

    Future<void> abrirMaquina(Maquina m) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => _PaginaTablet(
          titulo: m.nome,
          child: Consumer(builder: (c, ref, _) {
            final mm = (ref.watch(maquinasProvider).value ?? const <Maquina>[]).firstWhereOrNull((x) => x.id == m.id) ?? m;
            final ctx = ref.watch(contextoAcaoProvider);
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (ctx == null) ...[
                FilledButton.icon(onPressed: identificar, icon: const Icon(Icons.person_search_rounded), label: const Text('Identificar-se para usar ou relatar')),
                const SizedBox(height: Medidas.espacoM),
              ],
              PainelMaquina(maquina: mm, agora: ref.watch(agoraProvider).value ?? agora),
            ]);
          }),
        )));

    final avisos = [
      if (fech != null) FaixaAlerta(cor: Cores.indisponivel, icone: Icons.lock_rounded, titulo: 'Lavanderia fechada', texto: fech.motivo),
      if (marcado != null) FaixaAlerta(cor: Cores.indisponivel, icone: Icons.event_busy_rounded, titulo: 'Vai fechar: ${Fmt.periodo(marcado.inicio, marcado.fim, agora).toLowerCase()}', texto: marcado.motivo),
      if (destaque != null) FaixaAlerta(cor: Cores.reservada, icone: Icons.campaign_rounded, titulo: destaque.titulo, texto: destaque.resumo, linhas: 2),
    ];
    Widget painel({double? altura}) => PainelMaquinas(maquinas: maquinas, agora: agora, meuApto: meuApto, altura: altura, onTap: abrirMaquina);
    final proximas = _ProximasHoras(agora: agora);
    final roupas = ListaRoupasRetiradas(limite: 4, obterContexto: identificar, enxuta: true);

    final botoes = [
      (Icons.play_circle_fill_rounded, 'Usar máquina agora', Cores.livre, () => acao((ctx) async {
            final m = await _escolherLivre(context, ref);
            if (m == null || !context.mounted) return false;
            return fluxoUsarAgora(context, ref, m, ctx);
          }, usaMaquina: true)),
      (Icons.task_alt_rounded, 'Confirmar reserva', Cores.marca, () => acao((ctx) => _confirmarMinha(context, ref, ctx), usaMaquina: true)),
      (Icons.calendar_month_rounded, 'Reservar', Cores.reservada, () => acao((ctx) async {
            // Voltar sem reservar não conta como "pronto".
            return await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (c) => _PaginaTablet(titulo: 'Reservar', child: GradeReserva(grande: true, aoReservar: (_) => Navigator.of(c).pop(true))))) ?? false;
          }, usaMaquina: true)),
      (Icons.checkroom_rounded, 'Roupa na máquina', Cores.pronta, () => acao((ctx) async {
            return await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const RoupaNaMaquinaPagina())) ?? false;
          })),
      (Icons.report_rounded, 'Relatar problema', Cores.problema, () => acao((ctx) async {
            await abrirRelatar(context);
            return false;
          })),
      (Icons.menu_book_rounded, 'Tutoriais e notícias', Cores.aguaEscura, () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const _ConteudoTablet()))),
    ];

    return Column(children: [
      Expanded(
        child: LayoutBuilder(builder: (context, c) {
          // Deitado: máquinas à esquerda, ocupando a altura toda, e o resto ao lado.
          if (c.maxWidth >= 900) {
            return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(_margem, Medidas.espacoM, Medidas.espaco, Medidas.espacoM),
                  child: painel(altura: c.maxHeight - 2 * Medidas.espacoM),
                ),
              ),
              SizedBox(
                width: (c.maxWidth * 0.29).clamp(270, 380),
                child: ListView(padding: const EdgeInsets.fromLTRB(0, Medidas.espacoM, _margem, Medidas.espacoM), children: [
                  for (final a in avisos) Padding(padding: const EdgeInsets.only(bottom: Medidas.espacoM), child: a),
                  proximas,
                  const SizedBox(height: Medidas.espacoM),
                  roupas,
                ]),
              ),
            ]);
          }
          // Em pé: máquinas em cima, o resto embaixo em duas colunas.
          return ListView(padding: const EdgeInsets.fromLTRB(_margem, Medidas.espacoM, _margem, Medidas.espacoM), children: [
            if (fech != null) Padding(padding: const EdgeInsets.only(bottom: Medidas.espacoM), child: avisos.first),
            painel(),
            const SizedBox(height: Medidas.espaco),
            if (c.maxWidth >= 600)
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: proximas),
                const SizedBox(width: Medidas.espacoM),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    for (final a in avisos.skip(fech == null ? 0 : 1)) Padding(padding: const EdgeInsets.only(bottom: Medidas.espacoM), child: a),
                    roupas,
                  ]),
                ),
              ])
            else ...[
              for (final a in avisos.skip(fech == null ? 0 : 1)) Padding(padding: const EdgeInsets.only(bottom: Medidas.espacoM), child: a),
              proximas,
              const SizedBox(height: Medidas.espacoM),
              roupas,
            ],
          ]);
        }),
      ),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: _margem, vertical: 10),
        decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: Cores.borda))),
        child: LayoutBuilder(builder: (context, c) {
          final cols = c.maxWidth >= 840 ? 6 : 3;
          return LinhasIguais(colunas: cols, espaco: 10, children: [
            for (final (icone, texto, cor, aoTocar) in botoes) _BotaoTablet(icone, texto, cor, aoTocar, emPe: cols == 6 || c.maxWidth < 600),
          ]);
        }),
      ),
    ]);
  }

  Future<Maquina?> _escolherLivre(BuildContext context, WidgetRef ref) {
    final agora = ref.read(lavanderonRepositoryProvider).agoraAtual;
    final todas = ref.read(maquinasProvider).value ?? const <Maquina>[];
    final livres = [for (final t in TipoMaquina.values) ...maquinasLivresAgora(todas, t)];
    return showDialog<Maquina>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Qual máquina você vai usar?'),
        content: SizedBox(
          width: 640,
          child: livres.isEmpty
              ? const EstadoVazio(icone: Icons.hourglass_empty_rounded, titulo: 'Nenhuma máquina livre agora')
              // Só a altura das opções; se forem muitas, rola.
              : SingleChildScrollView(child: GradeMaquinas(maquinas: livres, agora: agora, grande: true, onTap: (m) => Navigator.pop(c, m))),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Voltar'))],
      ),
    );
  }

  Future<bool> _confirmarMinha(BuildContext context, WidgetRef ref, ContextoAcao ctx) async {
    final repo = ref.read(lavanderonRepositoryProvider);
    final agora = repo.agoraAtual;
    final lista = await repo.reservasDoApto(ctx.aptoId).first;
    final cfg = await repo.config().first;
    final janela = lista.where((r) => r.status == StatusReserva.agendada && r.podeConfirmar(agora, antesMin: cfg.confirmarAntesMin, toleranciaMin: cfg.toleranciaMin)).toList();
    // Reservas futuras que podem começar agora (máquina livre): não precisa esperar o horário.
    final antecipar = <String, String>{};
    for (final r in lista.where((r) => r.status == StatusReserva.agendada && !r.podeConfirmar(agora, antesMin: cfg.confirmarAntesMin, toleranciaMin: cfg.toleranciaMin) && r.inicio.isAfter(agora))) {
      final m = await repo.maquinaParaAntecipar(r.id);
      if (m != null) antecipar[r.id] = m;
    }
    janela.addAll(lista.where((r) => antecipar.containsKey(r.id)));
    janela.sort((a, b) => a.inicio.compareTo(b.inicio));
    final emUso = lista.where((r) => r.status == StatusReserva.emUso).toList();
    if (!context.mounted) return false;
    if (janela.isEmpty) {
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(emUso.isEmpty ? 'Nenhuma reserva para confirmar agora' : 'Seu uso já está confirmado'),
          content: SizedBox(
            width: 520,
            child: emUso.isEmpty
                ? Text('Nenhuma máquina do tipo da sua reserva está livre agora, e o horário ainda não começou. Tente de novo quando uma liberar, ou até ${Fmt.minutos(cfg.toleranciaMin)} depois do início.')
                : CartaoCronometro(reserva: emUso.first, agora: agora, ctx: ctx),
          ),
          actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Ok'))],
        ),
      );
      return false;
    }
    final r = janela.length == 1
        ? janela.first
        : await showDialog<Reserva>(
            context: context,
            builder: (c) => AlertDialog(
              title: const Text('Qual reserva?'),
              content: SizedBox(
                width: 420,
                child: SingleChildScrollView(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    for (final x in janela)
                      Padding(
                        padding: const EdgeInsets.only(bottom: Medidas.entreCartoes),
                        child: CartaoBase(
                          onTap: () => Navigator.pop(c, x),
                          padding: const EdgeInsets.all(14),
                          child: Row(children: [
                            IconeMaquina(x.tipo, cor: Cores.marca, tamanho: 40),
                            const SizedBox(width: Medidas.espacoM),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(x.maquinaNome, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                                // Com o dia: a de amanhã também pode começar agora.
                                TextoPartes('${Fmt.dia(x.inicio, agora)}, ${Fmt.hora(x.inicio)}${antecipar.containsKey(x.id) ? ' · pode começar agora' : ''}', style: const TextStyle(color: Cores.textoSuave, fontSize: 14)),
                              ]),
                            ),
                            const Icon(Icons.chevron_right_rounded, color: Cores.textoSuave),
                          ]),
                        ),
                      ),
                  ]),
                ),
              ),
              actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Voltar'))],
            ),
          );
    if (r == null || !context.mounted) return false;
    return fluxoConfirmarUso(context, ref, r, ctx, maquinaId: antecipar[r.id]);
  }
}

class _BotaoTablet extends StatelessWidget {
  const _BotaoTablet(this.icone, this.texto, this.cor, this.onTap, {required this.emPe});
  final IconData icone;
  final String texto;
  final Color cor;
  final VoidCallback onTap;

  /// Ícone em cima do texto (seis botões lado a lado).
  final bool emPe;
  @override
  Widget build(BuildContext context) {
    final baixa = Medidas.baixa(context);
    // Uma linha só: se a palavra não cabe, a letra encolhe em vez de quebrar.
    final rotulo = FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(texto, maxLines: 1, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16, height: 1.2, color: Color.lerp(cor, Colors.black, 0.35))),
    );
    final desenho = Icon(icone, color: cor, size: baixa ? 22 : 30);
    return CartaoBase(
      onTap: onTap,
      raio: Medidas.raioMedio,
      cor: Cores.fundoDe(cor),
      corBorda: cor.withValues(alpha: 0.4),
      padding: EdgeInsets.symmetric(horizontal: emPe ? 8 : 14, vertical: baixa ? 5 : (emPe ? 9 : 14)),
      child: emPe
          ? Column(mainAxisAlignment: MainAxisAlignment.center, children: [desenho, const SizedBox(height: 3), rotulo])
          : Row(mainAxisAlignment: MainAxisAlignment.center, children: [desenho, const SizedBox(width: 10), Flexible(child: rotulo)]),
    );
  }
}

/// Lavadoras e secadoras do painel do tablet. Com [altura], as linhas de
/// cartões dividem esse espaço e a letra cresce junto, para ler de longe; se
/// houver mais máquinas do que cabe, ficam no tamanho normal e a tela rola.
class PainelMaquinas extends StatelessWidget {
  const PainelMaquinas({super.key, required this.maquinas, required this.agora, required this.onTap, this.meuApto, this.altura});
  final List<Maquina> maquinas;
  final DateTime agora;
  final void Function(Maquina) onTap;
  final String? meuApto;
  final double? altura;

  static const _entreSecoes = Medidas.espacoM;

  /// Título da seção com a folga, e o espaço entre linhas de cartões.
  static const _titulo = 35.0, _entreLinhas = 10.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final nLav = maquinasDoPainel(maquinas, TipoMaquina.lavadora).length, nSec = maquinasDoPainel(maquinas, TipoMaquina.secadora).length;
        var escala = 1.0, alturaMin = 0.0;
        if (altura != null && nLav + nSec > 0) {
          int colunas(int n) => GradeMaquinas.colunas(context, c.maxWidth, n, grande: true);
          int linhas(int n) => n == 0 ? 0 : (n / colunas(n)).ceil();
          final total = linhas(nLav) + linhas(nSec), secoes = (nLav > 0 ? 1 : 0) + (nSec > 0 ? 1 : 0);
          final livre = altura! - secoes * _titulo - (secoes - 1) * _entreSecoes - (total - secoes) * _entreLinhas;
          final largura = c.maxWidth / [colunas(math.max(nLav, 1)), colunas(math.max(nSec, 1))].reduce(math.max);
          // Um cartão de detalhe longo passa da média: a folga fica para ele.
          escala = math.min((livre / total - 6) / 106, largura / 215).clamp(1.0, 1.3);
          alturaMin = math.max(0, livre / total - 8);
          if (alturaMin < 96) alturaMin = 0;
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (nLav > 0) SecaoMaquinas(tipo: TipoMaquina.lavadora, maquinas: maquinas, agora: agora, grande: true, escala: escala, alturaMin: alturaMin, meuApto: meuApto, onTap: onTap),
          if (nLav > 0 && nSec > 0) const SizedBox(height: _entreSecoes),
          if (nSec > 0) SecaoMaquinas(tipo: TipoMaquina.secadora, maquinas: maquinas, agora: agora, grande: true, escala: escala, alturaMin: alturaMin, meuApto: meuApto, onTap: onTap),
        ]);
      });
}

class _ProximasHoras extends ConsumerWidget {
  const _ProximasHoras({required this.agora});
  final DateTime agora;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hoje = dataComo(agora, agora.year, agora.month, agora.day);
    final reservas = (ref.watch(reservasDoDiaProvider(hoje)).value ?? const <Reserva>[])
        .where((r) => r.status == StatusReserva.agendada && r.inicio.isAfter(agora))
        .sorted((a, b) {
          final hora = a.inicio.compareTo(b.inicio);
          return hora != 0 ? hora : compareNatural(a.maquinaNome, b.maquinaNome);
        })
        .take(6)
        .toList();
    return CartaoBase(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Próximas horas', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: Medidas.espacoP),
        if (reservas.isEmpty) const Text('Sem reservas nas próximas horas.', style: TextStyle(color: Cores.textoSuave)),
        for (final r in reservas)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(children: [
              SizedBox(width: 50, child: Text(Fmt.hora(r.inicio), style: const TextStyle(fontWeight: FontWeight.w900))),
              IconeTipo(r.tipo, tamanho: 18, cor: Cores.reservada),
              const SizedBox(width: 6),
              Expanded(child: Text(r.maquinaNome, style: const TextStyle(fontWeight: FontWeight.w700))),
              Text('Ap ${r.aptoId}', style: const TextStyle(color: Cores.textoSuave, fontWeight: FontWeight.w800)),
            ]),
          ),
      ]),
    );
  }
}

class _PaginaTablet extends StatelessWidget {
  const _PaginaTablet({required this.titulo, required this.child});
  final String titulo;
  final Widget child;
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(titulo), toolbarHeight: 64),
        body: ListView(padding: const EdgeInsets.fromLTRB(_margem, Medidas.espacoP, _margem, Medidas.fimDaLista), children: [ConteudoLimitado(child: child)]),
      );
}

class _ConteudoTablet extends ConsumerStatefulWidget {
  const _ConteudoTablet();
  @override
  ConsumerState<_ConteudoTablet> createState() => _ConteudoTabletState();
}

class _ConteudoTabletState extends ConsumerState<_ConteudoTablet> {
  String _busca = '';
  @override
  Widget build(BuildContext context) {
    final agora = ref.horaDaTela();
    final noticias = ref.watch(noticiasProvider).value ?? const <Noticia>[];
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(title: const Text('Tutoriais e notícias'), bottom: const TabBar(tabs: [Tab(text: 'Tutoriais'), Tab(text: 'Notícias')])),
        body: TabBarView(children: [
          ListView(padding: const EdgeInsets.all(_margem), children: [
            ListaTutoriais(
              busca: _busca,
              onBusca: (v) => setState(() => _busca = v),
              onAbrir: (t) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => _PaginaTablet(titulo: 'Tutorial', child: DetalheTutorial(tutorial: t)))),
            ),
          ]),
          ListView(padding: const EdgeInsets.all(_margem), children: [
            for (final n in noticias)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: CartaoNoticia(
                  noticia: n,
                  agora: agora,
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => _PaginaTablet(titulo: n.titulo, child: CartaoBase(padding: const EdgeInsets.all(24), child: CorpoTexto(n.corpo))))),
                ),
              ),
          ]),
        ]),
      ),
    );
  }
}
