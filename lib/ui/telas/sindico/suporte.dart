import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/navegador.dart';
import '../../dominio.dart';
import '../../tema/tema.dart';
import '../../widgets/base.dart';
import '../plataforma/plataforma_shell.dart' show copiar;

/// "(11) 90000-0000" → "https://wa.me/5511900000000". `null` se não parece um
/// telefone.
String? linkWhatsApp(String numero) {
  var d = numero.replaceAll(RegExp(r'\D'), '');
  if (d.length == 10 || d.length == 11) d = '55$d';
  return d.length < 12 ? null : 'https://wa.me/$d';
}

/// Contatos do suporte da CicloCerto, publicados pela plataforma em
/// `plataforma/geral`. Sem nenhum contato cadastrado, não aparece.
class BotaoSuporte extends ConsumerWidget {
  const BotaoSuporte({super.key, this.contorno = false});
  final bool contorno;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final g = ref.watch(geralPlataformaProvider).value;
    if (g == null || (g.whatsappSuporte.isEmpty && g.emailSuporte.isEmpty)) return const SizedBox.shrink();
    void abrir() => abrirFolha<void>(context, (_) => _FolhaSuporte(g));
    const icone = Icon(Icons.support_agent_rounded, size: 20);
    const texto = Text('Falar com o suporte', maxLines: 1, overflow: TextOverflow.ellipsis);
    return contorno
        ? OutlinedButton.icon(onPressed: abrir, icon: icone, label: texto)
        : TextButton.icon(onPressed: abrir, icon: icone, label: texto);
  }
}

class _FolhaSuporte extends StatelessWidget {
  const _FolhaSuporte(this.g);
  final ConfigPlataforma g;

  @override
  Widget build(BuildContext context) {
    final zap = g.whatsappSuporte.isEmpty ? null : linkWhatsApp(g.whatsappSuporte);
    return SafeArea(
      child: Padding(
        padding: Medidas.folha,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Suporte da CicloCerto', style: Theme.of(context).textTheme.titleLarge),
          const Text('Para dúvidas, regras travadas e assinatura do condomínio.', style: TextStyle(color: Cores.textoSuave)),
          const SizedBox(height: Medidas.espacoM),
          if (g.whatsappSuporte.isNotEmpty)
            _Contato(
              icone: Icons.chat_rounded,
              titulo: 'WhatsApp',
              valor: g.whatsappSuporte,
              onAbrir: zap == null ? null : () => abrirLink(zap),
            ),
          if (g.emailSuporte.isNotEmpty)
            _Contato(
              icone: Icons.mail_rounded,
              titulo: 'E-mail',
              valor: g.emailSuporte,
              onAbrir: () => abrirLink(Uri(scheme: 'mailto', path: g.emailSuporte).toString()),
            ),
        ]),
      ),
    );
  }
}

class _Contato extends StatelessWidget {
  const _Contato({required this.icone, required this.titulo, required this.valor, this.onAbrir});
  final IconData icone;
  final String titulo, valor;
  final VoidCallback? onAbrir;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: Medidas.entreCartoes),
        child: CartaoBase(
          raio: Medidas.raioMedio,
          padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
          child: Row(children: [
            Icon(icone, color: Cores.marca),
            const SizedBox(width: Medidas.espacoM),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(titulo, style: const TextStyle(color: Cores.textoSuave, fontSize: 13)),
                SelectableText(valor, style: const TextStyle(fontWeight: FontWeight.w800)),
              ]),
            ),
            IconButton(
              tooltip: 'Copiar',
              icon: const Icon(Icons.copy_rounded, size: 20),
              onPressed: () async {
                final nav = Navigator.of(context);
                await copiar(context, valor, '$titulo do suporte copiado.');
                // O aviso fica no rodapé, atrás desta folha.
                if (context.mounted) nav.pop();
              },
            ),
            if (onAbrir != null) IconButton(tooltip: 'Abrir', icon: const Icon(Icons.open_in_new_rounded, size: 20), onPressed: onAbrir),
          ]),
        ),
      );
}
