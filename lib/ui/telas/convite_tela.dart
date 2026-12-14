import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../dominio.dart';
import '../tema/tema.dart';
import '../util/fmt.dart';
import '../widgets/base.dart';
import '../widgets/logo.dart';
import '../widgets/mensagens.dart';

/// Link do convite (`…/c/{codigo}/#/convite/{token}`, item 1.3): a pessoa
/// confirma o e-mail e entra na equipe com as permissões do convite.
class ConviteTela extends ConsumerStatefulWidget {
  const ConviteTela({super.key, required this.token});
  final String token;
  @override
  ConsumerState<ConviteTela> createState() => _ConviteTelaState();
}

class _ConviteTelaState extends ConsumerState<ConviteTela> {
  final _email = TextEditingController();
  final _senha = TextEditingController();
  Future<Convite>? _convite;

  @override
  void initState() {
    super.initState();
    final plataforma = ref.read(plataformaRepositoryProvider);
    if (plataforma != null) {
      _convite = plataforma.lerConvite(ref.read(condoAbertoProvider), widget.token);
      // Na demonstração o e-mail já vem preenchido.
      _convite!.then((c) {
        if (mounted && ref.read(contaEquipeProvider) == null) _email.text = c.email;
      }).ignore();
    }
  }

  @override
  void dispose() {
    _email.dispose();
    _senha.dispose();
    super.dispose();
  }

  Future<bool> _aceitar(Convite c) async {
    final plataforma = ref.read(plataformaRepositoryProvider)!;
    final m = await plataforma.aceitarConvite(c.condoId, c.token, email: _email.text);
    ref.read(sessaoProvider.notifier).entrarSindico(
          m.nome,
          membro: MembroEquipe(uid: m.uid, nome: m.nome, email: m.email, papel: m.papel, permissoes: m.permissoes),
        );
    if (mounted) context.go('/sindico/painel');
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final info = ref.watch(condominioProvider).value;
    final demonstracao = ref.watch(contaEquipeProvider) == null;
    return Scaffold(
      body: ComMensagens(child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              LogoCicloCerto(altura: 32, assinatura: info?.assinatura),
              const SizedBox(height: Medidas.espacoG),
              if (_convite == null)
                const FaixaAlerta(
                  cor: Cores.reservada,
                  icone: Icons.info_outline_rounded,
                  titulo: 'Convite ainda não disponível',
                  texto: 'Esta versão ainda não aceita convites pelo link. Fale com o suporte da CicloCerto.',
                )
              else
                FutureBuilder<Convite>(
                  future: _convite,
                  builder: (context, snap) {
                    if (snap.hasError) {
                      return FaixaAlerta(cor: Cores.problema, icone: Icons.error_outline_rounded, titulo: 'Convite inválido', texto: snap.error is AppErro ? (snap.error as AppErro).mensagem : 'Peça um link novo.');
                    }
                    final c = snap.data;
                    if (c == null) return const Center(child: CircularProgressIndicator());
                    final agora = DateTime.now();
                    return CartaoBase(
                      padding: const EdgeInsets.all(22),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Text('Você foi convidado', style: Theme.of(context).textTheme.headlineSmall),
                        const SizedBox(height: 6),
                        Text(
                          '${c.criadoPor} convidou ${c.nome} para a equipe ${info == null ? '' : 'do ${info.nome} '}como ${rotuloPapel(c.papel)}.',
                          style: const TextStyle(fontSize: 15),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          c.pendente(agora) ? 'Vale até ${Fmt.dataLonga(c.expiraEm)}.' : 'Este convite está ${c.situacao(agora).toLowerCase()}.',
                          style: TextStyle(color: c.pendente(agora) ? Cores.textoSuave : Cores.problema, fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: Medidas.espacoM),
                        Wrap(spacing: 6, runSpacing: 6, children: [
                          for (final p in c.permissoes) Selo(cor: Cores.marca, texto: rotuloPermissao(p)),
                        ]),
                        const SizedBox(height: Medidas.espaco),
                        TextField(controller: _email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Seu e-mail (o mesmo do convite)')),
                        if (!demonstracao) ...[
                          const SizedBox(height: Medidas.espacoM),
                          TextField(controller: _senha, obscureText: true, decoration: const InputDecoration(labelText: 'Crie uma senha')),
                        ],
                        const SizedBox(height: Medidas.espaco),
                        BotaoAcao(
                          rotulo: demonstracao ? 'Aceitar convite (demonstração)' : 'Aceitar e entrar',
                          icone: Icons.how_to_reg_rounded,
                          onPressed: c.pendente(agora) ? () => _aceitar(c) : null,
                        ),
                      ]),
                    );
                  },
                ),
              const SizedBox(height: Medidas.espacoM),
              TextButton(onPressed: () => context.go('/entrar'), child: const Text('Voltar para a entrada')),
            ]),
          ),
        ),
      )),
    );
  }
}
