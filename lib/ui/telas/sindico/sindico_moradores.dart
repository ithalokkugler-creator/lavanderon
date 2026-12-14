import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/texto.dart' show normalizarTexto, qtd;
import '../../dominio.dart';
import '../../tema/tema.dart';
import '../../util/fmt.dart';
import '../../widgets/base.dart';
import 'sindico_shell.dart';

/// Cadastro de moradores (item 0.7): pedidos de acesso, lista por
/// apartamento, cadastrar, renomear, remover e colar a planilha.
class MoradoresSindicoTela extends ConsumerStatefulWidget {
  const MoradoresSindicoTela({super.key});
  @override
  ConsumerState<MoradoresSindicoTela> createState() => _MoradoresState();
}

class _MoradoresState extends ConsumerState<MoradoresSindicoTela> {
  final _busca = TextEditingController();

  @override
  void dispose() {
    _busca.dispose();
    super.dispose();
  }

  Future<void> _acao(Future<void> Function() f, String ok) async {
    try {
      await f();
      if (mounted) mostrarSucesso(context, ok);
    } catch (e) {
      if (mounted) mostrarErro(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final agora = ref.horaDaTela();
    final aptos = (ref.watch(apartamentosProvider).value ?? const <Apartamento>[]).where((a) => a.existe).toList();
    final moradores = ref.watch(moradoresProvider).value ?? const <Morador>[];
    final pedidos = ref.watch(pedidosAcessoProvider).value ?? const <PedidoAcesso>[];
    final repo = ref.read(lavanderonRepositoryProvider);
    final rotulo = {for (final a in aptos) a.id: a.rotulo};
    final porApto = groupBy(moradores, (Morador m) => m.aptoId);

    final filtro = normalizarTexto(_busca.text);
    final visiveis = aptos.where((a) {
      if (filtro.isEmpty) return true;
      if (normalizarTexto(a.rotulo).contains(filtro)) return true;
      return (porApto[a.id] ?? const []).any((m) => normalizarTexto(m.nome).contains(filtro));
    }).toList();
    final semNinguem = aptos.where((a) => (porApto[a.id] ?? const []).isEmpty).length;

    return PaginaSindico(
      titulo: 'Moradores',
      sobDemanda: true,
      subtitulo: '${qtd(moradores.length, 'morador', 'moradores')} · ${aptos.length - semNinguem} de ${qtd(aptos.length, 'apartamento')} com cadastro',
      acoes: [
        OutlinedButton.icon(onPressed: () => _importar(context), icon: const Icon(Icons.upload_file_rounded), label: const Text('Colar planilha')),
        FilledButton.icon(onPressed: () => _cadastrar(context), icon: const Icon(Icons.person_add_alt_1_rounded), label: const Text('Cadastrar morador')),
      ],
      filhos: [
        TituloSecao('Pedidos de acesso${pedidos.isEmpty ? '' : ' (${pedidos.length})'}'),
        if (pedidos.isEmpty)
          const CartaoBase(child: Text('Nenhum pedido aguardando. Quem não tem cadastro pede acesso na tela de entrada.', style: TextStyle(color: Cores.textoSuave)))
        else
          for (final p in pedidos)
            Padding(
              padding: const EdgeInsets.only(bottom: Medidas.entreCartoes),
              child: CartaoBase(
                child: Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 220, maxWidth: 460),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        TextoPartes('${p.nome} · Ap ${rotulo[p.aptoId] ?? p.aptoId}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5)),
                        TextoPartes('Pediu ${Fmt.relativo(p.em, agora)}${p.obs != null ? ' · "${p.obs}"' : ''}', style: const TextStyle(color: Cores.textoSuave)),
                        if ((porApto[p.aptoId] ?? const []).isNotEmpty)
                          Text('Já cadastrados no apartamento: ${porApto[p.aptoId]!.map((m) => m.nome).join(', ')}', style: const TextStyle(color: Cores.textoSuave, fontSize: 12.5)),
                      ]),
                    ),
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      TextButton(
                        style: TextButton.styleFrom(foregroundColor: Cores.problema),
                        onPressed: () async {
                          final ok = await confirmar(context, titulo: 'Recusar o pedido?', texto: '${p.nome} (Ap ${rotulo[p.aptoId] ?? p.aptoId}) não terá acesso. A pessoa pode pedir de novo.', sim: 'Recusar', perigo: true);
                          if (ok) await _acao(() => repo.recusarPedido(p.id), 'Pedido recusado.');
                        },
                        child: const Text('Recusar'),
                      ),
                      const SizedBox(width: 6),
                      FilledButton.icon(
                        onPressed: () => _acao(() => repo.aprovarPedido(p.id), '${p.nome} cadastrado.'),
                        icon: const Icon(Icons.check_rounded),
                        label: const Text('Aprovar'),
                      ),
                    ]),
                  ],
                ),
              ),
            ),
        const SizedBox(height: Medidas.espacoM),
        const TituloSecao('Por apartamento'),
        TextField(
          controller: _busca,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Buscar apartamento ou nome'),
        ),
        const SizedBox(height: Medidas.espacoM),
        if (visiveis.isEmpty)
          const EstadoVazio(icone: Icons.search_off_rounded, titulo: 'Nada encontrado')
        else
          // Em blocos, para montar só os que estão na tela.
          for (final bloco in visiveis.slices(12))
          Padding(
            padding: const EdgeInsets.only(bottom: Medidas.espacoP),
            child: CartaoBase(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(children: [
              for (final a in bloco)
                _LinhaApto(
                  apto: a,
                  moradores: porApto[a.id] ?? const [],
                  onAdicionar: () => _cadastrar(context, apto: a.rotulo),
                  onEditar: (m) => _renomear(context, m),
                  onRemover: (m) async {
                    final ok = await confirmar(context, titulo: 'Remover ${m.nome}?', texto: 'O cadastro de ${m.nome} no Ap ${a.rotulo} é apagado e a pessoa deixa de entrar. As reservas do apartamento continuam.', sim: 'Remover', perigo: true);
                    if (ok) await _acao(() => repo.removerMorador(m.id), '${m.nome} removido.');
                  },
                ),
            ])),
          ),
      ],
    );
  }

  Future<void> _cadastrar(BuildContext context, {String? apto}) async {
    final a = TextEditingController(text: apto ?? '');
    final n = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        scrollable: true,
        title: const Text('Cadastrar morador'),
        content: SizedBox(
          width: 380,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('A pessoa entra com o apartamento e este primeiro nome.', style: TextStyle(color: Cores.textoSuave)),
            const SizedBox(height: Medidas.espacoM),
            TextField(controller: a, autofocus: apto == null, maxLength: 20, decoration: const InputDecoration(labelText: 'Apartamento', counterText: '')),
            const SizedBox(height: 10),
            TextField(controller: n, autofocus: apto != null, maxLength: 40, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Primeiro nome', counterText: '')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
          BotaoAcao(
            rotulo: 'Cadastrar',
            expandir: false,
            onPressed: () async {
              final m = await ref.read(lavanderonRepositoryProvider).cadastrarMorador(a.text, n.text);
              if (c.mounted) Navigator.pop(c);
              if (context.mounted) mostrarSucesso(context, '${m.nome} cadastrado.');
              return true;
            },
          ),
        ],
      ),
    );
  }

  Future<void> _renomear(BuildContext context, Morador m) async {
    final n = TextEditingController(text: m.nome);
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Corrigir o nome'),
        content: SizedBox(
          width: 360,
          child: TextField(controller: n, autofocus: true, maxLength: 40, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Primeiro nome', counterText: '')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
          BotaoAcao(
            rotulo: 'Salvar',
            expandir: false,
            onPressed: () async {
              await ref.read(lavanderonRepositoryProvider).editarMorador(m.id, n.text);
              if (c.mounted) Navigator.pop(c);
              return true;
            },
            sucesso: 'Nome atualizado.',
          ),
        ],
      ),
    );
  }

  Future<void> _importar(BuildContext context) async {
    final t = TextEditingController();
    ResultadoImportacao? res;
    await showDialog<void>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          scrollable: true,
          title: const Text('Colar planilha de moradores'),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Text('Uma pessoa por linha: apartamento e primeiro nome, separados por ponto e vírgula. Colunas copiadas do Excel ou do Google Planilhas também funcionam.', style: TextStyle(color: Cores.textoSuave)),
                const SizedBox(height: Medidas.espacoM),
                TextField(
                  controller: t,
                  minLines: 6,
                  maxLines: 12,
                  decoration: const InputDecoration(hintText: '302;Maria\n302;João\n410;Carlos', alignLabelWithHint: true),
                ),
                if (res != null) ...[
                  const SizedBox(height: Medidas.espacoM),
                  Text('${qtd(res!.adicionados, 'morador cadastrado', 'moradores cadastrados')}.', style: const TextStyle(fontWeight: FontWeight.w800, color: Cores.livre)),
                  if (res!.ignorados.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text('${qtd(res!.ignorados.length, 'linha não entrou', 'linhas não entraram')}:', style: const TextStyle(fontWeight: FontWeight.w800, color: Cores.problema)),
                    for (final l in res!.ignorados.take(30)) Text('• $l', style: const TextStyle(fontSize: 12.5)),
                    if (res!.ignorados.length > 30) Text('… e mais ${res!.ignorados.length - 30}.', style: const TextStyle(fontSize: 12.5)),
                  ],
                ],
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: Text(res == null ? 'Cancelar' : 'Fechar')),
            if (res == null)
              BotaoAcao(
                rotulo: 'Cadastrar todos',
                expandir: false,
                onPressed: () async {
                  final r = await ref.read(lavanderonRepositoryProvider).importarMoradores(t.text);
                  if (c.mounted) set(() => res = r);
                  return true;
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _LinhaApto extends StatelessWidget {
  const _LinhaApto({required this.apto, required this.moradores, required this.onAdicionar, required this.onEditar, required this.onRemover});
  final Apartamento apto;
  final List<Morador> moradores;
  final VoidCallback onAdicionar;
  final void Function(Morador) onEditar;
  final void Function(Morador) onRemover;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
        child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          SizedBox(
            width: 82,
            child: Text('Ap ${apto.rotulo}', style: TextStyle(fontWeight: FontWeight.w900, color: apto.ativo ? Cores.texto : Cores.problema)),
          ),
          Expanded(
            child: GrupoChips(children: [
              if (moradores.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text('ninguém cadastrado', style: TextStyle(color: Cores.textoFraco, fontWeight: FontWeight.w600)),
                ),
              for (final m in moradores)
                InputChip(
                  label: Text(m.nome),
                  onPressed: () => onEditar(m),
                  onDeleted: () => onRemover(m),
                  deleteButtonTooltipMessage: 'Remover',
                ),
            ]),
          ),
          IconButton(tooltip: 'Cadastrar no Ap ${apto.rotulo}', onPressed: onAdicionar, icon: const Icon(Icons.person_add_alt_rounded, color: Cores.marca)),
        ]),
      );
}
