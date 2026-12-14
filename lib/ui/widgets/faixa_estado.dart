import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/armazenamento.dart';
import '../dominio.dart';
import '../tema/tema.dart';
import '../util/fmt.dart';
import 'mensagens.dart';

/// Aviso geral que a pessoa já fechou nesta abertura do app (volta se a
/// CicloCerto publicar outro texto).
class AvisoGeralFechado extends Notifier<String?> {
  @override
  String? build() => null;
  void fechar(String texto) => state = texto;
}

final avisoGeralFechadoProvider = NotifierProvider<AvisoGeralFechado, String?>(AvisoGeralFechado.new);

/// Texto da faixa de conexão, ou `null` se está tudo em dia.
String? textoConexao(EstadoConexao e, DateTime agora) {
  if (e.desatualizado) return 'Há uma versão nova, toque para atualizar';
  if (e.semAcesso) return 'Este aparelho perdeu o acesso à lavanderia, toque para entrar de novo';
  final desde = e.semConexaoDesde;
  if (desde == null) return null;
  final dia = Fmt.dia(desde, agora);
  return 'Sem conexão, mostrando dados de ${dia == 'Hoje' ? '' : '${dia.toLowerCase()}, '}${Fmt.hora(desde)}';
}

/// Põe no alto da tela, só quando precisa, uma faixa discreta: sem conexão,
/// versão nova do app ou o aviso geral da CicloCerto. No pé, o lugar das
/// mensagens ("Reservado!").
class ComFaixaEstado extends ConsumerWidget {
  const ComFaixaEstado({super.key, required this.child, this.fechavel = true, this.mensagens = true});
  final Widget child;

  /// No tablet as mensagens aparecem na barra de cima.
  final bool mensagens;

  /// No tablet ninguém fecha o aviso pelos outros.
  final bool fechavel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final conexao = ref.watch(conexaoProvider).value ?? EstadoConexao.online;
    final agora = ref.horaDaTela();
    final geral = (ref.watch(geralPlataformaProvider).value ?? const ConfigPlataforma()).avisoGeral;
    final mostrarGeral = geral.isNotEmpty && ref.watch(avisoGeralFechadoProvider) != geral;
    final texto = textoConexao(conexao, agora);
    // Sem internet, recarregar deixaria a tela em branco: só informa.
    final recarregar = conexao.desatualizado || conexao.semAcesso;

    return Column(children: [
      // Sempre na mesma posição: a tela de baixo não perde o que foi digitado
      // quando a faixa aparece ou some.
      SafeArea(
        bottom: false,
        top: texto != null || mostrarGeral,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (texto != null)
            _Faixa(
              cor: conexao.desatualizado ? Cores.marca : Cores.reservada,
              icone: conexao.desatualizado ? Icons.system_update_rounded : (conexao.semAcesso ? Icons.key_off_rounded : Icons.cloud_off_rounded),
              texto: texto,
              onTap: recarregar ? recarregarPagina : null,
            ),
          if (mostrarGeral)
            _Faixa(
              cor: Cores.marca,
              icone: Icons.campaign_rounded,
              texto: geral,
              onFechar: fechavel ? () => ref.read(avisoGeralFechadoProvider.notifier).fechar(geral) : null,
            ),
        ]),
      ),
      Expanded(
        child: MediaQuery.removePadding(
          context: context,
          removeTop: texto != null || mostrarGeral,
          child: child,
        ),
      ),
      if (mensagens) const FaixaMensagem(),
    ]);
  }
}

class _Faixa extends StatelessWidget {
  const _Faixa({required this.cor, required this.icone, required this.texto, this.onTap, this.onFechar});
  final Color cor;
  final IconData icone;
  final String texto;
  final VoidCallback? onTap, onFechar;

  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        button: onTap != null,
        child: Material(
          color: Color.alphaBlend(Cores.fundoDe(cor), Colors.white),
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: EdgeInsets.fromLTRB(16, onFechar == null ? 8 : 2, onFechar == null ? 16 : 4, onFechar == null ? 8 : 2),
              child: Row(children: [
                Icon(icone, size: 18, color: cor),
                const SizedBox(width: 10),
                Expanded(child: Text(texto, style: TextStyle(color: cor, fontSize: 13.5, fontWeight: FontWeight.w700))),
                if (onFechar != null) IconButton(tooltip: 'Fechar aviso', onPressed: onFechar, icon: Icon(Icons.close_rounded, size: 18, color: cor)),
              ]),
            ),
          ),
        ),
      );
}
