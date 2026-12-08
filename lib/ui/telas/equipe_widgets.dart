import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../dominio.dart';
import '../tema/tema.dart';
import '../util/fmt.dart';
import '../widgets/base.dart';
import 'plataforma/plataforma_shell.dart' show copiar;

/// Equipe de um condomínio (membros e convites). Usada na ficha da
/// plataforma ([por] `null`: pode tudo) e na tela Equipe do síndico ([por]
/// = quem está logado: não dá o que não tem).
class PainelEquipe extends ConsumerWidget {
  const PainelEquipe({super.key, required this.condoId, this.por});
  final String condoId;
  final MembroEquipe? por;

  Set<String> get _concede => por == null || por!.plataforma ? Permissoes.todas : por!.permissoes;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final membros = ref.watch(membrosProvider(condoId)).value ?? const <MembroCondominio>[];
    final convites = ref.watch(convitesProvider(condoId)).value ?? const <Convite>[];
    final agora = DateTime.now();
    final plataforma = ref.read(plataformaRepositoryProvider)!;
    final demonstracao = ref.watch(contaEquipeProvider) == null;

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      CartaoBase(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text('Equipe', style: Theme.of(context).textTheme.titleMedium)),
            FilledButton.icon(
              onPressed: () => _convidar(context, ref),
              icon: const Icon(Icons.person_add_alt_1_rounded),
              label: const Text('Convidar'),
            ),
          ]),
          const SizedBox(height: 8),
          if (membros.isEmpty)
            const EstadoVazio(icone: Icons.group_off_rounded, titulo: 'Ninguém na equipe ainda', texto: 'Convide o síndico: ele cria a senha pelo link.')
          else
            for (final m in membros)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(
                  backgroundColor: m.ativo ? Cores.fundoDe(Cores.marca) : Cores.fundo,
                  child: Text(m.nome.isEmpty ? '?' : m.nome[0], style: TextStyle(fontWeight: FontWeight.w900, color: m.ativo ? Cores.marca : Cores.textoFraco)),
                ),
                title: Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text(m.nome, style: TextStyle(fontWeight: FontWeight.w800, color: m.ativo ? Cores.texto : Cores.textoFraco)),
                  Selo(cor: m.ativo ? Cores.marca : Cores.indisponivel, texto: m.ativo ? m.papelLegivel : 'Desligado'),
                ]),
                subtitle: Text('${m.email} · ${m.permissoes.length} permissões'),
                trailing: por?.uid == m.uid
                    ? const Text('Você', style: TextStyle(color: Cores.textoSuave, fontWeight: FontWeight.w700))
                    : PopupMenuButton<String>(
                        tooltip: 'Opções',
                        onSelected: (v) async {
                          try {
                            if (v == 'permissoes') {
                              final novas = await escolherPermissoes(context, titulo: 'Permissões de ${m.nome}', iniciais: m.permissoes, podeDar: _concede);
                              if (novas != null) await plataforma.atualizarMembro(condoId, m.uid, permissoes: novas, por: por);
                            } else if (v == 'desligar') {
                              final ok = await confirmar(context, titulo: 'Desligar ${m.nome}?', texto: 'A pessoa perde o acesso à área do síndico na hora. Dá para religar depois.', sim: 'Desligar', perigo: true);
                              if (ok) await plataforma.atualizarMembro(condoId, m.uid, ativo: false, por: por);
                            } else if (v == 'religar') {
                              await plataforma.atualizarMembro(condoId, m.uid, ativo: true, por: por);
                            }
                            if (context.mounted) mostrarSucesso(context, 'Equipe atualizada.');
                          } catch (e) {
                            if (context.mounted) mostrarErro(context, e);
                          }
                        },
                        itemBuilder: (_) => [
                          const PopupMenuItem(value: 'permissoes', child: Text('Mudar permissões')),
                          if (m.ativo) const PopupMenuItem(value: 'desligar', child: Text('Desligar da equipe')) else const PopupMenuItem(value: 'religar', child: Text('Religar')),
                        ],
                      ),
              ),
        ]),
      ),
      if (convites.isNotEmpty) ...[
        const SizedBox(height: 14),
        CartaoBase(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Convites', style: Theme.of(context).textTheme.titleMedium),
            const Text('Valem 7 dias e uma vez só. Mande o link pelo WhatsApp ou e-mail.', style: TextStyle(color: Cores.textoSuave, fontSize: 13)),
            const SizedBox(height: 6),
            for (final v in convites)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(v.pendente(agora) ? Icons.mark_email_unread_rounded : Icons.mark_email_read_rounded, color: v.pendente(agora) ? Cores.reservada : Cores.textoFraco),
                title: Text('${v.nome} · ${rotuloPapel(v.papel)}', style: const TextStyle(fontWeight: FontWeight.w800)),
                subtitle: Text('${v.email} · ${v.situacao(agora)}${v.pendente(agora) ? ' até ${Fmt.dataCurta(v.expiraEm)}' : ''} · por ${v.criadoPor}'),
                trailing: v.pendente(agora)
                    ? Wrap(spacing: 2, children: [
                        IconButton(
                          tooltip: 'Copiar link do convite',
                          icon: const Icon(Icons.copy_rounded),
                          onPressed: () {
                            final cfg = ref.read(configPlataformaProvider).value ?? const ConfigPlataforma();
                            copiar(context, cfg.linkConvite(condoId, v.token), 'Link do convite copiado.');
                          },
                        ),
                        if (demonstracao)
                          IconButton(
                            tooltip: 'Abrir o convite (demonstração)',
                            icon: const Icon(Icons.open_in_new_rounded),
                            onPressed: () => abrirConviteDemo(context, ref, condoId, v.token),
                          ),
                        IconButton(
                          tooltip: 'Cancelar convite',
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () async {
                            try {
                              await plataforma.cancelarConvite(condoId, v.token, por: por);
                            } catch (e) {
                              if (context.mounted) mostrarErro(context, e);
                            }
                          },
                        ),
                      ])
                    : null,
              ),
          ]),
        ),
      ],
    ]);
  }

  Future<void> _convidar(BuildContext context, WidgetRef ref) async {
    final nome = TextEditingController(), email = TextEditingController();
    var papel = por == null || por!.plataforma ? 'sindico' : 'zelador';
    var permissoes = Permissoes.pacote(papel).intersection(_concede);
    final convite = await showDialog<NovoConvite>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('Convidar para a equipe'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                TextField(controller: nome, decoration: const InputDecoration(labelText: 'Nome')),
                const SizedBox(height: 10),
                TextField(controller: email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'E-mail')),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: papel,
                  decoration: const InputDecoration(labelText: 'Papel'),
                  items: [for (final p in papeisEquipe) DropdownMenuItem(value: p, child: Text(rotuloPapel(p)))],
                  onChanged: (v) => set(() {
                    papel = v ?? papel;
                    permissoes = Permissoes.pacote(papel).intersection(_concede);
                  }),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () async {
                    final novas = await escolherPermissoes(c, titulo: 'Permissões', iniciais: permissoes, podeDar: _concede);
                    if (novas != null) set(() => permissoes = novas);
                  },
                  icon: const Icon(Icons.tune_rounded, size: 18),
                  label: Text('${permissoes.length} permissões (mudar)'),
                ),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
            FilledButton(
              onPressed: () => Navigator.pop(c, NovoConvite(email: email.text, nome: nome.text, papel: papel, escolhidas: permissoes)),
              child: const Text('Criar convite'),
            ),
          ],
        ),
      ),
    );
    if (convite == null || !context.mounted) return;
    try {
      final link = await ref.read(plataformaRepositoryProvider)!.convidar(condoId, convite, por: por);
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Convite criado'),
          content: SizedBox(
            width: 440,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Mande este link para ${convite.nome}. Vale por 7 dias.'),
              const SizedBox(height: 10),
              SelectableText(link, style: const TextStyle(fontWeight: FontWeight.w700, color: Cores.marca)),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Fechar')),
            FilledButton.icon(onPressed: () => copiar(c, link, 'Link copiado.'), icon: const Icon(Icons.copy_rounded), label: const Text('Copiar link')),
          ],
        ),
      );
    } catch (e) {
      if (context.mounted) mostrarErro(context, e);
    }
  }
}

/// Lista de permissões com caixas; só as de [podeDar] ficam liberadas.
Future<Set<String>?> escolherPermissoes(BuildContext context,
    {required String titulo, required Set<String> iniciais, required Set<String> podeDar}) {
  var sel = Set.of(iniciais);
  return showDialog<Set<String>>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: Text(titulo),
        content: SizedBox(
          width: 420,
          child: ListView(shrinkWrap: true, children: [
            Wrap(spacing: 6, children: [
              for (final p in papeisEquipe)
                ActionChip(
                  label: Text('Pacote ${rotuloPapel(p)}'),
                  onPressed: () => set(() => sel = Permissoes.pacote(p).intersection(podeDar)),
                ),
            ]),
            const SizedBox(height: 6),
            for (final p in Permissoes.todas)
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                value: sel.contains(p),
                title: Text(rotuloPermissao(p)),
                subtitle: podeDar.contains(p) ? null : const Text('Você não tem esta permissão'),
                onChanged: podeDar.contains(p) ? (v) => set(() => v == true ? sel.add(p) : sel.remove(p)) : null,
              ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(c, sel), child: const Text('Salvar')),
        ],
      ),
    ),
  );
}

/// Na demonstração, abre o link do convite como se fosse a pessoa
/// convidada (troca para o condomínio do convite).
void abrirConviteDemo(BuildContext context, WidgetRef ref, String condoId, String token) {
  ref.read(sessaoProvider.notifier).sair();
  ref.read(condoAbertoProvider.notifier).abrir(condoId);
  context.go('/convite/$token');
}
