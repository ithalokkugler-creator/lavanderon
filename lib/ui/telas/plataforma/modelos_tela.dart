import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/texto.dart' show normalizarTexto;
import '../../dominio.dart';
import '../../tema/tema.dart';
import '../../widgets/base.dart';
import '../../widgets/formulario.dart';
import '../sindico/sindico_shell.dart';
import 'ficha_condominio.dart' show descreverFaixa, editarFaixa, pedirInteiro;

/// Modelos de regras usados no "Novo condomínio".
class ModelosTela extends ConsumerWidget {
  const ModelosTela({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final modelos = ref.watch(modelosProvider).value ?? const <ModeloRegras>[];
    final plataforma = ref.read(plataformaRepositoryProvider)!;

    Future<void> salvar(ModeloRegras m) async {
      try {
        await plataforma.salvarModelo(m);
        if (context.mounted) mostrarSucesso(context, 'Modelo salvo.');
      } catch (e) {
        if (context.mounted) mostrarErro(context, e);
      }
    }

    Future<void> novo() async {
      final nome = TextEditingController(), descricao = TextEditingController();
      final ok = await abrirFormulario<bool>(
        context,
        titulo: 'Novo modelo',
        salvar: 'Criar',
        largura: 380,
        campos: (_, _) => [
          TextField(controller: nome, autofocus: true, decoration: const InputDecoration(labelText: 'Nome')),
          const SizedBox(height: 10),
          TextField(controller: descricao, decoration: const InputDecoration(labelText: 'Para que serve')),
        ],
        aoSalvar: () async {
          if (nome.text.trim().isEmpty) throw const AppErro('NOME', 'Dê um nome ao modelo.');
          if (modelos.any((m) => normalizarTexto(m.nome) == normalizarTexto(nome.text))) throw const AppErro('NOME', 'Já existe um modelo com esse nome.');
          await plataforma.salvarModelo(ModeloRegras(id: '', nome: nome.text.trim(), descricao: descricao.text.trim()));
          return true;
        },
      );
      if (ok == true && context.mounted) mostrarSucesso(context, 'Modelo criado.');
    }

    return PaginaSindico(
      titulo: 'Modelos',
      subtitulo: 'Regras e faixas prontas para criar condomínios.',
      acoes: [FilledButton.icon(onPressed: novo, icon: const Icon(Icons.add_rounded), label: const Text('Novo modelo'))],
      filhos: [
        for (final m in modelos)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: CartaoBase(
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                shape: const Border(),
                title: Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text(m.nome, style: Theme.of(context).textTheme.titleMedium),
                  if (m.padrao) const Selo(cor: Cores.marca, texto: 'Sugerido'),
                ]),
                subtitle: m.descricao.isEmpty ? null : Text(m.descricao),
                trailing: m.padrao
                    ? null
                    : IconButton(
                        tooltip: 'Apagar modelo',
                        icon: const Icon(Icons.delete_outline_rounded),
                        onPressed: () async {
                          final ok = await confirmar(context, titulo: 'Apagar "${m.nome}"?', texto: 'Condomínios já criados não mudam.', sim: 'Apagar', perigo: true);
                          if (!ok) return;
                          try {
                            await plataforma.apagarModelo(m.id);
                            if (context.mounted) mostrarSucesso(context, 'Modelo apagado.');
                          } catch (e) {
                            if (context.mounted) mostrarErro(context, e);
                          }
                        },
                      ),
                children: [
                  for (final campo in camposRegras)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                        SizedBox(width: 250, child: Text(campo.rotulo, style: const TextStyle(fontWeight: FontWeight.w700))),
                        TextButton(
                          onPressed: () async {
                            final v = await pedirInteiro(context, titulo: campo.rotulo, inicial: campo.ler(m.config), min: campo.min, max: campo.max);
                            if (v != null) {
                              await salvar(ModeloRegras(id: m.id, nome: m.nome, descricao: m.descricao, config: campo.escrever(m.config, v), travas: m.travas, padrao: m.padrao));
                            }
                          },
                          child: Text(campo.formatar(campo.ler(m.config))),
                        ),
                        TextButton.icon(
                          icon: Icon(m.travas.de(campo.chave)?.travada ?? false ? Icons.lock_rounded : Icons.lock_open_rounded, size: 16),
                          onPressed: () async {
                            final r = await editarFaixa(context, campo, m.travas.de(campo.chave));
                            if (r != null) {
                              await salvar(ModeloRegras(id: m.id, nome: m.nome, descricao: m.descricao, config: m.config, travas: m.travas.com(campo.chave, r.$1), padrao: m.padrao));
                            }
                          },
                          label: Text('Síndico: ${descreverFaixa(campo, m.travas.de(campo.chave))}'),
                        ),
                      ]),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
