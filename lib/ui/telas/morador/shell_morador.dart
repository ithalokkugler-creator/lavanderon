import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../dominio.dart';
import '../../tema/tema.dart';
import '../../util/navegacao.dart';
import '../../widgets/base.dart';
import '../../widgets/faixa_estado.dart';
import '../../widgets/logo.dart';

class _Aba {
  const _Aba(this.rota, this.rotulo, this.icone, this.iconeAtivo);
  final String rota, rotulo;
  final IconData icone, iconeAtivo;
}

const _abas = [
  _Aba('/m/inicio', 'Início', Icons.home_outlined, Icons.home_rounded),
  _Aba('/m/reservar', 'Reservar', Icons.calendar_month_outlined, Icons.calendar_month_rounded),
  _Aba('/m/noticias', 'Notícias', Icons.campaign_outlined, Icons.campaign_rounded),
  _Aba('/m/tutoriais', 'Tutoriais', Icons.menu_book_outlined, Icons.menu_book_rounded),
  _Aba('/m/mais', 'Mais', Icons.grid_view_outlined, Icons.grid_view_rounded),
];

/// Moldura do morador: barra inferior no celular, menu lateral no tablet/computador.
class ShellMorador extends ConsumerWidget {
  const ShellMorador({super.key, required this.child, required this.local});
  final Widget child;
  final String local;

  int get _indice {
    for (var i = 0; i < _abas.length; i++) {
      if (local.startsWith(_abas[i].rota)) return i;
    }
    if (local.startsWith('/m/noticia')) return 2;
    if (local.startsWith('/m/tutorial')) return 3;
    if (local.startsWith('/m/maquina') || local.startsWith('/m/reserva/')) return 0;
    return 4;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final largura = MediaQuery.sizeOf(context).width;
    final sessao = ref.watch(sessaoProvider);
    final m = sessao.morador;
    final naoLidas = m == null ? 0 : (ref.watch(noticiasProvider).value ?? const []).where((n) => !n.lidaPor(m.id)).length;
    final i = _indice;

    // Celular deitado: a barra de baixo comeria um terço da tela; o menu vai
    // para o lado, mais estreito.
    final baixa = Medidas.baixa(context);
    if (largura < Medidas.breakTablet && !(baixa && largura >= 560)) {
      return Scaffold(
        body: ComFaixaEstado(child: child),
        bottomNavigationBar: DecoratedBox(
          decoration: const BoxDecoration(border: Border(top: BorderSide(color: Cores.borda))),
          child: NavigationBar(
            selectedIndex: i,
            onDestinationSelected: (n) => context.go(_abas[n].rota),
            destinations: [
              for (var k = 0; k < _abas.length; k++)
                NavigationDestination(
                  icon: Contador(k == 2 ? naoLidas : 0, child: Icon(_abas[k].icone)),
                  selectedIcon: Icon(_abas[k].iconeAtivo),
                  label: _abas[k].rotulo,
                ),
            ],
          ),
        ),
      );
    }

    final extendido = largura >= Medidas.breakDesktop && !baixa;
    return Scaffold(
      body: Row(children: [
        Container(
          width: extendido ? 248 : (baixa ? 76 : 88),
          decoration: const BoxDecoration(color: Colors.white, border: Border(right: BorderSide(color: Cores.borda))),
          child: SafeArea(
            right: false,
            child: ColunaQueRola(child: Column(children: [
              SizedBox(height: baixa ? Medidas.espacoP : Medidas.espacoG),
              if (!baixa) ...[
              extendido ? Padding(padding: const EdgeInsets.symmetric(horizontal: 22), child: Align(alignment: Alignment.centerLeft, child: LogoCicloCerto(altura: 26, assinatura: ref.watch(condominioProvider).value?.assinatura))) : const PortaLogo(tamanho: 40),
              const SizedBox(height: Medidas.espacoG),
              ],
              for (var k = 0; k < _abas.length; k++)
                _ItemMenu(
                  aba: _abas[k],
                  ativo: k == i,
                  extendido: extendido,
                  enxuto: baixa,
                  contador: k == 2 ? naoLidas : 0,
                  onTap: () => context.go(_abas[k].rota),
                ),
              const Spacer(),
              if (m != null && !baixa)
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: extendido
                      ? CartaoBase(
                          padding: const EdgeInsets.all(12),
                          cor: Cores.fundo,
                          child: Row(children: [
                            CircleAvatar(backgroundColor: Cores.marca, child: Text(m.nome.characters.first, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800))),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(m.nome, style: const TextStyle(fontWeight: FontWeight.w800)),
                                Text('Ap ${m.aptoId}', style: const TextStyle(color: Cores.textoSuave, fontSize: 12.5)),
                              ]),
                            ),
                            IconButton(
                              tooltip: 'Sair',
                              icon: const Icon(Icons.logout_rounded, size: 20),
                              onPressed: () {
                                ref.read(sessaoProvider.notifier).sair();
                                context.go('/entrar');
                              },
                            ),
                          ]),
                        )
                      : CircleAvatar(backgroundColor: Cores.marca, child: Text(m.nome.characters.first, style: const TextStyle(color: Colors.white))),
                ),
            ])),
          ),
        ),
        Expanded(child: ComFaixaEstado(child: child)),
      ]),
    );
  }
}

class _ItemMenu extends StatelessWidget {
  const _ItemMenu({required this.aba, required this.ativo, required this.extendido, this.enxuto = false, required this.contador, required this.onTap});
  final _Aba aba;
  final bool ativo, extendido, enxuto;
  final int contador;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final cor = ativo ? Cores.marca : Cores.textoSuave;
    final icone = Contador(contador, child: Icon(ativo ? aba.iconeAtivo : aba.icone, color: cor));
    return Padding(
      padding: enxuto ? const EdgeInsets.symmetric(horizontal: 6, vertical: 1) : const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
      child: Material(
        color: ativo ? Cores.fundoDe(Cores.marca) : Colors.transparent,
        borderRadius: BorderRadius.circular(Medidas.raioMedio),
        child: InkWell(
          borderRadius: BorderRadius.circular(Medidas.raioMedio),
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: extendido ? 14 : 0, vertical: enxuto ? 7 : 12),
            child: extendido
                ? Row(children: [icone, const SizedBox(width: Medidas.espacoM), Text(aba.rotulo, style: TextStyle(color: cor, fontWeight: FontWeight.w800, fontSize: 15))])
                : Column(children: [icone, const SizedBox(height: 4), FittedBox(fit: BoxFit.scaleDown, child: Text(aba.rotulo, maxLines: 1, style: TextStyle(color: cor, fontWeight: FontWeight.w700, fontSize: 12)))]),
          ),
        ),
      ),
    );
  }
}

/// Altura do cabeçalho das páginas: cresce com a letra do aparelho e encolhe
/// com o celular deitado.
double alturaCabecalho(BuildContext context, {bool comSubtitulo = false}) {
  final letra = MediaQuery.textScalerOf(context).scale(10) / 10;
  final largo = MediaQuery.sizeOf(context).width >= Medidas.breakTablet;
  final base = Medidas.baixa(context) ? 50.0 : (largo ? 76.0 : 60.0);
  return base + (letra > 1 ? (letra - 1) * (comSubtitulo ? 48 : 30) : 0);
}

/// Título da página com a linha menor embaixo.
class TituloPagina extends StatelessWidget {
  const TituloPagina(this.titulo, {super.key, this.subtitulo});
  final String titulo;
  final String? subtitulo;
  @override
  Widget build(BuildContext context) {
    final grande = MediaQuery.sizeOf(context).width >= Medidas.breakTablet && !Medidas.baixa(context);
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: grande ? Theme.of(context).textTheme.headlineSmall?.copyWith(height: 1.25) : const TextStyle(height: 1.25)),
      if (subtitulo != null)
        Text(subtitulo!, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, height: 1.3, color: Cores.textoSuave, fontWeight: FontWeight.w700)),
    ]);
  }
}

/// Cabeçalho padrão das páginas internas do morador.
class PaginaMorador extends StatelessWidget {
  const PaginaMorador({super.key, required this.titulo, required this.filhos, this.acoes, this.voltar = false, this.subtitulo, this.sobDemanda = false});
  final String titulo;
  final String? subtitulo;
  final List<Widget> filhos;
  final List<Widget>? acoes;
  final bool voltar;

  /// Listas longas: cada item só é montado quando chega perto da tela.
  final bool sobDemanda;
  @override
  Widget build(BuildContext context) {
    final margem = Medidas.margemDe(context);
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        // A seta fica sobre a margem: ícone e título alinham com os cartões.
        leading: voltar ? IconButton(tooltip: 'Voltar', icon: const Icon(Icons.arrow_back_rounded), onPressed: () => voltarTela(context)) : null,
        leadingWidth: margem + 32,
        toolbarHeight: alturaCabecalho(context, comSubtitulo: subtitulo != null),
        titleSpacing: voltar ? 0 : margem,
        title: TituloPagina(titulo, subtitulo: subtitulo),
        actions: [...?acoes, SizedBox(width: margem)],
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(margem, 4, margem, Medidas.fimDaLista),
        children: sobDemanda
            ? [for (final f in filhos) ConteudoLimitado(child: SizedBox(width: double.infinity, child: f))]
            : [ConteudoLimitado(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: filhos))],
      ),
    );
  }
}
