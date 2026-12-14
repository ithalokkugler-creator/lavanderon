import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/navegador.dart';
import '../../dominio.dart';
import '../../tema/tema.dart';
import '../../widgets/base.dart';
import '../plataforma/plataforma_shell.dart' show CartaoLinkQr;
import 'folha_qr.dart';
import 'sindico_shell.dart';

/// Link que abre o condomínio em qualquer aparelho, até num que nunca entrou:
/// na nuvem leva o código e a chave de acesso. `null` = a chave ainda não
/// chegou. Na demonstração é o endereço desta página.
final linkCondominioProvider = Provider<String?>((ref) {
  if (ref.watch(contaEquipeProvider) == null) {
    final s = Uri.base.removeFragment().toString();
    return s.endsWith('#') ? s.substring(0, s.length - 1) : s;
  }
  final id = ref.watch(condoAbertoProvider);
  final chave = ref.watch(chaveAcessoProvider(id)).value;
  if (chave == null || chave.isEmpty) return null;
  return (ref.watch(geralPlataformaProvider).value ?? const ConfigPlataforma()).linkCondominio(id, chave);
});

/// O mesmo link, já na tela de uma máquina.
String linkDaMaquina(String linkCondominio, String maquinaId) => '$linkCondominio#/m/maquina/$maquinaId';

/// Folha de QR para imprimir: um por máquina e o geral do condomínio.
class QrSindicoTela extends ConsumerWidget {
  const QrSindicoTela({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final link = ref.watch(linkCondominioProvider);
    final nome = ref.watch(condominioProvider).value?.nome ?? '';
    final maquinas = (ref.watch(maquinasProvider).value ?? const <Maquina>[]).where((m) => m.status != StatusMaquina.desativada).toList();
    final demonstracao = ref.watch(contaEquipeProvider) == null;
    return PaginaSindico(
      titulo: 'QR para imprimir',
      subtitulo: 'Um para a porta da lavanderia e um para cada máquina',
      acoes: [
        TextButton.icon(onPressed: () => context.go('/sindico/maquinas'), icon: const Icon(Icons.arrow_back_rounded), label: const Text('Máquinas')),
        FilledButton.icon(
          onPressed: link == null || maquinas.isEmpty
              ? null
              : () => imprimirHtml(folhaQrHtml(
                    condominio: nome,
                    linkGeral: link,
                    maquinas: [for (final m in maquinas) (nome: m.nome, link: linkDaMaquina(link, m.id))],
                  )),
          icon: const Icon(Icons.print_rounded),
          label: const Text('Imprimir'),
        ),
      ],
      filhos: [
        if (link == null)
          const EstadoVazio(icone: Icons.qr_code_2_rounded, titulo: 'Preparando os códigos…', texto: 'Se demorar, confira a internet deste aparelho.')
        else ...[
          if (demonstracao) ...[
            const FaixaAlerta(cor: Cores.marca, icone: Icons.info_outline_rounded, titulo: 'Na demonstração, os códigos abrem esta página.'),
            const SizedBox(height: Medidas.espacoM),
          ],
          CartaoLinkQr(
            titulo: 'Porta da lavanderia',
            texto: 'Abre a lavanderia em qualquer celular, até num que nunca entrou. Ao trocar a chave de acesso, imprima de novo.',
            link: link,
          ),
          const SizedBox(height: Medidas.espaco),
          const TituloSecao('Máquinas', subtitulo: 'Cole cada um na máquina certa: ele abre direto nela'),
          LinhaResponsiva(
            minLargura: 200,
            filhos: [
              for (final m in maquinas)
                CartaoBase(
                  padding: const EdgeInsets.all(14),
                  child: Column(children: [
                    Text(m.nome, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                    const SizedBox(height: Medidas.espacoP),
                    AspectRatio(
                      aspectRatio: 1,
                      child: QrImageView(data: linkDaMaquina(link, m.id), padding: EdgeInsets.zero, errorCorrectionLevel: QrErrorCorrectLevel.M),
                    ),
                  ]),
                ),
            ],
          ),
        ],
      ],
    );
  }
}
