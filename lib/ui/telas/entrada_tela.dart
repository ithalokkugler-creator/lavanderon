import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/texto.dart' show qtd;
import '../dominio.dart';
import '../tema/tema.dart';
import '../widgets/base.dart';
import '../widgets/logo.dart';
import '../widgets/mensagens.dart';

class EntradaTela extends ConsumerStatefulWidget {
  const EntradaTela({super.key, this.destino});

  /// Tela que a pessoa tentou abrir antes de entrar (ex.: `/m/maquina/lav3`,
  /// pelo QR colado na máquina). Abre logo depois do login.
  final String? destino;
  @override
  ConsumerState<EntradaTela> createState() => _EntradaTelaState();
}

enum _Modo { morador, sindico, tablet }

class _EntradaTelaState extends ConsumerState<EntradaTela> {
  _Modo _modo = _Modo.morador;
  final _apto = TextEditingController();
  final _nome = TextEditingController();
  final _pin = TextEditingController();

  @override
  void dispose() {
    _apto.dispose();
    _nome.dispose();
    _pin.dispose();
    super.dispose();
  }

  Future<bool> _entrarMorador() async {
    final m = await ref.read(lavanderonRepositoryProvider).entrar(_apto.text, _nome.text);
    if (!mounted) return false;
    final destino = widget.destino ?? '/m/inicio';
    ref.read(sessaoProvider.notifier).entrarMorador(m);
    context.go(destino);
    return true;
  }

  Future<bool> _abrirTablet() async {
    final pin = _pin.text.trim();
    if (pin.isNotEmpty && !PinTablet.valido(pin)) {
      throw const AppErro('PIN', 'O PIN tem 4 números. Para abrir sem PIN, deixe o campo vazio.');
    }
    ref.read(sessaoProvider.notifier).modoTablet(pin: pin.isEmpty ? null : PinTablet.criar(pin));
    context.go('/tablet');
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final tela = MediaQuery.sizeOf(context);
    final baixa = Medidas.baixa(context);
    final info = ref.watch(condominioProvider).value;
    final aptos = ref.watch(apartamentosProvider).value ?? const <Apartamento>[];
    final conta = ref.watch(contaEquipeProvider);
    final formulario = _Formulario(
      aviso: ref.watch(avisoEntradaProvider),
      paraContinuar: widget.destino != null,
      pin: _pin,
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
      onTablet: _abrirTablet,
    );

    // Computador e tablet deitado: apresentação à esquerda. Celular deitado:
    // a mesma divisão, só com o logotipo e a frase.
    if (tela.width >= 900 || (baixa && tela.width >= 560)) {
      return Scaffold(
        body: ComMensagens(
          child: Row(children: [
            Expanded(flex: baixa ? 2 : 5, child: _Apresentacao(info: info, maquinas: ref.watch(maquinasProvider).value ?? const [], forma: baixa ? _Forma.enxuta : _Forma.coluna)),
            Expanded(
              flex: baixa ? 3 : 4,
              child: SafeArea(
                left: false,
                child: Center(
                  child: SingleChildScrollView(
                    padding: baixa ? const EdgeInsets.symmetric(horizontal: Medidas.espacoG, vertical: Medidas.espaco) : const EdgeInsets.all(48),
                    child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 440), child: formulario),
                  ),
                ),
              ),
            ),
          ]),
        ),
      );
    }

    // Tablet em pé: faixa da marca em cima e o formulário no meio do resto.
    if (tela.width >= 600) {
      return Scaffold(
        body: ComMensagens(
          child: LayoutBuilder(
            builder: (context, c) => SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: c.maxHeight),
                // As caixas vazias deixam o formulário a um terço da sobra.
                child: Column(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  _Apresentacao(info: info, maquinas: ref.watch(maquinasProvider).value ?? const [], forma: _Forma.faixa),
                  Padding(
                    padding: const EdgeInsets.all(Medidas.margemLarga),
                    child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 480), child: formulario),
                  ),
                  const SizedBox(),
                  const SizedBox(),
                ]),
              ),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      body: ComMensagens(
        child: SafeArea(
          child: ListView(padding: const EdgeInsets.fromLTRB(20, Medidas.espacoG, 20, Medidas.fimDaLista), children: [
            Align(alignment: Alignment.centerLeft, child: LogoCicloCerto(altura: 34, assinatura: info?.assinatura)),
            const SizedBox(height: Medidas.espaco),
            Text('Reserve a máquina, confirme o uso e saiba quando sua roupa fica pronta.',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(color: Cores.textoSuave, fontWeight: FontWeight.w600)),
            const SizedBox(height: Medidas.espacoG),
            formulario,
          ]),
        ),
      ),
    );
  }
}

/// Como a apresentação aparece: coluna inteira, faixa no alto ou só o essencial.
enum _Forma { coluna, faixa, enxuta }

class _Apresentacao extends StatelessWidget {
  const _Apresentacao({required this.info, required this.maquinas, required this.forma});
  final InfoCondominio? info;
  final List<Maquina> maquinas;
  final _Forma forma;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final ativas = maquinas.where((m) => m.status != StatusMaquina.desativada);
    final lav = ativas.where((m) => m.tipo == TipoMaquina.lavadora).length;
    final sec = ativas.length - lav;
    final rodape = [
      if (info?.demonstracao ?? true) 'Demonstração com dados fictícios',
      if (ativas.isNotEmpty) '${qtd(lav, 'lavadora')} e ${qtd(sec, 'secadora')}',
    ].join(' · ');
    final enxuta = forma == _Forma.enxuta;
    final titulo = Text('A lavanderia do ${info?.nomeCurto ?? 'condomínio'},\nsem surpresas.',
        style: (enxuta ? t.headlineSmall : t.displaySmall)?.copyWith(color: Colors.white, fontWeight: FontWeight.w900, height: 1.15, letterSpacing: enxuta ? -0.3 : -1));
    final logo = LogoCicloCerto(altura: enxuta ? 28 : 36, claro: true, assinatura: info?.assinatura);
    final texto = Text(
        'Veja o que está livre agora, reserve em 3 toques e acompanhe o tempo até a roupa ficar pronta. Funciona no celular, no computador e no tablet da lavanderia.',
        style: t.titleMedium?.copyWith(color: Cores.claroSuave, fontWeight: FontWeight.w600, height: 1.45));
    final nota = TextoPartes(rodape, style: t.bodySmall?.copyWith(color: Cores.claroSuave, fontWeight: FontWeight.w700));
    final fundo = switch (forma) {
      _Forma.coluna => ColunaQueRola(
          padding: const EdgeInsets.fromLTRB(56, 52, 56, 52),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            logo,
            const Spacer(),
            const SizedBox(height: Medidas.espacoG),
            titulo,
            const SizedBox(height: Medidas.espaco),
            texto,
            const SizedBox(height: Medidas.margemLarga),
            const Wrap(spacing: Medidas.espacoM, runSpacing: Medidas.espacoM, children: [
              _Destaque(Icons.event_available_rounded, 'Reservas em tempo real'),
              _Destaque(Icons.timer_rounded, 'Cronômetro de roupa pronta'),
              _Destaque(Icons.swap_horiz_rounded, 'Máquina ocupada? Troque na hora'),
              _Destaque(Icons.inventory_2_rounded, 'Aviso de roupa retirada'),
            ]),
            const Spacer(),
            const SizedBox(height: Medidas.espacoG),
            nota,
          ]),
        ),
      _Forma.faixa => SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.all(40),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              logo,
              const SizedBox(height: 40),
              titulo,
              const SizedBox(height: Medidas.espacoM),
              texto,
              const SizedBox(height: Medidas.espaco),
              nota,
            ]),
          ),
        ),
      _Forma.enxuta => SafeArea(
          right: false,
          child: ColunaQueRola(
            padding: const EdgeInsets.all(Medidas.espacoG),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [logo, const Spacer(), const SizedBox(height: Medidas.espaco), titulo, const Spacer(), nota]),
          ),
        ),
    };
    return DecoratedBox(
      decoration: const BoxDecoration(gradient: Cores.degradeMarca),
      child: SizedBox(width: double.infinity, child: fundo),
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
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(Medidas.raioMedio), border: Border.all(color: Colors.white24)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icone, color: Colors.white, size: 20),
          const SizedBox(width: Medidas.espacoP),
          Flexible(child: Text(texto, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800))),
        ]),
      );
}

class _Formulario extends StatefulWidget {
  const _Formulario({
    required this.aviso,
    required this.paraContinuar,
    required this.pin,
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
  /// Por que a pessoa voltou para cá sem pedir (cadastro removido…).
  final String? aviso;

  /// Tinha uma tela para abrir: entra e continua de onde parou.
  final bool paraContinuar;
  final TextEditingController pin;
  final InfoCondominio? info;
  final List<Apartamento> aptos;

  /// Login de verdade da equipe (versão nuvem); `null` na demonstração.
  final ContaEquipe? conta;
  final _Modo modo;
  final ValueChanged<_Modo> onModo;
  final TextEditingController apto, nome;
  final Future<bool> Function() onEntrarMorador, onTablet;
  final void Function(String, String) onDemo;
  final VoidCallback onSindico;

  /// Entrar como dono da CicloCerto (demonstração).
  final VoidCallback? onPlataforma;

  @override
  State<_Formulario> createState() => _FormularioState();
}

class _FormularioState extends State<_Formulario> {
  /// A tecla Enter usa o próprio botão: mesma rodinha, mesmo erro na tela.
  final _botaoEntrar = GlobalKey<BotaoAcaoState>();
  final _botaoTablet = GlobalKey<BotaoAcaoState>();

  InfoCondominio? get info => widget.info;
  ContaEquipe? get conta => widget.conta;
  _Modo get modo => widget.modo;
  TextEditingController get apto => widget.apto;
  TextEditingController get nome => widget.nome;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Entrar', style: t.headlineMedium),
      const SizedBox(height: Medidas.espaco),
      if (widget.aviso != null) ...[
        FaixaAlerta(cor: Cores.reservada, icone: Icons.info_outline_rounded, titulo: 'Você precisa entrar de novo', texto: widget.aviso),
        const SizedBox(height: Medidas.espaco),
      ] else if (widget.paraContinuar) ...[
        const FaixaAlerta(cor: Cores.marca, icone: Icons.login_rounded, titulo: 'Entre para continuar', texto: 'Depois de entrar, abrimos a tela que você escolheu.'),
        const SizedBox(height: Medidas.espaco),
      ],
      // No celular os ícones saem para o rótulo nunca quebrar no meio da palavra.
      Builder(builder: (context) {
        final estreito = MediaQuery.sizeOf(context).width < 1000;
        Widget rotulo(String t) => FittedBox(fit: BoxFit.scaleDown, child: Text(t, maxLines: 1));
        return SegmentedButton<_Modo>(
          showSelectedIcon: false,
          segments: [
            ButtonSegment(value: _Modo.morador, label: rotulo('Morador'), icon: estreito ? null : const Icon(Icons.person_rounded)),
            ButtonSegment(value: _Modo.sindico, label: rotulo('Síndico'), icon: estreito ? null : const Icon(Icons.admin_panel_settings_rounded)),
            ButtonSegment(value: _Modo.tablet, label: rotulo('Tablet'), icon: estreito ? null : const Icon(Icons.tablet_mac_rounded)),
          ],
          selected: {modo},
          onSelectionChanged: (s) => widget.onModo(s.first),
        );
      }),
      const SizedBox(height: Medidas.espacoG),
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
    final existentes = widget.aptos.where((a) => a.existe).toList();
    final soNumeros = existentes.every((a) => RegExp(r'^\d+$').hasMatch(a.rotulo));
    final maior = existentes.fold<int>(0, (n, a) => a.rotulo.length > n ? a.rotulo.length : n);
    final exemplo = existentes.isEmpty ? '302' : existentes[existentes.length ~/ 2].rotulo;
    return [
        TextField(
          controller: apto,
          textInputAction: TextInputAction.next,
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
        const SizedBox(height: Medidas.espacoM),
        TextField(
          controller: nome,
          textInputAction: TextInputAction.done,
          textCapitalization: TextCapitalization.words,
          onSubmitted: (_) => _botaoEntrar.currentState?.executar(),
          decoration: const InputDecoration(labelText: 'Seu primeiro nome', hintText: 'Ex.: Maria', prefixIcon: Icon(Icons.badge_rounded)),
        ),
        const SizedBox(height: Medidas.espaco),
        BotaoAcao(key: _botaoEntrar, rotulo: 'Entrar', icone: Icons.login_rounded, onPressed: widget.onEntrarMorador),
        const SizedBox(height: 10),
        Center(
          child: TextButton(onPressed: () => _pedirAcesso(context), child: const Text('Não tenho cadastro: pedir acesso ao síndico')),
        ),
        if (info?.demonstracao ?? true) ...[
        const SizedBox(height: Medidas.espaco),
        CartaoBase(
          cor: Cores.fundoDe(Cores.agua),
          corBorda: Cores.agua.withValues(alpha: 0.3),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Moradores de demonstração', style: TextStyle(fontWeight: FontWeight.w800)),
            GrupoChips(children: [
              for (final (a, n) in usuariosDemo)
                ActionChip(
                  avatar: const Icon(Icons.person_outline, size: 18),
                  label: Text('$a · $n${a == '508' ? ' (suspenso)' : ''}'),
                  onPressed: () => widget.onDemo(a, n),
                ),
            ]),
          ]),
        ),
        ],
      ];
  }

  List<Widget> _sindico(BuildContext context) => conta != null
      ? [LoginEquipe(conta: conta!)]
      : [
        const _Explicacao(
          icone: Icons.admin_panel_settings_rounded,
          titulo: 'Área do síndico',
          texto: 'Painel com máquinas, agenda, ocorrências, moradores, comunicados e estatísticas. No sistema real, síndico, subsíndicos e zelador entram com e-mail e senha.',
        ),
        const SizedBox(height: Medidas.espaco),
        FilledButton.icon(onPressed: widget.onSindico, icon: const Icon(Icons.login_rounded), label: const RotuloBotao('Entrar como síndico')),
        if (widget.onPlataforma != null) ...[
          const SizedBox(height: 10),
          OutlinedButton.icon(onPressed: widget.onPlataforma, icon: const Icon(Icons.verified_user_rounded), label: const RotuloBotao('Entrar como CicloCerto (plataforma)')),
        ],
      ];

  List<Widget> _tablet(BuildContext context) => [
        const _Explicacao(
          icone: Icons.tablet_mac_rounded,
          titulo: 'Tablet da lavanderia',
          texto: 'Painel fixo na lavanderia para quem desceu sem celular. Qualquer morador se identifica com o andar, o final do apartamento e o nome; a sessão termina sozinha.',
        ),
        const SizedBox(height: Medidas.espaco),
        TextField(
          controller: widget.pin,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
          onSubmitted: (_) => _botaoTablet.currentState?.executar(),
          decoration: const InputDecoration(
            labelText: 'PIN de saída (opcional)',
            hintText: '4 números',
            helperText: 'Pedido para sair do modo tablet: evita que alguém tire o painel do ar. Se esquecer, o login do síndico também libera.',
            helperMaxLines: 5,
            prefixIcon: Icon(Icons.pin_rounded),
          ),
        ),
        const SizedBox(height: Medidas.espaco),
        BotaoAcao(key: _botaoTablet, rotulo: 'Abrir modo tablet', icone: Icons.open_in_full_rounded, onPressed: widget.onTablet),
      ];

  void _pedirAcesso(BuildContext context) {
    final a = TextEditingController(text: apto.text), n = TextEditingController(text: nome.text), o = TextEditingController();
    showDialog(
      context: context,
      builder: (c) => Consumer(builder: (c, ref, _) {
        return AlertDialog(
          scrollable: true,
          title: const Text('Pedir acesso'),
          content: SizedBox(
            width: 380,
            child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('O síndico recebe seu pedido e aprova com um toque.', style: TextStyle(color: Cores.textoSuave)),
              const SizedBox(height: Medidas.espacoM),
              TextField(controller: a, maxLength: 20, textInputAction: TextInputAction.next, decoration: const InputDecoration(labelText: 'Apartamento', counterText: '')),
              const SizedBox(height: Medidas.espacoM),
              TextField(controller: n, maxLength: 40, textInputAction: TextInputAction.next, decoration: const InputDecoration(labelText: 'Primeiro nome', counterText: '')),
              const SizedBox(height: 10),
              TextField(controller: o, maxLength: 200, decoration: const InputDecoration(labelText: 'Observação (opcional)', counterText: '')),
            ])),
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
                return true;
              },
            ),
          ],
        );
      }),
    );
  }
}

/// E-mail e senha da equipe (versão nuvem).
class LoginEquipe extends StatefulWidget {
  const LoginEquipe({super.key, required this.conta, this.explicar = true});
  final ContaEquipe conta;

  /// Mostra o cartão que explica quem entra por aqui.
  final bool explicar;
  @override
  State<LoginEquipe> createState() => _LoginEquipeState();
}

class _LoginEquipeState extends State<LoginEquipe> {
  final _botao = GlobalKey<BotaoAcaoState>();
  final _email = TextEditingController();
  final _senha = TextEditingController();

  @override
  void dispose() {
    _email.dispose();
    _senha.dispose();
    super.dispose();
  }

  Future<bool> _entrar() async {
    await widget.conta.entrar(_email.text, _senha.text);
    return true;
  }

  Future<bool> _esqueci() async {
    if (!_email.text.contains('@')) {
      throw const AppErro('EMAIL', 'Digite o seu e-mail acima e toque de novo em "Esqueci a senha".');
    }
    await widget.conta.esqueciSenha(_email.text);
    return true;
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (widget.explicar) ...[
          const _Explicacao(
            icone: Icons.admin_panel_settings_rounded,
            titulo: 'Equipe do condomínio',
            texto: 'Síndico, subsíndicos, zelador e conselho entram com o e-mail cadastrado e a senha.',
          ),
          const SizedBox(height: Medidas.espaco),
        ],
        TextField(
          controller: _email,
          textInputAction: TextInputAction.next,
          keyboardType: TextInputType.emailAddress,
          autocorrect: false,
          autofillHints: const [AutofillHints.email],
          decoration: const InputDecoration(labelText: 'E-mail', prefixIcon: Icon(Icons.alternate_email_rounded)),
        ),
        const SizedBox(height: Medidas.espacoM),
        TextField(
          controller: _senha,
          obscureText: true,
          autofillHints: const [AutofillHints.password],
          onSubmitted: (_) => _botao.currentState?.executar(),
          decoration: const InputDecoration(labelText: 'Senha', prefixIcon: Icon(Icons.lock_rounded)),
        ),
        const SizedBox(height: Medidas.espaco),
        BotaoAcao(key: _botao, rotulo: 'Entrar', icone: Icons.login_rounded, onPressed: _entrar),
        const SizedBox(height: Medidas.espacoP),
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
          const SizedBox(width: Medidas.espacoM),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(titulo, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 4),
              TextoPartes(texto, style: const TextStyle(color: Cores.textoSuave)),
            ]),
          ),
        ]),
      );
}
