import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../dominio.dart';
import '../../tema/tema.dart';
import '../../widgets/base.dart';
import '../entrada_tela.dart';

/// Pede o PIN (ou só uma confirmação, se o tablet foi aberto sem PIN) antes
/// de sair do modo tablet. `true` = pode sair.
Future<bool> confirmarSaidaTablet(BuildContext context, WidgetRef ref) async {
  final pin = ref.read(sessaoProvider).pinTablet;
  if (pin == null) {
    return confirmar(
      context,
      titulo: 'Sair do modo tablet?',
      texto: 'O painel da lavanderia sai do ar neste aparelho até alguém abrir de novo.',
      sim: 'Sair do modo tablet',
      nao: 'Continuar no painel',
      perigo: true,
    );
  }
  return await showDialog<bool>(context: context, builder: (_) => DialogoPinTablet(pin: pin)) ?? false;
}

/// Tentativas erradas seguidas até travar, e por quanto tempo.
const _maxErros = 5;
const _espera = Duration(minutes: 1);

/// Vale para o aparelho, e não para a janela: fechar e abrir de novo não
/// zera as tentativas.
int _erros = 0;
DateTime? _travadoAte;

class DialogoPinTablet extends ConsumerStatefulWidget {
  const DialogoPinTablet({super.key, required this.pin});
  final PinTablet pin;
  @override
  ConsumerState<DialogoPinTablet> createState() => _DialogoPinTabletState();
}

class _DialogoPinTabletState extends ConsumerState<DialogoPinTablet> {
  final _campo = TextEditingController();
  final _foco = FocusNode();
  bool _esqueci = false;
  String? _erro;
  Timer? _relogio;

  int get _faltam {
    final ate = _travadoAte;
    if (ate == null) return 0;
    final ms = ate.difference(DateTime.now()).inMilliseconds;
    return ms <= 0 ? 0 : (ms / 1000).ceil();
  }

  @override
  void initState() {
    super.initState();
    if (_faltam > 0) _contar();
  }

  @override
  void dispose() {
    _relogio?.cancel();
    _campo.dispose();
    _foco.dispose();
    super.dispose();
  }

  /// Contagem na tela enquanto está travado.
  void _contar() {
    _relogio?.cancel();
    _relogio = Timer.periodic(const Duration(seconds: 1), (t) {
      if (_faltam == 0) {
        t.cancel();
        _travadoAte = null;
        _erro = null;
      }
      setState(() {});
    });
  }

  void _conferir() {
    if (_faltam > 0) return;
    if (widget.pin.confere(_campo.text)) {
      _erros = 0;
      Navigator.pop(context, true);
      return;
    }
    _campo.clear();
    _foco.requestFocus();
    setState(() {
      _erro = 'PIN errado.';
      if (++_erros >= _maxErros) {
        _erros = 0;
        _travadoAte = DateTime.now().add(_espera);
        _contar();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final travado = _faltam;
    return AlertDialog(
      scrollable: true,
      title: Text(_esqueci ? 'Esqueci o PIN' : 'PIN para sair do modo tablet'),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(child: _esqueci ? _loginSindico() : _campoPin(travado)),
      ),
      actions: [
        if (!_esqueci) TextButton(onPressed: () => setState(() => _esqueci = true), child: const Text('Esqueci o PIN')),
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Continuar no painel')),
        if (!_esqueci) FilledButton(onPressed: travado > 0 ? null : _conferir, child: const Text('Sair')),
      ],
    );
  }

  Widget _campoPin(int travado) => TextField(
        controller: _campo,
        focusNode: _foco,
        autofocus: true,
        enabled: travado == 0,
        obscureText: true,
        textAlign: TextAlign.center,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
        style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w900, letterSpacing: 12),
        onSubmitted: (_) => _conferir(),
        decoration: InputDecoration(
          hintText: '4 números',
          hintStyle: const TextStyle(fontSize: 16, letterSpacing: 0),
          errorText: travado > 0 ? 'Muitas tentativas. Espere $travado s.' : _erro,
        ),
      );

  /// Entrar como equipe libera o tablet: na nuvem o app reabre já na área do
  /// síndico e esquece o modo tablet e o PIN.
  Widget _loginSindico() {
    final conta = ref.watch(contaEquipeProvider);
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('Entre como síndico ou com outra conta da equipe. O tablet sai do modo painel.', style: TextStyle(color: Cores.textoSuave)),
      const SizedBox(height: Medidas.espaco),
      if (conta != null)
        LoginEquipe(conta: conta, explicar: false)
      else
        FilledButton.icon(
          onPressed: () => Navigator.pop(context, true),
          icon: const Icon(Icons.login_rounded),
          label: const RotuloBotao('Entrar como síndico'),
        ),
    ]);
  }
}
