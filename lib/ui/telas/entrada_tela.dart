import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../dominio.dart';
import '../tema/tema.dart';
import '../widgets/base.dart';
import '../widgets/logo.dart';

class EntradaTela extends ConsumerStatefulWidget {
  const EntradaTela({super.key});
  @override
  ConsumerState<EntradaTela> createState() => _EntradaTelaState();
}

enum _Modo { morador, sindico, tablet }

class _EntradaTelaState extends ConsumerState<EntradaTela> {
  _Modo _modo = _Modo.morador;
  final _apto = TextEditingController();
  final _nome = TextEditingController();

  @override
  void dispose() {
    _apto.dispose();
    _nome.dispose();
    super.dispose();
  }

  Future<void> _entrarMorador() async {
    final m = await ref.read(lavanderonRepositoryProvider).entrar(_apto.text, _nome.text);
    ref.read(sessaoProvider.notifier).entrarMorador(m);
    if (mounted) context.go('/m/inicio');
  }

  @override
  Widget build(BuildContext context) {
    final largo = MediaQuery.sizeOf(context).width >= 900;
    final info = ref.watch(condominioProvider).value;
    final aptos = ref.watch(apartamentosProvider).value ?? const <Apartamento>[];
    final conta = ref.watch(contaEquipeProvider);
    final formulario = _Formulario(
      info: info,
      aptos: aptos,
      conta: conta,
      modo: _modo,
      onModo: (m) => setState(() => _modo = m),
      apto: _apto,
      nome: _nome,
      onEntrarMorador: _entrarMorador,
      onDemo: (a, n) {
        _apto.text = a;
        _nome.text = n;
      },
      onSindico: () {
        ref.read(sessaoProvider.notifier).entrarSindico('Roberto (síndico)');
        context.go('/sindico/painel');
      },
      onPlataforma: ref.watch(plataformaRepositoryProvider) == null
          ? null
          : () {
              ref.read(sessaoProvider.notifier).entrarSindico('Você',
                  membro: const MembroEquipe(uid: 'dono-demo', nome: 'Você', papel: 'dono', permissoes: Permissoes.todas, plataforma: true));
              context.go('/plataforma/painel');
            },
      onTablet: () {
        ref.read(sessaoProvider.notifier).modoTablet();
        context.go('/tablet');
      },
    );

    if (!largo) {
      return Scaffold(
        body: SafeArea(
          child: ListView(padding: const EdgeInsets.fromLTRB(22, 28, 22, 40), children: [
            LogoCicloCerto(altura: 34, assinatura: info?.assinatura),
            const SizedBox(height: 22),
            Text('Reserve a máquina, confirme o uso e saiba quando sua roupa fica pronta.',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(color: Cores.textoSuave, fontWeight: FontWeight.w600)),
            const SizedBox(height: 26),
            formulario,
          ]),
        ),
      );
    }

    return Scaffold(
      body: Row(children: [
        Expanded(flex: 5, child: _Hero(info: info, maquinas: ref.watch(maquinasProvider).value ?? const [])),
        Expanded(
          flex: 4,
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(48),
              child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 440), child: formulario),
            ),
          ),
        ),
      ]),
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero({required this.info, required this.maquinas});
  final InfoCondominio? info;
  final List<Maquina> maquinas;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final lav = maquinas.where((m) => m.tipo == TipoMaquina.lavadora).length;
    final sec = maquinas.length - lav;
    String qtd(int n, String um, String varios) => n == 1 ? '1 $um' : '$n $varios';
    final rodape = [
      if (info?.demonstracao ?? true) 'Demonstração com dados fictícios',
      if (maquinas.isNotEmpty) '${qtd(lav, 'lavadora', 'lavadoras')} e ${qtd(sec, 'secadora', 'secadoras')}',
      'aberta 24 h',
    ].join(' · ');
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF0B3C8C), Color(0xFF0D47A1), Color(0xFF0E7FA8)]),
      ),
      padding: const EdgeInsets.fromLTRB(56, 52, 56, 52),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        LogoCicloCerto(altura: 36, claro: true, assinatura: info?.assinatura),
        const Spacer(),
        Text('A lavanderia do ${info?.nomeCurto ?? 'condomínio'},\nsem surpresas.', style: t.displaySmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w900, height: 1.1, letterSpacing: -1)),
        const SizedBox(height: 18),
        Text('Veja o que está livre agora, reserve em 3 toques e receba um aviso quando a sua roupa estiver pronta. Funciona no celular, no computador e no tablet da lavanderia.',
            style: t.titleMedium?.copyWith(color: Colors.white.withValues(alpha: 0.85), fontWeight: FontWeight.w600, height: 1.45)),
        const SizedBox(height: 34),
        const Wrap(spacing: 12, runSpacing: 12, children: [
          _Destaque(Icons.event_available_rounded, 'Reservas em tempo real'),
          _Destaque(Icons.timer_rounded, 'Cronômetro de roupa pronta'),
          _Destaque(Icons.swap_horiz_rounded, 'Máquina ocupada? Troque na hora'),
          _Destaque(Icons.inventory_2_rounded, 'Aviso de roupa retirada'),
        ]),
        const Spacer(),
        Text(rodape,
            style: t.bodySmall?.copyWith(color: Colors.white60, fontWeight: FontWeight.w700)),
      ]),
    );
  }
}

class _Destaque extends StatelessWidget {
  const _Destaque(this.icone, this.texto);
  final IconData icone;
  final String texto;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white24)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icone, color: Colors.white, size: 20),
          const SizedBox(width: 8),
          Text(texto, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
        ]),
      );
}

class _Formulario extends StatelessWidget {
  const _Formulario({
    required this.info,
    required this.aptos,
    required this.conta,
    required this.modo,
    required this.onModo,
    required this.apto,
    required this.nome,
    required this.onEntrarMorador,
    required this.onDemo,
    required this.onSindico,
    this.onPlataforma,
    required this.onTablet,
  });
  final InfoCondominio? info;
  final List<Apartamento> aptos;

  /// Login de verdade da equipe (versão nuvem); `null` na demonstração.
  final ContaEquipe? conta;
  final _Modo modo;
  final ValueChanged<_Modo> onModo;
  final TextEditingController apto, nome;
  final Future<void> Function() onEntrarMorador;
  final void Function(String, String) onDemo;
  final VoidCallback onSindico, onTablet;

  /// Entrar como dono da CicloCerto (demonstração).
  final VoidCallback? onPlataforma;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Entrar', style: t.headlineMedium),
      const SizedBox(height: 16),
      // No celular os ícones saem para o rótulo nunca quebrar no meio da palavra.
      Builder(builder: (context) {
        final estreito = MediaQuery.sizeOf(context).width < 460;
        Widget rotulo(String t) => Text(t, maxLines: 1, softWrap: false, overflow: TextOverflow.fade);
        return SegmentedButton<_Modo>(
          showSelectedIcon: false,
          style: const ButtonStyle(visualDensity: VisualDensity.compact, padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 6))),
          segments: [
            ButtonSegment(value: _Modo.morador, label: rotulo('Morador'), icon: estreito ? null : const Icon(Icons.person_rounded)),
            ButtonSegment(value: _Modo.sindico, label: rotulo('Síndico'), icon: estreito ? null : const Icon(Icons.admin_panel_settings_rounded)),
            ButtonSegment(value: _Modo.tablet, label: rotulo('Tablet'), icon: estreito ? null : const Icon(Icons.tablet_mac_rounded)),
          ],
          selected: {modo},
          onSelectionChanged: (s) => onModo(s.first),
        );
      }),
      const SizedBox(height: 24),
      ...switch (modo) {
        _Modo.morador => _morador(context),
        _Modo.sindico => _sindico(context),
        _Modo.tablet => _tablet(context),
      },
    ]);
  }

  List<Widget> _morador(BuildContext context) {
    // Prédio só com números (Vision): teclado numérico. Com blocos ou casas,
    // o campo aceita letras ("A-101", "Casa 7").
    final existentes = aptos.where((a) => a.existe).toList();
    final soNumeros = existentes.every((a) => RegExp(r'^\d+$').hasMatch(a.rotulo));
    final maior = existentes.fold<int>(0, (n, a) => a.rotulo.length > n ? a.rotulo.length : n);
    final exemplo = existentes.isEmpty ? '302' : existentes[existentes.length ~/ 2].rotulo;
    return [
        TextField(
          controller: apto,
          keyboardType: soNumeros ? TextInputType.number : TextInputType.text,
          textCapitalization: TextCapitalization.characters,
          inputFormatters: soNumeros
              ? [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(maior == 0 ? 3 : maior)]
              : [LengthLimitingTextInputFormatter(20)],
          decoration: InputDecoration(
            labelText: soNumeros ? 'Número do apartamento' : 'Apartamento${(info?.temBlocos ?? false) ? ' (com o bloco)' : ''}',
            hintText: 'Ex.: $exemplo',
            prefixIcon: const Icon(Icons.apartment_rounded),
          ),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: nome,
          textCapitalization: TextCapitalization.words,
          onSubmitted: (_) => onEntrarMorador(),
          decoration: const InputDecoration(labelText: 'Seu primeiro nome', hintText: 'Ex.: Maria', prefixIcon: Icon(Icons.badge_rounded)),
        ),
        const SizedBox(height: 18),
        BotaoAcao(rotulo: 'Entrar', icone: Icons.login_rounded, onPressed: onEntrarMorador),
        const SizedBox(height: 10),
        Center(
          child: TextButton(onPressed: () => _pedirAcesso(context), child: const Text('Não tenho cadastro: pedir acesso ao síndico')),
        ),
        if (info?.demonstracao ?? true) ...[
        const SizedBox(height: 18),
        CartaoBase(
          cor: Cores.fundoDe(Cores.agua),
          corBorda: Cores.agua.withValues(alpha: 0.3),
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Moradores de demonstração', style: TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final (a, n) in usuariosDemo)
                ActionChip(
                  avatar: const Icon(Icons.person_outline, size: 18),
                  label: Text('$a · $n${a == '508' ? ' (suspenso)' : ''}'),
                  onPressed: () => onDemo(a, n),
                ),
            ]),
          ]),
        ),
        ],
      ];
  }

  List<Widget> _sindico(BuildContext context) => conta != null
      ? [_LoginEquipe(conta: conta!)]
      : [
        const _Explicacao(
          icone: Icons.admin_panel_settings_rounded,
          titulo: 'Área do síndico',
          texto: 'Painel com máquinas, agenda, ocorrências, moradores, comunicados e estatísticas. No sistema real, síndico, subsíndicos e zelador entram com e-mail e senha.',
        ),
        const SizedBox(height: 18),
        FilledButton.icon(onPressed: onSindico, icon: const Icon(Icons.login_rounded), label: const Text('Entrar como síndico (demonstração)')),
        if (onPlataforma != null) ...[
          const SizedBox(height: 10),
          OutlinedButton.icon(onPressed: onPlataforma, icon: const Icon(Icons.verified_user_rounded), label: const Text('Entrar como CicloCerto (plataforma)')),
        ],
      ];

  List<Widget> _tablet(BuildContext context) => [
        const _Explicacao(
          icone: Icons.tablet_mac_rounded,
          titulo: 'Tablet da lavanderia',
          texto: 'Painel fixo na lavanderia para quem desceu sem celular. Qualquer morador se identifica com o andar, o final do apartamento e o nome; a sessão termina sozinha.',
        ),
        const SizedBox(height: 18),
        FilledButton.icon(onPressed: onTablet, icon: const Icon(Icons.open_in_full_rounded), label: const Text('Abrir modo tablet')),
      ];

  void _pedirAcesso(BuildContext context) {
    final a = TextEditingController(text: apto.text), n = TextEditingController(text: nome.text), o = TextEditingController();
    showDialog(
      context: context,
      builder: (c) => Consumer(builder: (c, ref, _) {
        return AlertDialog(
          title: const Text('Pedir acesso'),
          content: SizedBox(
            width: 380,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('O síndico recebe seu pedido e aprova com um toque.', style: TextStyle(color: Cores.textoSuave)),
              const SizedBox(height: 14),
              TextField(controller: a, decoration: const InputDecoration(labelText: 'Apartamento')),
              const SizedBox(height: 10),
              TextField(controller: n, decoration: const InputDecoration(labelText: 'Primeiro nome')),
              const SizedBox(height: 10),
              TextField(controller: o, decoration: const InputDecoration(labelText: 'Observação (opcional)')),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
            BotaoAcao(
              rotulo: 'Enviar pedido',
              expandir: false,
              onPressed: () async {
                await ref.read(lavanderonRepositoryProvider).pedirAcesso(a.text, n.text, o.text.isEmpty ? null : o.text);
                if (c.mounted) {
                  Navigator.pop(c);
                  mostrarSucesso(context, 'Pedido enviado ao síndico.');
                }
              },
            ),
          ],
        );
      }),
    );
  }
}

/// E-mail e senha da equipe (versão nuvem).
class _LoginEquipe extends StatefulWidget {
  const _LoginEquipe({required this.conta});
  final ContaEquipe conta;
  @override
  State<_LoginEquipe> createState() => _LoginEquipeState();
}

class _LoginEquipeState extends State<_LoginEquipe> {
  final _email = TextEditingController();
  final _senha = TextEditingController();

  @override
  void dispose() {
    _email.dispose();
    _senha.dispose();
    super.dispose();
  }

  Future<void> _entrar() => widget.conta.entrar(_email.text, _senha.text);

  Future<void> _esqueci() async {
    if (!_email.text.contains('@')) {
      throw const AppErro('EMAIL', 'Digite o seu e-mail acima e toque de novo em "Esqueci a senha".');
    }
    await widget.conta.esqueciSenha(_email.text);
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const _Explicacao(
          icone: Icons.admin_panel_settings_rounded,
          titulo: 'Equipe do condomínio',
          texto: 'Síndico, subsíndicos, zelador e conselho entram com o e-mail cadastrado e a senha.',
        ),
        const SizedBox(height: 18),
        TextField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          autocorrect: false,
          autofillHints: const [AutofillHints.email],
          decoration: const InputDecoration(labelText: 'E-mail', prefixIcon: Icon(Icons.alternate_email_rounded)),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _senha,
          obscureText: true,
          autofillHints: const [AutofillHints.password],
          onSubmitted: (_) => _entrar(),
          decoration: const InputDecoration(labelText: 'Senha', prefixIcon: Icon(Icons.lock_rounded)),
        ),
        const SizedBox(height: 18),
        BotaoAcao(rotulo: 'Entrar', icone: Icons.login_rounded, onPressed: _entrar),
        const SizedBox(height: 8),
        Center(
          child: BotaoAcao(
            rotulo: 'Esqueci a senha',
            expandir: false,
            estilo: EstiloBotao.texto,
            onPressed: _esqueci,
            sucesso: 'Enviamos um e-mail para criar uma senha nova.',
          ),
        ),
      ]);
}

class _Explicacao extends StatelessWidget {
  const _Explicacao({required this.icone, required this.titulo, required this.texto});
  final IconData icone;
  final String titulo, texto;
  @override
  Widget build(BuildContext context) => CartaoBase(
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icone, color: Cores.marca, size: 30),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(titulo, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(texto, style: const TextStyle(color: Cores.textoSuave)),
            ]),
          ),
        ]),
      );
}
