import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';

class CampoOperacao {
  const CampoOperacao(
    this.chave,
    this.rotulo, {
    this.inicial,
    this.opcoes,
    this.obrigatorio = false,
    this.multilinha = false,
    this.numero = false,
    this.codigoSecreto = false,
  });

  final String chave, rotulo;
  final Object? inicial;
  final Map<String, String>? opcoes;
  final bool obrigatorio, multilinha, numero, codigoSecreto;
}

String mensagemOperacao(Object erro) {
  if (erro is FirebaseFunctionsException &&
      (erro.message?.isNotEmpty ?? false)) {
    return erro.message!;
  }
  return 'Não foi possível concluir. Verifique os emuladores e tente novamente.';
}

Future<bool> formularioOperacao(
  BuildContext context, {
  required String titulo,
  required List<CampoOperacao> campos,
  required Future<void> Function(Map<String, dynamic>) enviar,
  String confirmar = 'Salvar',
  String? descricao,
}) async =>
    await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      barrierDismissible: false,
      builder: (context) => _FormularioOperacao(
        titulo: titulo,
        campos: campos,
        enviar: enviar,
        confirmar: confirmar,
        descricao: descricao,
      ),
    ) ??
    false;

class _FormularioOperacao extends StatefulWidget {
  const _FormularioOperacao({
    required this.titulo,
    required this.campos,
    required this.enviar,
    required this.confirmar,
    this.descricao,
  });

  final String titulo, confirmar;
  final List<CampoOperacao> campos;
  final Future<void> Function(Map<String, dynamic>) enviar;
  final String? descricao;

  @override
  State<_FormularioOperacao> createState() => _FormularioOperacaoState();
}

class _FormularioOperacaoState extends State<_FormularioOperacao> {
  final form = GlobalKey<FormState>();
  late final valores = <String, dynamic>{
    for (final c in widget.campos) c.chave: c.inicial,
  };
  final codigo = TextEditingController();
  bool enviando = false;

  @override
  void dispose() {
    codigo.dispose();
    valores.remove('codigo');
    super.dispose();
  }

  String? erro;

  Future<void> salvar() async {
    if (enviando || !form.currentState!.validate()) return;
    form.currentState!.save();
    setState(() {
      enviando = true;
      erro = null;
    });
    try {
      await widget.enviar(valores);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => erro = mensagemOperacao(e));
    } finally {
      valores.remove('codigo');
      if (mounted) {
        codigo.clear();
        setState(() => enviando = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.titulo),
    content: SizedBox(
      width: 440,
      child: SingleChildScrollView(
        child: Form(
          key: form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.descricao case final texto?) ...[
                Text(texto),
                const SizedBox(height: 12),
              ],
              for (final campo in widget.campos)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: entrada(campo),
                ),
              if (erro case final mensagem?)
                Text(
                  mensagem,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: enviando ? null : () => Navigator.pop(context),
        child: const Text('Voltar'),
      ),
      FilledButton(
        onPressed: enviando ? null : salvar,
        child: Text(enviando ? 'Salvando…' : widget.confirmar),
      ),
    ],
  );

  Widget entrada(CampoOperacao campo) {
    if (campo.inicial is bool) {
      return CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(campo.rotulo),
        value: valores[campo.chave] == true,
        onChanged: enviando
            ? null
            : (v) => setState(() => valores[campo.chave] = v == true),
      );
    }
    final opcoes = campo.opcoes;
    if (opcoes != null) {
      return DropdownButtonFormField<String>(
        initialValue: campo.inicial as String?,
        isExpanded: true,
        decoration: InputDecoration(labelText: campo.rotulo),
        items: [
          for (final opcao in opcoes.entries)
            DropdownMenuItem(value: opcao.key, child: Text(opcao.value)),
        ],
        onChanged: enviando ? null : (v) => valores[campo.chave] = v,
        validator: campo.obrigatorio
            ? (v) => v == null ? 'Escolha uma opção.' : null
            : null,
        onSaved: (v) => valores[campo.chave] = v,
      );
    }
    return TextFormField(
      initialValue: campo.codigoSecreto ? null : campo.inicial?.toString(),
      controller: campo.codigoSecreto ? codigo : null,
      obscureText: campo.codigoSecreto,
      autocorrect: !campo.codigoSecreto,
      enableSuggestions: !campo.codigoSecreto,
      maxLength: campo.codigoSecreto ? 6 : null,
      decoration: InputDecoration(labelText: campo.rotulo),
      enabled: !enviando,
      minLines: campo.multilinha ? 2 : 1,
      maxLines: campo.multilinha ? 4 : 1,
      keyboardType: campo.numero || campo.codigoSecreto
          ? TextInputType.number
          : null,
      validator: (v) {
        final texto = v?.trim() ?? '';
        if (campo.obrigatorio && texto.isEmpty) return 'Preencha este campo.';
        if (campo.codigoSecreto && !RegExp(r'^\d{6}$').hasMatch(texto)) {
          return 'Informe os 6 dígitos.';
        }
        if (campo.numero && texto.isNotEmpty && int.tryParse(texto) == null) {
          return 'Informe um número inteiro.';
        }
        return null;
      },
      onSaved: (v) {
        final texto = v?.trim() ?? '';
        valores[campo.chave] = campo.numero ? int.tryParse(texto) : texto;
      },
    );
  }
}
