import 'dart:async';

import 'package:flutter/material.dart';

import '../tema/tema.dart';

/// Uma mensagem curta para quem usa ("Reservado!", "Sem conexão…").
class Mensagem {
  const Mensagem(this.texto, {this.erro = false, this.acao, this.onAcao});
  final String texto;
  final bool erro;

  /// Um botão ao lado da mensagem (ex.: "Pôr na agenda").
  final String? acao;
  final VoidCallback? onAcao;
}

/// Mostra [m] na [FaixaMensagem] da tela. Fora do app (uma tela solta, sem
/// moldura), usa o aviso de rodapé comum.
void mostrarMensagem(BuildContext context, Mensagem m) {
  final central = context.getInheritedWidgetOfExactType<_Escopo>()?.central;
  if (central != null && central._faixas > 0) return central._mostrar(m);
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(backgroundColor: m.erro ? Cores.problema : null, content: Text(m.texto)));
}

/// Guarda a mensagem do momento. Quem mostra é a [FaixaMensagem] de cada
/// moldura: ela entra no desenho da tela, num espaço só dela, em vez de
/// flutuar por cima. Assim nunca cobre um botão.
class CentralMensagens extends StatefulWidget {
  const CentralMensagens({super.key, required this.child});
  final Widget child;

  @override
  State<CentralMensagens> createState() => _CentralMensagensState();
}

class _CentralMensagensState extends State<CentralMensagens> {
  final _atual = ValueNotifier<Mensagem?>(null);
  Timer? _timer;

  /// Faixas na tela. Sem nenhuma, a mensagem não teria onde aparecer.
  int _faixas = 0;

  void _mostrar(Mensagem m) {
    _timer?.cancel();
    _atual.value = m;
    // Com botão, ou erro para ler com calma, fica mais tempo.
    _timer = Timer(Duration(seconds: m.acao != null ? 8 : (m.erro ? 6 : 4)), _fechar);
  }

  void _fechar() {
    _timer?.cancel();
    _atual.value = null;
  }

  @override
  void dispose() {
    _timer?.cancel();
    _atual.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _Escopo(central: this, child: widget.child);
}

class _Escopo extends InheritedWidget {
  const _Escopo({required this.central, required super.child});
  final _CentralMensagensState central;
  @override
  bool updateShouldNotify(_Escopo old) => old.central != central;
}

/// Lugar da mensagem dentro de uma moldura. Sem mensagem, não ocupa nada.
class FaixaMensagem extends StatefulWidget {
  const FaixaMensagem({super.key, this.noLugarDe});

  /// O que aparece aqui quando não há mensagem. Na barra do tablet, o logotipo
  /// dá lugar à mensagem por alguns segundos: nada muda de posição e nenhum
  /// botão fica coberto.
  final Widget? noLugarDe;
  @override
  State<FaixaMensagem> createState() => _FaixaMensagemState();
}

class _FaixaMensagemState extends State<FaixaMensagem> {
  _CentralMensagensState? _central;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final c = context.getInheritedWidgetOfExactType<_Escopo>()?.central;
    if (c == _central) return;
    _central?._faixas--;
    c?._faixas++;
    _central = c;
  }

  @override
  void dispose() {
    _central?._faixas--;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _central;
    if (c == null) return const SizedBox.shrink();
    return ValueListenableBuilder(
      valueListenable: c._atual,
      builder: (context, m, _) => widget.noLugarDe != null ? _barra(m, c) : AnimatedSize(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        alignment: Alignment.topCenter,
        child: m == null
            ? const SizedBox(width: double.infinity)
            : Padding(
                padding: const EdgeInsets.all(Medidas.espacoP),
                child: Center(heightFactor: 1, child: _Cartao(m, onFechar: c._fechar)),
              ),
      ),
    );
  }

  Widget _barra(Mensagem? m, _CentralMensagensState c) => AnimatedSwitcher(
        duration: const Duration(milliseconds: 180),
        layoutBuilder: (atual, antigos) => Stack(alignment: Alignment.centerLeft, children: [...antigos, ?atual]),
        child: m == null ? widget.noLugarDe : _Cartao(m, key: ObjectKey(m), linhas: 2, onFechar: c._fechar),
      );
}

class _Cartao extends StatelessWidget {
  const _Cartao(this.m, {super.key, required this.onFechar, this.linhas});
  final Mensagem m;

  /// Limite de linhas, onde a altura é fixa (barra do tablet).
  final int? linhas;
  final VoidCallback onFechar;

  @override
  Widget build(BuildContext context) {
    final temAcao = m.acao != null && m.onAcao != null;
    final acao = TextButton(
      style: TextButton.styleFrom(foregroundColor: const Color(0xFF9CC8FF)),
      onPressed: () {
        onFechar();
        m.onAcao?.call();
      },
      child: Text(m.acao ?? ''),
    );
    // No celular em pé o botão vai para baixo: ao lado, o texto ficava em
    // quatro linhas curtas.
    final embaixo = temAcao && linhas == null && MediaQuery.sizeOf(context).width < 480;
    final linha = Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(m.erro ? Icons.error_outline_rounded : Icons.check_circle_rounded, color: m.erro ? Colors.white : const Color(0xFF7CE38B), size: 22),
      const SizedBox(width: 10),
      Flexible(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: Medidas.espacoP),
          child: Text(m.texto,
              maxLines: linhas,
              overflow: linhas == null ? null : TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 14, height: 1.3)),
        ),
      ),
      if (temAcao && !embaixo) acao,
      IconButton(tooltip: 'Fechar mensagem', onPressed: onFechar, icon: const Icon(Icons.close_rounded, size: 18, color: Colors.white)),
    ]);
    return Semantics(
      container: true,
      liveRegion: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620),
        child: Material(
          color: m.erro ? Cores.problema : Cores.texto,
          borderRadius: BorderRadius.circular(Medidas.raioMedio),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.only(left: 14, right: 2),
            child: embaixo
                ? Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    linha,
                    // Alinhado com o texto, depois do ícone.
                    Padding(padding: const EdgeInsets.only(left: 18), child: acao),
                  ])
                : linha,
          ),
        ),
      ),
    );
  }
}

/// Conteúdo com a faixa de mensagem embaixo: enquanto ela aparece, a área de
/// rolagem encolhe um pouco e nada fica escondido atrás.
class ComMensagens extends StatelessWidget {
  const ComMensagens({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Column(children: [
        Expanded(child: child),
        const FaixaMensagem(),
      ]);
}
