import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_nuvem.dart';
import '../../app/router.dart';
import '../dominio.dart';
import '../estado.dart';
import '../tema/tema.dart';
import '../widgets/base.dart';
import '../util/fmt.dart';
import '../telas/morador/mais_telas.dart';

/// Camada de apresentação: painel de demonstração, moldura de celular/tablet
/// e alertas em destaque (roupa pronta, roupa retirada...). Fica acima de todas as telas.
class DemoOverlay extends ConsumerStatefulWidget {
  const DemoOverlay({super.key, required this.child});
  final Widget child;
  @override
  ConsumerState<DemoOverlay> createState() => _DemoOverlayState();
}

class _DemoOverlayState extends ConsumerState<DemoOverlay> {
  StreamSubscription<Aviso>? _sub;
  final _alertas = <Aviso>[];

  @override
  void initState() {
    super.initState();
    _sub = ref.read(lavanderonRepositoryProvider).novosAvisos().listen(_novoAviso);
    // Trocou de condomínio (modo suporte ou convite): escuta o novo.
    ref.listenManual(lavanderonRepositoryProvider, (_, repo) {
      _sub?.cancel();
      _sub = repo.novosAvisos().listen(_novoAviso);
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  void _novoAviso(Aviso a) {
    final s = ref.read(sessaoProvider);
    // No tablet e na área do síndico, o aviso de um morador não é de quem olha.
    final apto = s.perfil == Perfil.morador ? s.morador?.aptoId : null;
    final relevante = apto != null && a.aptoId == apto;
    if (!relevante || !mounted) return;
    setState(() {
      // "Pronta em 5 min" não fica na tela depois de "está pronta".
      _alertas
        ..removeWhere((x) => a.categoria == CategoriaAviso.cronometro && x.rota == a.rota)
        ..insert(0, a);
    });
    Future.delayed(const Duration(seconds: 7), () {
      if (mounted) setState(() => _alertas.remove(a));
    });
  }

  @override
  Widget build(BuildContext context) {
    // Na versão real (nuvem) não há painel de demonstração nem moldura.
    final modo = modoNuvem ? ModoTela.livre : ref.watch(modoTelaProvider);
    final aberto = !modoNuvem && ref.watch(painelDemoProvider);
    final mq = MediaQuery.of(context);
    final grande = mq.size.width >= 900;

    Widget app = widget.child;
    if (grande && modo != ModoTela.livre) {
      final tam = modo == ModoTela.celular ? const Size(390, 844) : const Size(1180, 820);
      final escala = ((mq.size.height - 48) / tam.height).clamp(0.5, 1.0);
      final escalaL = ((mq.size.width - (aberto ? 420 : 48)) / tam.width).clamp(0.4, 1.0);
      final e = escala < escalaL ? escala : escalaL;
      app = ColoredBox(
        color: const Color(0xFF0B1B36),
        child: Center(
          child: Transform.scale(
            scale: e,
            child: Container(
              width: tam.width + 24,
              height: tam.height + 24,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFF111317),
                borderRadius: BorderRadius.circular(modo == ModoTela.celular ? 52 : 34),
                boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 40, offset: Offset(0, 20))],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(modo == ModoTela.celular ? 40 : 24),
                child: MediaQuery(
                  data: mq.copyWith(size: tam, padding: modo == ModoTela.celular ? const EdgeInsets.only(top: 24) : EdgeInsets.zero),
                  child: SizedBox.fromSize(size: tam, child: widget.child),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Material(
      type: MaterialType.transparency,
      child: Stack(children: [
        Positioned.fill(child: app),
        // Alertas em destaque
        Positioned(
          top: 14,
          left: 0,
          right: 0,
          child: IgnorePointer(
            ignoring: _alertas.isEmpty,
            child: Column(children: [for (final a in _alertas.take(2)) _AlertaDestaque(aviso: a, onFechar: () => setState(() => _alertas.remove(a)))]),
          ),
        ),
        if (aberto)
          Positioned(
            right: 28,
            bottom: 16,
            top: 16 + mq.padding.top,
            child: _PainelDemo(grande: grande, largura: (mq.size.width - 40).clamp(240.0, 360.0)),
          ),
        // Aba vertical na borda direita: não cobre botões das telas.
        if (!modoNuvem)
          Positioned(right: 0, top: 0, bottom: 0, child: Center(child: _BotaoDemo(aberto: aberto))),
      ]),
    );
  }
}

/// Aba na borda direita. Cabe inteira na margem das telas (16 no celular, 20
/// no tablet): não cobre campos nem cartões.
class _BotaoDemo extends ConsumerWidget {
  const _BotaoDemo({required this.aberto});
  final bool aberto;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final agora = ref.horaDaTela();
    final celular = MediaQuery.sizeOf(context).width < Medidas.breakTablet;
    const raio = BorderRadius.horizontal(left: Radius.circular(8));
    return MediaQuery.withNoTextScaling(
      // `container`: sem ele o leitor de tela juntava o botão e os avisos de
      // cima em um botão só, do tamanho da tela.
      child: Semantics(
        container: true,
        button: true,
        label: aberto ? 'Fechar o painel de demonstração' : 'Abrir o painel de demonstração',
        onTap: () => ref.read(painelDemoProvider.notifier).alternar(),
        excludeSemantics: true,
        child: Material(
          color: aberto ? Cores.marca : Cores.texto,
          borderRadius: raio,
          child: InkWell(
            borderRadius: raio,
            onTap: () => ref.read(painelDemoProvider.notifier).alternar(),
            child: SizedBox(
              width: celular ? 15 : 19,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(aberto ? Icons.close_rounded : Icons.slideshow_rounded, color: Colors.white, size: celular ? 12 : 15),
                  const SizedBox(height: 6),
                  RotatedBox(
                    quarterTurns: 3,
                    child: Text(celular ? 'DEMO' : 'DEMO · ${Fmt.hora(agora)}',
                        style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, letterSpacing: 1, height: 1, fontSize: celular ? 10 : 12)),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PainelDemo extends ConsumerWidget {
  const _PainelDemo({required this.grande, required this.largura});
  final bool grande;
  final double largura;

  void _ir(WidgetRef ref, Perfil p) {
    final s = ref.read(sessaoProvider.notifier);
    final router = ref.read(routerProvider);
    switch (p) {
      case Perfil.morador:
        final m = ref.read(sessaoProvider).morador;
        if (m == null) {
          // Vindo da plataforma ou do síndico, ninguém entrou como morador.
          _sairSemTrocarCondominio(ref);
          router.go('/entrar');
        } else {
          s.entrarMorador(m);
          router.go('/m/inicio');
        }
      case Perfil.tablet:
        s.modoTablet();
        router.go('/tablet');
      case Perfil.sindico:
        s.entrarSindico('Roberto (síndico)');
        router.go('/sindico/painel');
    }
  }

  /// `sair()` sempre volta ao condomínio de exemplo; aqui a pessoa só quer ver
  /// o condomínio aberto com outros olhos.
  void _sairSemTrocarCondominio(WidgetRef ref) {
    final condo = ref.read(condoAbertoProvider);
    ref.read(sessaoProvider.notifier).sair();
    ref.read(condoAbertoProvider.notifier).abrir(condo);
  }

  Future<void> _entrarComo(WidgetRef ref, String apto, String nome) async {
    final m = await ref.read(lavanderonRepositoryProvider).entrar(apto, nome);
    ref.read(sessaoProvider.notifier).entrarMorador(m);
    ref.read(routerProvider).go('/m/inicio');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.read(lavanderonRepositoryProvider);
    final agora = ref.horaDaTela();
    final modo = ref.watch(modoTelaProvider);
    final sessao = ref.watch(sessaoProvider);
    final perfil = sessao.perfil;
    final plataforma = sessao.membro?.plataforma ?? false;
    final condo = ref.watch(condominioProvider).value;
    // As pessoas e o roteiro abaixo só existem no condomínio de exemplo.
    final vision = ref.watch(condoAbertoProvider) == 'vision';
    final t = Theme.of(context).textTheme;

    Widget secao(String s) => Padding(
          padding: const EdgeInsets.only(top: 18, bottom: 8),
          child: Text(s.toUpperCase(), style: const TextStyle(fontSize: 11.5, letterSpacing: 1.2, fontWeight: FontWeight.w900, color: Cores.textoFraco)),
        );

    return Container(
      width: largura,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Cores.borda),
        boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 30, offset: Offset(0, 12))],
      ),
      child: ListView(padding: const EdgeInsets.all(20), children: [
        Row(children: [
          const Icon(Icons.slideshow_rounded, color: Cores.marca),
          const SizedBox(width: Medidas.espacoP),
          Expanded(child: Text('Painel de demonstração', style: t.titleMedium)),
        ]),
        const SizedBox(height: 4),
        const Text('Só existe nesta apresentação. Os dados são fictícios e ficam no navegador.', style: TextStyle(color: Cores.textoSuave, fontSize: 12.5)),
        secao('Relógio simulado'),
        Text(Fmt.hora(agora), style: t.displaySmall?.copyWith(fontWeight: FontWeight.w900, fontFeatures: const [FontFeature.tabularFigures()])),
        Text(Fmt.dataLonga(agora), style: const TextStyle(color: Cores.textoSuave, fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final (r, d) in [('+5 min', const Duration(minutes: 5)), ('+15 min', const Duration(minutes: 15)), ('+1 h', const Duration(hours: 1))])
            FilledButton.tonal(onPressed: () => repo.avancarRelogio(d), child: Text(r)),
        ]),
        const SizedBox(height: 6),
        const Text('Avance o tempo para ver o cronômetro tocar, o prazo de retirada e a liberação de quem não apareceu.', style: TextStyle(color: Cores.textoSuave, fontSize: 12.5)),
        secao('Ver como'),
        GrupoChips(children: [
          ChoiceChip(label: const Text('Morador'), selected: perfil == Perfil.morador, onSelected: (_) => _ir(ref, Perfil.morador)),
          ChoiceChip(label: const Text('Tablet'), selected: perfil == Perfil.tablet, onSelected: (_) => _ir(ref, Perfil.tablet)),
          ChoiceChip(label: const Text('Síndico'), selected: perfil == Perfil.sindico && !plataforma, onSelected: (_) => _ir(ref, Perfil.sindico)),
        ]),
        if (vision) ...[
          const SizedBox(height: 10),
          GrupoChips(children: [
            for (final (a, n) in [('302', 'Maria'), ('410', 'Carlos'), ('105', 'Ana')])
              ActionChip(avatar: const Icon(Icons.person_rounded, size: 18), label: Text('$n · $a'), onPressed: () => _entrarComo(ref, a, n)),
          ]),
        ],
        if (grande) ...[
          secao('Tamanho da tela'),
          SegmentedButton<ModoTela>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: ModoTela.livre, label: Text('Livre'), icon: Icon(Icons.desktop_windows_rounded)),
              ButtonSegment(value: ModoTela.celular, label: Text('Celular'), icon: Icon(Icons.smartphone_rounded)),
              ButtonSegment(value: ModoTela.tablet, label: Text('Tablet'), icon: Icon(Icons.tablet_rounded)),
            ],
            selected: {modo},
            onSelectionChanged: (s) => ref.read(modoTelaProvider.notifier).definir(s.first),
          ),
        ],
        if (vision) secao('Roteiro sugerido'),
        if (vision) for (final (i, passo) in const [
          'Entre como Maria (302): veja o painel ao vivo e a reserva das 19:00 na Lavadora 4.',
          'A Lavadora 4 está livre: toque em "Começar agora" sem esperar as 19:00, escolha o programa e veja o cronômetro.',
          'Avance +5 min, abra a Lavadora 3 (prazo do dono acabou às 18:44) e registre que retirou a roupa e deixou no balcão.',
          'Em Reservar, escolha "Lavar + Secar": a lavagem e a secagem logo depois são reservadas de uma vez.',
          'Troque para o Tablet e use uma máquina sem celular.',
          'Relate um problema numa máquina com reserva e veja a realocação.',
          'Entre como Síndico: ocorrências, aviso de conduta, fechar a lavanderia e estatísticas.',
        ].indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              CircleAvatar(radius: 11, backgroundColor: Cores.fundoDe(Cores.marca), child: Text('${i + 1}', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900, color: Cores.marca))),
              const SizedBox(width: 10),
              Expanded(child: Text(passo, style: const TextStyle(fontSize: 13.5))),
            ]),
          ),
        secao('Dados'),
        OutlinedButton.icon(
          onPressed: () {
            repo.restaurar();
            _sairSemTrocarCondominio(ref);
            ref.read(routerProvider).go('/entrar');
          },
          icon: const Icon(Icons.restart_alt_rounded),
          label: Text(condo == null ? 'Restaurar dados iniciais' : 'Restaurar dados do ${condo.nomeCurto}'),
        ),
      ]),
    );
  }
}

class _AlertaDestaque extends StatelessWidget {
  const _AlertaDestaque({required this.aviso, required this.onFechar});
  final Aviso aviso;
  final VoidCallback onFechar;
  @override
  Widget build(BuildContext context) {
    final (ic, cor) = visualAviso(aviso.categoria);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOutBack,
      builder: (_, v, child) => Transform.translate(offset: Offset(0, -40 * (1 - v)), child: Opacity(opacity: v.clamp(0, 1), child: child)),
      child: Semantics(container: true, liveRegion: true, child: Container(
        constraints: const BoxConstraints(maxWidth: 520),
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: cor.withValues(alpha: 0.5), width: 1.5),
          boxShadow: [BoxShadow(color: cor.withValues(alpha: 0.25), blurRadius: 24, offset: const Offset(0, 8))],
        ),
        child: Row(children: [
          Container(width: 42, height: 42, decoration: BoxDecoration(color: Cores.fundoDe(cor), shape: BoxShape.circle), child: Icon(ic, color: cor)),
          const SizedBox(width: Medidas.espacoM),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(aviso.titulo, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
              Text(aviso.corpoSemTitulo, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Cores.textoSuave, fontSize: 13.5)),
            ]),
          ),
          IconButton(onPressed: onFechar, icon: const Icon(Icons.close_rounded, size: 20, semanticLabel: 'Fechar aviso')),
        ]),
      )),
    );
  }
}
