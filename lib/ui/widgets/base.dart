import 'package:flutter/material.dart';

import '../dominio.dart';
import '../tema/tema.dart';
import 'icone_tipo.dart';
import 'mensagens.dart';
import 'texto_partes.dart';

export 'texto_partes.dart';

/// Limita a largura do conteúdo em telas grandes e centraliza.
class ConteudoLimitado extends StatelessWidget {
  const ConteudoLimitado({super.key, required this.child, this.largura = Medidas.larguraMaxConteudo});
  final Widget child;
  final double largura;
  @override
  Widget build(BuildContext context) =>
      Align(alignment: Alignment.topCenter, heightFactor: 1, child: ConstrainedBox(constraints: BoxConstraints(maxWidth: largura), child: child));
}

/// Coluna que ocupa a altura toda e, quando falta espaço (celular deitado,
/// letra grande, teclado aberto), rola em vez de estourar.
class ColunaQueRola extends StatelessWidget {
  const ColunaQueRola({super.key, required this.child, this.rodape, this.padding = EdgeInsets.zero});
  final Widget child;

  /// Fica no pé enquanto houver espaço (menu lateral); senão vem depois do
  /// resto. Dispensa o [Spacer] e a medida prévia, que erra com letra grande.
  final Widget? rodape;
  final EdgeInsets padding;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, c) => SingleChildScrollView(
          padding: padding,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: (c.maxHeight - padding.vertical).clamp(0, double.infinity)),
            child: rodape == null ? IntrinsicHeight(child: child) : Column(mainAxisAlignment: MainAxisAlignment.spaceBetween, crossAxisAlignment: CrossAxisAlignment.stretch, children: [child, rodape!]),
          ),
        ),
      );
}

class CartaoBase extends StatefulWidget {
  const CartaoBase({super.key, required this.child, this.padding = Medidas.dentro, this.onTap, this.cor, this.corBorda, this.raio = Medidas.raio});
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? cor;
  final Color? corBorda;
  final double raio;
  @override
  State<CartaoBase> createState() => _CartaoBaseState();
}

class _CartaoBaseState extends State<CartaoBase> {
  /// Chegou aqui pelo teclado: o contorno mostra onde a pessoa está.
  bool _foco = false;

  @override
  Widget build(BuildContext context) {
    final destaque = _foco && widget.onTap != null;
    final forma = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(widget.raio),
      side: destaque
          ? const BorderSide(color: Cores.texto, width: 3)
          : BorderSide(color: widget.corBorda ?? Cores.borda, width: widget.corBorda == null ? 1 : 1.5),
    );
    final filho = Padding(padding: widget.padding, child: widget.child);
    return Material(
      color: widget.cor ?? Colors.white,
      shape: forma,
      clipBehavior: Clip.antiAlias,
      child: widget.onTap == null
          ? filho
          : InkWell(
              onTap: widget.onTap,
              onFocusChange: (f) => setState(() => _foco = f && FocusManager.instance.highlightMode == FocusHighlightMode.traditional),
              child: filho,
            ),
    );
  }
}

/// Opções em pílulas. Todas as fileiras do app usam este mesmo espaço: cada
/// pílula tem 44 px de altura de toque, então as linhas quase encostam (a
/// folga entre elas já está dentro do alvo).
///
/// Com [umaLinha], no celular as opções ficam em uma linha só que rola para o
/// lado, em vez de empilhar em várias.
class GrupoChips extends StatelessWidget {
  const GrupoChips({super.key, required this.children, this.umaLinha = false});
  final List<Widget> children;
  final bool umaLinha;

  @override
  Widget build(BuildContext context) {
    final letraGrande = MediaQuery.textScalerOf(context).scale(10) > 12;
    final Widget filas;
    if (umaLinha && MediaQuery.sizeOf(context).width < Medidas.breakTablet) {
      filas = SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        // As pílulas rolam até a borda da tela, por cima da margem: dá para
        // ver que há mais ao lado.
        clipBehavior: Clip.none,
        child: Row(children: [
          for (final (i, c) in children.indexed) ...[if (i > 0) const SizedBox(width: Medidas.espacoP), c],
        ]),
      );
    } else {
      filas = Wrap(spacing: Medidas.espacoP, runSpacing: letraGrande ? 6 : 0, children: children);
    }
    final tema = Theme.of(context);
    return Theme(
      data: tema.copyWith(materialTapTargetSize: MaterialTapTargetSize.padded, visualDensity: const VisualDensity(vertical: -1)),
      child: filas,
    );
  }
}

class TituloSecao extends StatelessWidget {
  const TituloSecao(this.titulo, {super.key, this.subtitulo, this.acao, this.onAcao});
  final String titulo;
  final String? subtitulo;
  final String? acao;
  final VoidCallback? onAcao;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.only(bottom: acao == null ? Medidas.espacoM : 4, top: acao == null ? Medidas.espacoP : 0),
      child: Row(
        children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(titulo, style: t.titleLarge),
              if (subtitulo != null) TextoPartes(subtitulo!, style: t.bodyMedium?.copyWith(color: Cores.textoSuave)),
            ]),
          ),
          if (acao != null) TextButton(onPressed: onAcao, child: Text(acao!)),
        ],
      ),
    );
  }
}

/// Selo de status: cor + ícone + texto.
class Selo extends StatelessWidget {
  const Selo({super.key, required this.cor, required this.texto, this.icone, this.forte = false});
  final Color cor;
  final String texto;
  final IconData? icone;
  final bool forte;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(color: forte ? cor : Cores.fundoDe(cor), borderRadius: BorderRadius.circular(999)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icone != null) ...[Icon(icone, size: 15, color: forte ? Colors.white : cor), const SizedBox(width: 5)],
          Flexible(
            child: Text(texto,
                // Com a letra do aparelho aumentada, quebra em vez de cortar.
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: forte ? Colors.white : cor, letterSpacing: 0.2)),
          ),
        ]),
      );
}

class EstadoVazio extends StatelessWidget {
  const EstadoVazio({super.key, required this.icone, required this.titulo, this.texto, this.acao, this.onAcao});
  final IconData icone;
  final String titulo;
  final String? texto;
  final String? acao;
  final VoidCallback? onAcao;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(color: Cores.fundoDe(Cores.marca), shape: BoxShape.circle),
            child: Icon(icone, size: 34, color: Cores.marca),
          ),
          const SizedBox(height: Medidas.espacoM),
          Text(titulo, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
          if (texto != null) ...[
            const SizedBox(height: 6),
            Text(texto!, textAlign: TextAlign.center, style: const TextStyle(color: Cores.textoSuave)),
          ],
          if (acao != null) ...[const SizedBox(height: Medidas.espaco), FilledButton(onPressed: onAcao, child: Text(acao!))],
        ]),
      );
}

/// Título à esquerda e etiqueta encostada na direita. Quando os dois não
/// cabem na mesma linha (letra do aparelho aumentada), a etiqueta desce, em
/// vez de os dois se espremerem meio a meio.
class TituloComEtiqueta extends StatelessWidget {
  const TituloComEtiqueta({super.key, required this.titulo, required this.etiqueta});
  final Widget titulo, etiqueta;
  @override
  Widget build(BuildContext context) => SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: Medidas.espacoP,
          runSpacing: 6,
          children: [titulo, etiqueta],
        ),
      );
}

/// Enquanto os dados não chegaram, uma rodinha; se chegaram e o que a pessoa
/// procurava não está neles, [vazio] explica (em vez de girar para sempre).
class CarregandoOuNada extends StatelessWidget {
  const CarregandoOuNada({super.key, required this.carregando, required this.vazio});
  final bool carregando;
  final Widget vazio;
  @override
  Widget build(BuildContext context) =>
      carregando ? const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())) : vazio;
}

/// Algo não carregou: explica sem termos técnicos e deixa tentar de novo.
class ErroAmigavel extends StatelessWidget {
  const ErroAmigavel({super.key, required this.erro, required this.onTentar, this.titulo = 'Não deu para carregar'});
  final Object erro;
  final VoidCallback onTentar;
  final String titulo;
  @override
  Widget build(BuildContext context) => EstadoVazio(
        icone: Icons.cloud_off_rounded,
        titulo: titulo,
        texto: erro is AppErro ? textoDoErro(erro) : 'Confira a internet e tente de novo.',
        acao: 'Tentar de novo',
        onAcao: onTentar,
      );
}

/// Rótulo de botão em uma linha só. Se faltar espaço, a letra encolhe um
/// pouco; com a letra do aparelho bem aumentada, quebra em duas linhas.
class RotuloBotao extends StatelessWidget {
  const RotuloBotao(this.texto, {super.key});
  final String texto;
  @override
  Widget build(BuildContext context) => MediaQuery.textScalerOf(context).scale(10) > 13
      ? Text(texto, textAlign: TextAlign.center)
      : FittedBox(fit: BoxFit.scaleDown, child: Text(texto, maxLines: 1, softWrap: false));
}

/// Faixa de alerta no topo das telas (fechada, reserva afetada, roupas retiradas...).
class FaixaAlerta extends StatelessWidget {
  const FaixaAlerta({super.key, required this.cor, required this.icone, required this.titulo, this.texto, this.acao, this.onTap, this.linhas});
  final Color cor;
  final IconData icone;
  final String titulo;
  final String? texto;
  final String? acao;
  final VoidCallback? onTap;

  /// Limite de linhas do texto, quando o toque abre a versão inteira.
  final int? linhas;
  @override
  Widget build(BuildContext context) => CartaoBase(
        cor: Cores.fundoDe(cor),
        corBorda: cor.withValues(alpha: 0.35),
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
        onTap: onTap,
        raio: Medidas.raioMedio,
        child: Row(children: [
          Icon(icone, color: cor),
          const SizedBox(width: Medidas.espacoM),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(titulo, style: TextStyle(fontWeight: FontWeight.w800, color: cor)),
              if (texto != null)
                TextoPartes(texto!, maxLines: linhas, overflow: linhas == null ? null : TextOverflow.ellipsis, style: const TextStyle(color: Cores.texto, fontSize: 13.5, height: 1.35)),
            ]),
          ),
          if (acao != null) Text(acao!, style: TextStyle(color: cor, fontWeight: FontWeight.w800)),
          if (onTap != null) Icon(Icons.chevron_right, color: cor),
        ]),
      );
}

/// Botão que executa uma ação assíncrona, mostra carregamento, bloqueia toque duplo
/// e traduz [AppErro] em mensagem amigável.
///
/// [onPressed] devolve `true` se a ação aconteceu e `false` se a pessoa
/// desistiu no meio (cancelou um diálogo, por exemplo): [sucesso] só aparece
/// com `true`. Para a tecla Enter fazer o mesmo que o toque, use uma
/// `GlobalKey<BotaoAcaoState>` e chame [BotaoAcaoState.executar].
class BotaoAcao extends StatefulWidget {
  const BotaoAcao({super.key, required this.rotulo, required this.onPressed, this.icone, this.estilo = EstiloBotao.cheio, this.cor, this.expandir = true, this.sucesso});
  final String rotulo;
  final Future<bool> Function()? onPressed;
  final IconData? icone;
  final EstiloBotao estilo;
  final Color? cor;
  final bool expandir;
  final String? sucesso;
  @override
  State<BotaoAcao> createState() => BotaoAcaoState();
}

enum EstiloBotao { cheio, contorno, texto }

class BotaoAcaoState extends State<BotaoAcao> {
  bool _ocupado = false;

  /// Erro mostrado junto do botão, em diálogos e folhas (o aviso do rodapé
  /// ficaria escondido atrás deles).
  String? _erro;

  Future<void> executar() async {
    if (_ocupado || widget.onPressed == null) return;
    setState(() {
      _ocupado = true;
      _erro = null;
    });
    try {
      final feito = await widget.onPressed!();
      if (feito && mounted && widget.sucesso != null) mostrarSucesso(context, widget.sucesso!);
    } catch (e) {
      if (!mounted) return;
      if (ModalRoute.of(context) is PopupRoute) {
        setState(() => _erro = textoDoErro(e));
      } else {
        mostrarErro(context, e);
      }
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final filho = _ocupado
        ? SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: widget.estilo == EstiloBotao.cheio ? Colors.white : null))
        : Row(mainAxisSize: MainAxisSize.min, children: [
            if (widget.icone != null) ...[Icon(widget.icone, size: 20), const SizedBox(width: Medidas.espacoP)],
            Flexible(child: Text(widget.rotulo, textAlign: TextAlign.center)),
          ]);
    final onP = widget.onPressed == null ? null : executar;
    final Widget b = switch (widget.estilo) {
      EstiloBotao.cheio => FilledButton(
          onPressed: onP,
          style: widget.cor == null ? null : FilledButton.styleFrom(backgroundColor: widget.cor),
          child: filho),
      EstiloBotao.contorno => OutlinedButton(
          onPressed: onP,
          style: widget.cor == null ? null : OutlinedButton.styleFrom(foregroundColor: widget.cor, side: BorderSide(color: widget.cor!.withValues(alpha: 0.5), width: 1.5)),
          child: filho),
      EstiloBotao.texto => TextButton(onPressed: onP, child: filho),
    };
    final botao = widget.expandir ? SizedBox(width: double.infinity, child: b) : b;
    if (_erro == null) return botao;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: widget.expandir ? CrossAxisAlignment.stretch : CrossAxisAlignment.end, children: [
      Padding(
        padding: const EdgeInsets.only(bottom: Medidas.entreCartoes),
        child: Text(_erro!, style: const TextStyle(color: Cores.problema, fontWeight: FontWeight.w700)),
      ),
      botao,
    ]);
  }
}

/// Folha inferior que cresce até o tamanho do conteúdo (quase a tela toda,
/// se preciso) e rola quando não cabe — no celular nada fica cortado. Abre
/// por cima da barra de navegação.
///
/// Com [rola] `false`, o conteúdo cuida da própria rolagem (veja
/// [FolhaComRodape]).
Future<T?> abrirFolha<T>(BuildContext context, WidgetBuilder builder, {bool rola = true}) => showModalBottomSheet<T>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (c) => Padding(
        // O teclado não pode cobrir o campo nem o botão.
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
        child: rola ? SingleChildScrollView(child: builder(c)) : builder(c),
      ),
    );

/// Conteúdo de folha com a ação principal sempre à vista no pé, enquanto o
/// resto rola atrás. Abrir com `abrirFolha(..., rola: false)`.
class FolhaComRodape extends StatelessWidget {
  const FolhaComRodape({super.key, required this.child, required this.rodape});
  final Widget child, rodape;
  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Flexible(child: SingleChildScrollView(padding: Medidas.folha, child: child)),
        DecoratedBox(
          decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: Cores.borda))),
          child: SafeArea(
            top: false,
            child: Padding(padding: EdgeInsets.fromLTRB(20, Medidas.baixa(context) ? 8 : 12, 20, Medidas.baixa(context) ? 8 : 14), child: rodape),
          ),
        ),
      ]);
}

/// [acao] e [onAcao]: um botão ao lado da mensagem (ex.: "Pôr na agenda").
void mostrarSucesso(BuildContext context, String msg, {String? acao, VoidCallback? onAcao}) =>
    mostrarMensagem(context, Mensagem(msg, acao: acao, onAcao: onAcao));

/// Mensagem para a pessoa: nunca o erro técnico.
String textoDoErro(Object e) => e is AppErro ? e.mensagem : 'Algo deu errado. Tente de novo.';

void mostrarErro(BuildContext context, Object e) => mostrarMensagem(context, Mensagem(textoDoErro(e), erro: true));

Future<bool> confirmar(BuildContext context, {required String titulo, required String texto, String sim = 'Confirmar', String nao = 'Voltar', bool perigo = false}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      scrollable: true,
      title: Text(titulo),
      content: TextoPartes(texto),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(nao)),
        FilledButton(
          style: perigo ? FilledButton.styleFrom(backgroundColor: Cores.problema) : null,
          onPressed: () => Navigator.pop(c, true),
          child: Text(sim),
        ),
      ],
    ),
  );
  return r ?? false;
}

/// Contador vermelho (avisos não lidos etc.).
class Contador extends StatelessWidget {
  const Contador(this.n, {super.key, required this.child});
  final int n;
  final Widget child;
  @override
  Widget build(BuildContext context) => Badge(
        isLabelVisible: n > 0,
        backgroundColor: Cores.problema,
        label: Text('$n', style: const TextStyle(fontWeight: FontWeight.w800)),
        child: child,
      );
}

/// Linha "rótulo: valor" usada em detalhes.
class LinhaInfo extends StatelessWidget {
  const LinhaInfo(IconData this.icone, this.texto, {super.key, this.cor}) : tipo = null;

  /// Com o ícone da lavadora ou da secadora.
  const LinhaInfo.maquina(TipoMaquina this.tipo, this.texto, {super.key, this.cor}) : icone = null;
  final IconData? icone;
  final TipoMaquina? tipo;
  final String texto;
  final Color? cor;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          tipo == null ? Icon(icone, size: 18, color: cor ?? Cores.textoSuave) : IconeTipo(tipo!, tamanho: 18, cor: cor ?? Cores.textoSuave),
          const SizedBox(width: 10),
          Expanded(child: TextoPartes(texto, style: TextStyle(color: cor ?? Cores.texto, fontWeight: FontWeight.w600))),
        ]),
      );
}
