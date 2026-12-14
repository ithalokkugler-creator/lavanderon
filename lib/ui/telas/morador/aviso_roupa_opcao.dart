import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/aviso_roupa.dart';
import '../../../core/navegador.dart';
import '../../tema/tema.dart';
import '../../widgets/base.dart';

/// Em Mais: liga e desliga o aviso de roupa pronta neste aparelho.
class OpcaoAvisoRoupa extends ConsumerStatefulWidget {
  const OpcaoAvisoRoupa({super.key});
  @override
  ConsumerState<OpcaoAvisoRoupa> createState() => _OpcaoAvisoRoupaState();
}

class _OpcaoAvisoRoupaState extends ConsumerState<OpcaoAvisoRoupa> {
  Future<void> _mudar(bool ligar) async {
    final pref = ref.read(avisoRoupaProvider.notifier);
    pref.definir(ligar);
    if (!ligar) return;
    // O toque no interruptor é o que autoriza o som e o pedido de permissão.
    prepararSom();
    final p = await pedirPermissaoNotificacao();
    if (!mounted) return;
    setState(() {});
    tocarSom();
    if (p == PermissaoNotificacao.permitida) {
      await notificar('Avisos ligados', 'É assim que vamos avisar quando sua roupa ficar pronta.', id: 'exemplo');
    }
    if (mounted) mostrarSucesso(context, p == PermissaoNotificacao.permitida ? 'Avisos ligados neste aparelho.' : 'Ligado com som e título da aba.');
  }

  @override
  Widget build(BuildContext context) {
    final ligado = ref.watch(avisoRoupaProvider);
    final nota = !ligado
        ? null
        : switch (lerPermissaoNotificacao()) {
            PermissaoNotificacao.permitida => null,
            PermissaoNotificacao.semSuporte => 'Este navegador não mostra notificações: você ouve o som e vê o aviso no título da aba. No iPhone, adicione o CicloCerto à tela de início para receber notificações.',
            PermissaoNotificacao.negada => 'As notificações estão bloqueadas neste navegador: você ouve o som e vê o aviso no título da aba. Para liberar, toque no cadeado ao lado do endereço e permita as notificações.',
            PermissaoNotificacao.perguntar => 'Falta permitir as notificações. Desligue e ligue de novo para o navegador perguntar.',
          };
    return CartaoBase(
      padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
      child: SwitchListTile(
        value: ligado,
        onChanged: _mudar,
        secondary: Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(color: Cores.fundoDe(Cores.pronta), borderRadius: BorderRadius.circular(Medidas.raioMedio)),
          child: const Icon(Icons.notifications_active_rounded, color: Cores.pronta),
        ),
        title: const Text('Avisar quando minha roupa ficar pronta', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5)),
        subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Som e notificação para as máquinas que você reservou. Vale com o CicloCerto aberto, mesmo em outra aba. Com ele fechado, use "Adicionar à agenda" na reserva.', style: TextStyle(color: Cores.textoSuave, fontSize: 13)),
          if (nota != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(nota, style: const TextStyle(color: Cores.reservada, fontSize: 13, fontWeight: FontWeight.w700)),
            ),
        ]),
      ),
    );
  }
}
