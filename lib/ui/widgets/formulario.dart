import 'dart:async';

import 'package:flutter/material.dart';

import '../tema/tema.dart';
import 'base.dart';

/// Janela com campos que só fecha quando [aoSalvar] dá certo. Se lançar um
/// erro (um campo inválido, sem internet), a explicação aparece na própria
/// janela e nada do que foi digitado se perde.
///
/// [campos] recebe um `setState` para os campos que mudam a janela. Devolve o
/// que [aoSalvar] devolveu, ou `null` se a pessoa desistiu.
Future<T?> abrirFormulario<T>(
  BuildContext context, {
  required String titulo,
  required List<Widget> Function(BuildContext context, StateSetter set) campos,
  required FutureOr<T> Function() aoSalvar,
  String salvar = 'Salvar',
  bool perigo = false,
  double largura = 400,
}) =>
    showDialog<T>(
      context: context,
      builder: (_) => _JanelaFormulario<T>(titulo: titulo, campos: campos, aoSalvar: aoSalvar, salvar: salvar, perigo: perigo, largura: largura),
    );

class _JanelaFormulario<T> extends StatefulWidget {
  const _JanelaFormulario({required this.titulo, required this.campos, required this.aoSalvar, required this.salvar, required this.perigo, required this.largura});
  final String titulo, salvar;
  final List<Widget> Function(BuildContext, StateSetter) campos;
  final FutureOr<T> Function() aoSalvar;
  final bool perigo;
  final double largura;
  @override
  State<_JanelaFormulario<T>> createState() => _JanelaFormularioState<T>();
}

class _JanelaFormularioState<T> extends State<_JanelaFormulario<T>> {
  String? _erro;
  bool _ocupado = false;

  Future<void> _salvar() async {
    setState(() {
      _ocupado = true;
      _erro = null;
    });
    try {
      final r = await widget.aoSalvar();
      if (mounted) Navigator.pop(context, r);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _ocupado = false;
        _erro = textoDoErro(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        scrollable: true,
        title: Text(widget.titulo),
        content: SizedBox(
          width: widget.largura,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              ...widget.campos(context, setState),
              if (_erro != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Semantics(
                    liveRegion: true,
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Icon(Icons.error_outline_rounded, color: Cores.problema, size: 20),
                      const SizedBox(width: Medidas.espacoP),
                      Expanded(child: Text(_erro!, style: const TextStyle(color: Cores.problema, fontWeight: FontWeight.w700))),
                    ]),
                  ),
                ),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: _ocupado ? null : () => Navigator.pop(context), child: const Text('Cancelar')),
          FilledButton(
            style: widget.perigo ? FilledButton.styleFrom(backgroundColor: Cores.problema) : null,
            onPressed: _ocupado ? null : _salvar,
            child: _ocupado ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2.4)) : Text(widget.salvar),
          ),
        ],
      );
}
