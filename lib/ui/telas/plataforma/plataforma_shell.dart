import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../dominio.dart';
import '../../tema/tema.dart';
import '../../widgets/base.dart';
import '../../widgets/logo.dart';
import '../../widgets/mensagens.dart';

class _Item {
  const _Item(this.rota, this.rotulo, this.icone);
  final String rota, rotulo;
  final IconData icone;
}

const _itens = [
  _Item('/plataforma/painel', 'Painel', Icons.space_dashboard_rounded),
  _Item('/plataforma/condominios', 'Condomínios', Icons.apartment_rounded),
  _Item('/plataforma/ferramentas', 'Ferramentas', Icons.auto_fix_high_rounded),
  _Item('/plataforma/modelos', 'Modelos', Icons.library_books_rounded),
  _Item('/plataforma/auditoria', 'Auditoria', Icons.history_rounded),
  _Item('/plataforma/config', 'Configurações', Icons.settings_rounded),
];

/// Moldura da Área da Plataforma (dono e suporte da CicloCerto).
class ShellPlataforma extends ConsumerWidget {
  const ShellPlataforma({super.key, required this.child, required this.local});
  final Widget child;
  final String local;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final largo = MediaQuery.sizeOf(context).width >= Medidas.breakDesktop;
    Widget menu({bool fechar = false}) => ColunaQueRola(rodape: _rodape(context, ref), child: _menu(context, ref, fechar));
    if (largo) {
      return Scaffold(
        body: Row(children: [
          Container(
            width: 256,
            decoration: const BoxDecoration(color: Colors.white, border: Border(right: BorderSide(color: Cores.borda))),
            child: SafeArea(child: menu()),
          ),
          Expanded(child: ComMensagens(child: child)),
        ]),
      );
    }
    return Scaffold(
      drawer: Drawer(backgroundColor: Colors.white, child: SafeArea(child: menu(fechar: true))),
      body: ComMensagens(child: child),
    );
  }

  bool _ativo(String rota) =>
      local.startsWith(rota) ||
      (rota == '/plataforma/condominios' && (local.startsWith('/plataforma/condominio/') || local == '/plataforma/novo'));

  Widget _menu(BuildContext context, WidgetRef ref, bool fechar) {
    final condos = ref.watch(condominiosPlataformaProvider).value ?? const [];
    final atencao = condos.where(precisaAtencao).length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Padding(padding: EdgeInsets.fromLTRB(22, 24, 22, 4), child: LogoCicloCerto(altura: 24)),
      const Padding(
        padding: EdgeInsets.fromLTRB(22, 0, 22, 18),
        child: Text('PLATAFORMA', style: TextStyle(fontSize: 11.5, letterSpacing: 1.3, fontWeight: FontWeight.w900, color: Cores.textoFraco)),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
        child: FilledButton.icon(
          onPressed: () {
            if (fechar) Navigator.pop(context);
            context.go('/plataforma/novo');
          },
          icon: const Icon(Icons.add_business_rounded),
          label: const Text('Novo condomínio'),
        ),
      ),
      for (final i in _itens)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
          child: Material(
            color: _ativo(i.rota) ? Cores.fundoDe(Cores.marca) : Colors.transparent,
            borderRadius: BorderRadius.circular(Medidas.raioPequeno),
            child: ListTile(
              dense: true,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Medidas.raioPequeno)),
              leading: Contador(i.rota.endsWith('painel') ? atencao : 0, child: Icon(i.icone, color: _ativo(i.rota) ? Cores.marca : Cores.textoSuave)),
              title: Text(i.rotulo, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: _ativo(i.rota) ? Cores.marca : Cores.texto)),
              onTap: () {
                if (fechar) Navigator.pop(context);
                context.go(i.rota);
              },
            ),
          ),
        ),
    ]);
  }

  Widget _rodape(BuildContext context, WidgetRef ref) {
    final sessao = ref.watch(sessaoProvider);
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.all(14),
        child: CartaoBase(
          cor: Cores.fundo,
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            const CircleAvatar(backgroundColor: Cores.marca, child: Icon(Icons.verified_user_rounded, color: Colors.white, size: 20)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(sessao.adminNome ?? 'CicloCerto', style: const TextStyle(fontWeight: FontWeight.w800)),
                Text(sessao.membro?.papel == 'suporte' ? 'Suporte' : 'Dono da plataforma', style: const TextStyle(color: Cores.textoSuave, fontSize: 12.5)),
              ]),
            ),
            IconButton(
              tooltip: 'Sair',
              icon: const Icon(Icons.logout_rounded, size: 20),
              onPressed: () async {
                final conta = ref.read(contaEquipeProvider);
                if (conta != null && sessao.membro != null) {
                  await conta.sair();
                  return;
                }
                ref.read(sessaoProvider.notifier).sair();
                if (context.mounted) context.go('/entrar');
              },
            ),
          ]),
        ),
      ),
    ]);
  }
}

/// Condomínio que pede um olhar da plataforma.
bool precisaAtencao(ResumoCondominio c) =>
    !c.carregando && (c.suspenso || c.semEquipe || c.ocorrenciasAbertas > 0);

/// Abre a área do síndico de [condoId] como plataforma (modo suporte).
/// Tudo o que for feito lá fica com o autor "plataforma".
Future<void> entrarModoSuporte(BuildContext context, WidgetRef ref, String condoId, String nome) async {
  final plataforma = ref.read(plataformaRepositoryProvider);
  if (plataforma == null) return;
  await plataforma.prepararMotor(condoId);
  await plataforma.registrar('suporte.entrar', 'Entrou em modo suporte em $nome', condoId: condoId);
  ref.read(condoAbertoProvider.notifier).abrir(condoId);
  if (context.mounted) context.go('/sindico/painel');
}

/// Copia [texto] e avisa.
Future<void> copiar(BuildContext context, String texto, String aviso) async {
  await Clipboard.setData(ClipboardData(text: texto));
  if (context.mounted) mostrarSucesso(context, aviso);
}

/// Link do condomínio com QR (para o cartaz da lavanderia).
class CartaoLinkQr extends StatelessWidget {
  const CartaoLinkQr({super.key, required this.titulo, required this.link, this.texto, this.tamanhoQr = 168});
  final String titulo;
  final String link;
  final String? texto;
  final double tamanhoQr;

  @override
  Widget build(BuildContext context) => CartaoBase(
        child: Wrap(spacing: 18, runSpacing: 14, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(Medidas.raioPequeno), border: Border.all(color: Cores.borda)),
            child: QrImageView(data: link, size: tamanhoQr, padding: EdgeInsets.zero),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(titulo, style: Theme.of(context).textTheme.titleMedium),
              if (texto != null) Text(texto!, style: const TextStyle(color: Cores.textoSuave, fontSize: 13)),
              const SizedBox(height: Medidas.espacoP),
              SelectableText(link, style: const TextStyle(fontWeight: FontWeight.w700, color: Cores.marca)),
              const SizedBox(height: Medidas.espacoP),
              OutlinedButton.icon(
                onPressed: () => copiar(context, link, 'Link copiado.'),
                icon: const Icon(Icons.copy_rounded, size: 18),
                label: const Text('Copiar link'),
              ),
            ]),
          ),
        ]),
      );
}

/// Selo da situação do condomínio.
class SeloSituacao extends StatelessWidget {
  const SeloSituacao(this.c, {super.key});
  final ResumoCondominio c;
  @override
  Widget build(BuildContext context) => c.suspenso
      ? const Selo(cor: Cores.problema, texto: 'Suspenso', icone: Icons.pause_circle_rounded)
      : const Selo(cor: Cores.livre, texto: 'Ativo', icone: Icons.check_circle_rounded);
}
