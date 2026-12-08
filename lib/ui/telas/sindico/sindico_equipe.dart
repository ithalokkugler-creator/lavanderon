import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../dominio.dart';
import '../../widgets/base.dart';
import '../equipe_widgets.dart';
import 'sindico_shell.dart';

/// Equipe do condomínio vista pelo síndico (`equipe.gerenciar`, item 1.4):
/// convidar, desligar e mudar permissões, sem dar o que ele não tem.
class EquipeSindicoTela extends ConsumerWidget {
  const EquipeSindicoTela({super.key});

  /// Na demonstração o síndico entra pelo botão (sem conta): vale o
  /// Roberto, com o pacote de síndico.
  static const _sindicoDemo = MembroEquipe(uid: 'u-roberto', nome: 'Roberto', papel: 'sindico', permissoes: Permissoes.sindico);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plataforma = ref.watch(plataformaRepositoryProvider);
    final sessao = ref.watch(sessaoProvider);
    return PaginaSindico(
      titulo: 'Equipe',
      subtitulo: 'Quem ajuda a cuidar da lavanderia: subsíndico, zelador, conselho.',
      filhos: [
        if (plataforma == null)
          const EstadoVazio(
            icone: Icons.group_rounded,
            titulo: 'Em breve',
            texto: 'Por enquanto, peça ao suporte da CicloCerto para incluir ou tirar alguém da equipe.',
          )
        else
          PainelEquipe(condoId: ref.watch(condoAbertoProvider), por: sessao.membro ?? _sindicoDemo),
      ],
    );
  }
}
