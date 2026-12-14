import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/texto.dart' show normalizarTexto, qtd;
import '../../dominio.dart';
import '../../tema/tema.dart';
import '../../util/fmt.dart';
import '../../util/navegacao.dart';
import '../../widgets/base.dart';
import '../../widgets/maquina_widgets.dart';
import 'shell_morador.dart';

(Color, IconData, String) visualPrioridade(PrioridadeNoticia p) => switch (p) {
      PrioridadeNoticia.urgente => (Cores.problema, Icons.priority_high_rounded, 'Urgente'),
      PrioridadeNoticia.importante => (Cores.reservada, Icons.star_rounded, 'Importante'),
      PrioridadeNoticia.informativo => (Cores.marcaClara, Icons.info_rounded, 'Informativo'),
    };

/// Texto simples com "## subtítulo", "- item" e parágrafos separados por linha em branco.
class CorpoTexto extends StatelessWidget {
  const CorpoTexto(this.texto, {super.key});
  final String texto;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final blocos = <Widget>[];
    for (final par in texto.split('\n\n')) {
      final linhas = par.split('\n');
      for (final l in linhas) {
        if (l.startsWith('## ')) {
          blocos.add(Padding(padding: const EdgeInsets.only(top: 14, bottom: 4), child: Text(l.substring(3), style: t.titleMedium)));
        } else if (l.startsWith('- ')) {
          blocos.add(Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 4),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Padding(padding: EdgeInsets.only(top: 8), child: CircleAvatar(radius: 3, backgroundColor: Cores.marca)),
              const SizedBox(width: 10),
              Expanded(child: Text(l.substring(2), style: t.bodyLarge)),
            ]),
          ));
        } else if (l.trim().isNotEmpty) {
          blocos.add(Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(l, style: t.bodyLarge)));
        }
      }
      blocos.add(const SizedBox(height: Medidas.espacoP));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: blocos);
  }
}

// ───────────────────────── Notícias ─────────────────────────

class NoticiasTela extends ConsumerWidget {
  const NoticiasTela({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final agora = ref.horaDaTela();
    final lista = [...(ref.watch(noticiasProvider).value ?? const <Noticia>[])]
      ..sort((a, b) => a.fixada != b.fixada ? (a.fixada ? -1 : 1) : b.publicadaEm.compareTo(a.publicadaEm));
    final eu = ref.watch(sessaoProvider).moradorEfetivo?.id;
    return PaginaMorador(
      titulo: 'Notícias',
      subtitulo: 'Comunicados do síndico',
      filhos: [
        if (lista.isEmpty) const EstadoVazio(icone: Icons.campaign_outlined, titulo: 'Nenhum comunicado ainda'),
        for (final n in lista) Padding(padding: const EdgeInsets.only(bottom: 12), child: CartaoNoticia(noticia: n, agora: agora, lida: n.lidaPor(eu), onTap: () => abrirTela(context, '/m/noticia/${n.id}'))),
      ],
    );
  }
}

class CartaoNoticia extends StatelessWidget {
  const CartaoNoticia({super.key, required this.noticia, required this.agora, this.lida = true, this.onTap});
  final Noticia noticia;
  final DateTime agora;

  /// Quem está vendo já leu? Sem ninguém identificado (tablet), não há o que
  /// destacar.
  final bool lida;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final (cor, ic, rot) = visualPrioridade(noticia.prioridade);
    return CartaoBase(
      onTap: onTap,
      corBorda: noticia.prioridade == PrioridadeNoticia.urgente ? cor.withValues(alpha: 0.4) : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Wrap(spacing: Medidas.espacoP, runSpacing: 4, children: [
              Selo(cor: cor, icone: ic, texto: rot),
              if (noticia.fixada) const Selo(cor: Cores.textoSuave, icone: Icons.push_pin_rounded, texto: 'Fixada'),
            ]),
          ),
          if (!lida) Container(width: 10, height: 10, decoration: const BoxDecoration(color: Cores.marca, shape: BoxShape.circle)),
        ]),
        const SizedBox(height: 10),
        Text(noticia.titulo, style: TextStyle(fontSize: 17, fontWeight: lida ? FontWeight.w700 : FontWeight.w900)),
        const SizedBox(height: 4),
        Text(noticia.resumo, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Cores.textoSuave)),
        const SizedBox(height: Medidas.espacoP),
        TextoPartes('${noticia.autor} · ${Fmt.dia(noticia.publicadaEm, agora)}', style: const TextStyle(color: Cores.textoFraco, fontSize: 12.5, fontWeight: FontWeight.w700)),
      ]),
    );
  }
}

class NoticiaTela extends ConsumerStatefulWidget {
  const NoticiaTela({super.key, required this.id});
  final String id;
  @override
  ConsumerState<NoticiaTela> createState() => _NoticiaTelaState();
}

class _NoticiaTelaState extends ConsumerState<NoticiaTela> {
  @override
  void initState() {
    super.initState();
    final eu = ref.read(sessaoProvider).moradorEfetivo;
    if (eu != null) Future.microtask(() => _marcarLida(eu));
  }

  /// Sem internet a leitura não é registrada: a notícia abre do mesmo jeito.
  Future<void> _marcarLida(Morador eu) async {
    if (!mounted) return;
    try {
      await ref.read(lavanderonRepositoryProvider).marcarNoticiaLida(widget.id, eu);
    } catch (e) {
      debugPrint('CicloCerto: leitura não registrada: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final lista = ref.watch(noticiasProvider);
    final n = (lista.value ?? const <Noticia>[]).where((x) => x.id == widget.id).firstOrNull;
    if (n == null) {
      return PaginaMorador(titulo: 'Notícia', voltar: true, filhos: [
        CarregandoOuNada(
          carregando: lista.isLoading && !lista.hasValue,
          vazio: EstadoVazio(icone: Icons.campaign_outlined, titulo: 'Este comunicado não está mais no ar', acao: 'Ver notícias', onAcao: () => context.go('/m/noticias')),
        ),
      ]);
    }
    final (cor, ic, rot) = visualPrioridade(n.prioridade);
    return PaginaMorador(
      titulo: 'Notícia',
      voltar: true,
      filhos: [
        ConteudoLimitado(
          largura: 760,
          child: CartaoBase(
            padding: const EdgeInsets.all(26),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Selo(cor: cor, icone: ic, texto: rot),
              const SizedBox(height: Medidas.espacoM),
              Text(n.titulo, style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 6),
              TextoPartes('${n.autor} · ${Fmt.dataLonga(n.publicadaEm)} · ${qtd(n.leituras, 'leitura')}', style: const TextStyle(color: Cores.textoSuave, fontWeight: FontWeight.w700)),
              const Divider(height: 34),
              CorpoTexto(n.corpo),
            ]),
          ),
        ),
      ],
    );
  }
}

// ───────────────────────── Tutoriais ─────────────────────────

class IconeCategoria extends StatelessWidget {
  const IconeCategoria(this.categoria, {super.key, required this.cor});
  final String categoria;
  final Color cor;
  @override
  Widget build(BuildContext context) {
    final x = categoria.toLowerCase();
    if (x.contains('secad')) return IconeTipo(TipoMaquina.secadora, cor: cor);
    if (x.contains('lavad')) return IconeTipo(TipoMaquina.lavadora, cor: cor);
    final icone = x.contains('etiqueta') || x.contains('símbol')
        ? Icons.label_rounded
        : x.contains('segur') || x.contains('cuidad')
            ? Icons.health_and_safety_rounded
            : x.contains('produto') || x.contains('dosag')
                ? Icons.water_drop_rounded
                : x.contains('primeir') || x.contains('sistema')
                    ? Icons.rocket_launch_rounded
                    : Icons.menu_book_rounded;
    return Icon(icone, color: cor);
  }
}

class TutoriaisTela extends ConsumerStatefulWidget {
  const TutoriaisTela({super.key, this.rotaBase = '/m/tutorial'});
  final String rotaBase;
  @override
  ConsumerState<TutoriaisTela> createState() => _TutoriaisTelaState();
}

class _TutoriaisTelaState extends ConsumerState<TutoriaisTela> {
  String _busca = '';
  @override
  Widget build(BuildContext context) => PaginaMorador(
        titulo: 'Tutoriais',
        subtitulo: 'Como lavar e secar do jeito certo',
        filhos: [ListaTutoriais(busca: _busca, onBusca: (v) => setState(() => _busca = v), onAbrir: (t) => abrirTela(context, '${widget.rotaBase}/${t.id}'))],
      );
}

class ListaTutoriais extends ConsumerWidget {
  const ListaTutoriais({super.key, required this.busca, required this.onBusca, required this.onAbrir});
  final String busca;
  final ValueChanged<String> onBusca;
  final void Function(Tutorial) onAbrir;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final todos = ref.watch(tutoriaisProvider).value ?? const <Tutorial>[];
    final q = normalizarTexto(busca);
    final lista = q.isEmpty
        ? todos
        : todos.where((t) => normalizarTexto('${t.titulo} ${t.resumo} ${t.categoria} ${t.passos.map((p) => '${p.titulo} ${p.texto}').join(' ')}').contains(q)).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(onChanged: onBusca, decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Buscar: edredom, tênis, lã, filtro…')),
      const SizedBox(height: Medidas.espaco),
      LayoutBuilder(builder: (context, c) {
        final cols = c.maxWidth >= 1000 ? 3 : (c.maxWidth >= 620 ? 2 : 1);
        return Wrap(spacing: 12, runSpacing: 12, children: [
          for (final t in lista)
            SizedBox(
              width: (c.maxWidth - (cols - 1) * 12) / cols,
              child: CartaoBase(
                onTap: () => onAbrir(t),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(color: Cores.fundoDe(Cores.agua), borderRadius: BorderRadius.circular(Medidas.raioMedio)),
                    alignment: Alignment.center,
                    child: IconeCategoria(t.categoria, cor: Cores.aguaEscura),
                  ),
                  const SizedBox(width: Medidas.espacoM),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(t.categoria.toUpperCase(), style: const TextStyle(fontSize: 11, letterSpacing: 1, fontWeight: FontWeight.w900, color: Cores.textoFraco)),
                      const SizedBox(height: 2),
                      Text(t.titulo, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5)),
                      const SizedBox(height: 4),
                      Text(t.resumo, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Cores.textoSuave, fontSize: 13.5)),
                      const SizedBox(height: Medidas.espacoP),
                      TextoPartes('${qtd(t.passos.length, 'passo')} · ${t.minutos} min de leitura', style: const TextStyle(color: Cores.textoFraco, fontSize: 12, fontWeight: FontWeight.w700)),
                    ]),
                  ),
                ]),
              ),
            ),
        ]);
      }),
      if (lista.isEmpty) const EstadoVazio(icone: Icons.search_off_rounded, titulo: 'Nada encontrado'),
    ]);
  }
}

class TutorialTela extends ConsumerWidget {
  const TutorialTela({super.key, required this.id});
  final String id;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lista = ref.watch(tutoriaisProvider);
    final t = (lista.value ?? const <Tutorial>[]).where((x) => x.id == id).firstOrNull;
    if (t == null) {
      return PaginaMorador(titulo: 'Tutorial', voltar: true, filhos: [
        CarregandoOuNada(
          carregando: lista.isLoading && !lista.hasValue,
          vazio: EstadoVazio(icone: Icons.menu_book_outlined, titulo: 'Este tutorial não existe mais', acao: 'Ver tutoriais', onAcao: () => context.go('/m/tutoriais')),
        ),
      ]);
    }
    return PaginaMorador(titulo: 'Tutorial', voltar: true, filhos: [ConteudoLimitado(largura: 760, child: DetalheTutorial(tutorial: t))]);
  }
}

class DetalheTutorial extends StatelessWidget {
  const DetalheTutorial({super.key, required this.tutorial});
  final Tutorial tutorial;
  @override
  Widget build(BuildContext context) {
    final t = tutorial;
    final tt = Theme.of(context).textTheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          gradient: Cores.degradePronta,
          borderRadius: BorderRadius.circular(Medidas.raio),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            IconeCategoria(t.categoria, cor: Colors.white),
            const SizedBox(width: Medidas.espacoP),
            Flexible(child: Text(t.categoria, style: const TextStyle(color: Cores.claroSuave, fontWeight: FontWeight.w800))),
            if (t.tipoMaquina != null) ...[const SizedBox(width: Medidas.espacoP), IconeTipo(t.tipoMaquina!, cor: Cores.claroSuave, tamanho: 18)],
          ]),
          const SizedBox(height: 10),
          Text(t.titulo, style: tt.headlineSmall?.copyWith(color: Colors.white)),
          const SizedBox(height: 6),
          Text(t.resumo, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
        ]),
      ),
      const SizedBox(height: Medidas.espaco),
      for (final (i, p) in t.passos.indexed)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: CartaoBase(
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              CircleAvatar(radius: 16, backgroundColor: Cores.marca, child: Text('${i + 1}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900))),
              const SizedBox(width: Medidas.espacoM),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(p.titulo, style: tt.titleMedium),
                  const SizedBox(height: 4),
                  Text(p.texto, style: tt.bodyLarge),
                  if (p.dica != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(color: Cores.fundoDe(Cores.reservada), borderRadius: BorderRadius.circular(Medidas.raioPequeno)),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Icon(Icons.lightbulb_rounded, color: Cores.reservada, size: 20),
                        const SizedBox(width: Medidas.espacoP),
                        Expanded(child: Text(p.dica!, style: const TextStyle(fontWeight: FontWeight.w600))),
                      ]),
                    ),
                  ],
                ]),
              ),
            ]),
          ),
        ),
    ]);
  }
}
