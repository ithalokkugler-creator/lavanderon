import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/texto.dart' show qtd;
import '../../dominio.dart';
import '../../tema/tema.dart';
import '../../util/fmt.dart';
import '../../widgets/base.dart';
import '../../widgets/maquina_widgets.dart';
import 'sindico_shell.dart';

/// "6 lavadoras e 6 secadoras · 1 desativada", com o que está cadastrado.
String resumoMaquinas(List<Maquina> maquinas) {
  final ativas = maquinas.where((m) => m.status != StatusMaquina.desativada);
  final fora = maquinas.length - ativas.length;
  final partes = [
    for (final t in TipoMaquina.values)
      if (ativas.where((m) => m.tipo == t).length case final n when n > 0) qtd(n, t.rotulo.toLowerCase(), t.plural.toLowerCase()),
  ];
  return [
    partes.isEmpty ? 'Nenhuma máquina em uso' : partes.join(' e '),
    if (fora > 0) qtd(fora, 'desativada'),
  ].join(' · ');
}

class MaquinasSindicoTela extends ConsumerWidget {
  const MaquinasSindicoTela({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final agora = ref.horaDaTela();
    final dados = ref.watch(maquinasProvider);
    final maquinas = dados.value ?? const <Maquina>[];
    final ativas = maquinas.where((m) => m.status != StatusMaquina.desativada).toList();
    final desativadas = maquinas.where((m) => m.status == StatusMaquina.desativada).toList();
    final podeCadastrar = ref.watch(sessaoProvider).pode(Permissoes.estruturaEditar);

    Widget linha(Maquina m) => Padding(
          padding: const EdgeInsets.only(bottom: Medidas.entreCartoes),
          child: _LinhaMaquina(m, agora, onTap: () => acoesMaquina(context, ref, m)),
        );

    return PaginaSindico(
      titulo: 'Máquinas',
      subtitulo: dados.hasValue ? resumoMaquinas(maquinas) : null,
      acoes: [
        if (ref.watch(sessaoProvider).pode(Permissoes.maquinasOperar))
          OutlinedButton.icon(onPressed: () => context.go('/sindico/qr'), icon: const Icon(Icons.qr_code_2_rounded), label: const Text('QR para imprimir')),
        if (podeCadastrar) FilledButton.icon(onPressed: () => _adicionar(context), icon: const Icon(Icons.add_rounded), label: const Text('Adicionar máquina')),
      ],
      filhos: [
        if (maquinas.isEmpty)
          dados.hasError
              ? ErroAmigavel(erro: dados.error!, onTentar: () => ref.invalidate(maquinasProvider))
              : CarregandoOuNada(
                  carregando: !dados.hasValue,
                  vazio: EstadoVazio(
                    icone: Icons.local_laundry_service_rounded,
                    titulo: 'Nenhuma máquina cadastrada',
                    texto: podeCadastrar ? 'Adicione a primeira lavadora ou secadora.' : 'O cadastro das máquinas é feito pela CicloCerto.',
                  ),
                ),
        for (final m in ativas) linha(m),
        if (desativadas.isNotEmpty) ...[
          const TituloSecao('Desativadas', subtitulo: 'Não aparecem para os moradores'),
          for (final m in desativadas) linha(m),
        ],
      ],
    );
  }

  Future<void> _adicionar(BuildContext context) async {
    final nome = await showDialog<String>(context: context, builder: (_) => const _JanelaMaquina());
    if (nome != null && context.mounted) mostrarSucesso(context, '$nome adicionada. Os moradores já podem reservar.');
  }
}

class _LinhaMaquina extends StatelessWidget {
  const _LinhaMaquina(this.m, this.agora, {required this.onTap});
  final Maquina m;
  final DateTime agora;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final v = visualMaquina(m, agora);
    return CartaoBase(
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      child: Row(children: [
        IconeMaquina(m.tipo, cor: v.cor, tamanho: 44),
        const SizedBox(width: Medidas.espacoM),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(m.nome, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5)),
            TextoPartes('${v.detalhe} · ciclo ${Fmt.minutos(m.cicloMin)}', style: const TextStyle(color: Cores.textoSuave, fontSize: 13)),
          ]),
        ),
        const SizedBox(width: Medidas.espacoP),
        ConstrainedBox(constraints: const BoxConstraints(maxWidth: 130), child: Selo(cor: v.cor, icone: v.icone, texto: v.rotulo)),
        const SizedBox(width: 6),
        const Icon(Icons.more_vert_rounded, color: Cores.textoSuave),
      ]),
    );
  }
}

/// O que o síndico pode fazer com uma máquina. Cada pessoa só vê as ações que
/// a permissão dela deixa: parar e liberar é de quem opera; renomear e
/// desativar é cadastro (`estrutura.editar`).
Future<void> acoesMaquina(BuildContext context, WidgetRef ref, Maquina m) {
  final repo = ref.read(lavanderonRepositoryProvider);
  final sessao = ref.read(sessaoProvider);
  final opera = sessao.pode(Permissoes.maquinasOperar);
  final cadastra = sessao.pode(Permissoes.estruturaEditar);
  final v = visualMaquina(m, repo.agoraAtual);
  final desativada = m.status == StatusMaquina.desativada;

  /// Janela que faz a ação e devolve a mensagem de sucesso.
  Future<void> abrir(BuildContext folha, Widget janela) async {
    Navigator.pop(folha);
    final msg = await showDialog<String>(context: context, builder: (_) => janela);
    if (msg != null && context.mounted) mostrarSucesso(context, msg);
  }

  /// Ação direta, sem perguntar nada.
  Future<bool> direto(BuildContext folha, Future<void> Function() f) async {
    await f();
    if (folha.mounted) Navigator.pop(folha);
    return true;
  }

  return abrirFolha<void>(
    context,
    (c) => SafeArea(
      child: Padding(
        padding: Medidas.folha,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            IconeMaquina(m.tipo, cor: v.cor, tamanho: 50),
            const SizedBox(width: Medidas.espacoM),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(m.nome, style: Theme.of(c).textTheme.titleLarge),
                TextoPartes(v.detalhe, style: const TextStyle(color: Cores.textoSuave)),
              ]),
            ),
            const SizedBox(width: Medidas.espacoP),
            Selo(cor: v.cor, texto: v.rotulo.split(' (').first, icone: v.icone),
          ]),
          const SizedBox(height: Medidas.espaco),
          if (opera) ...[
            if (m.status == StatusMaquina.manutencao)
              BotaoAcao(
                rotulo: 'Voltar à circulação',
                icone: Icons.replay_rounded,
                cor: Cores.livre,
                onPressed: () => direto(c, () => repo.voltarCirculacao(m.id)),
                sucesso: '${m.nome} de volta.',
              ),
            if (m.status == StatusMaquina.bloqueadaHoje)
              BotaoAcao(
                rotulo: 'Liberar máquina',
                icone: Icons.lock_open_rounded,
                cor: Cores.livre,
                onPressed: () => direto(c, () => repo.liberarMaquina(m.id)),
                sucesso: '${m.nome} liberada.',
              ),
            if (m.status == StatusMaquina.disponivel)
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: Cores.problema),
                onPressed: () => abrir(c, _JanelaBloqueio(m)),
                icon: const Icon(Icons.block_rounded),
                label: const Text('Bloquear hoje'),
              ),
            if (!desativada) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () => abrir(c, _JanelaManutencao(m)),
                icon: const Icon(Icons.build_rounded),
                label: Text(m.status == StatusMaquina.manutencao ? 'Mudar previsão da manutenção' : 'Colocar em manutenção'),
              ),
            ],
          ],
          if (cadastra) ...[
            if (opera && !desativada) const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Divider()),
            if (desativada)
              BotaoAcao(
                rotulo: 'Reativar máquina',
                icone: Icons.power_settings_new_rounded,
                cor: Cores.livre,
                onPressed: () => direto(c, () => repo.reativarMaquina(m.id)),
                sucesso: '${m.nome} reativada. Os moradores já podem reservar.',
              ),
            TextButton.icon(
              onPressed: () => abrir(c, _JanelaMaquina(maquina: m)),
              icon: const Icon(Icons.edit_rounded, size: 20),
              label: const Text('Renomear'),
            ),
            if (!desativada)
              TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: Cores.problema),
                onPressed: () => abrir(c, _JanelaDesativar(m)),
                icon: const Icon(Icons.power_settings_new_rounded, size: 20),
                label: const Text('Desativar máquina'),
              ),
          ],
          if (!opera && !cadastra)
            const Text('Você pode ver as máquinas, mas não mudar. Fale com o síndico.', style: TextStyle(color: Cores.textoSuave)),
          if (desativada && opera && !cadastra)
            const Text('Só a CicloCerto reativa esta máquina. Fale com o suporte.', style: TextStyle(color: Cores.textoSuave)),
        ]),
      ),
    ),
  );
}

/// Quantas reservas a parada afeta, antes de confirmar.
class _Previa extends ConsumerStatefulWidget {
  const _Previa({required this.maquina, required this.ate});
  final Maquina maquina;
  final DateTime? ate;
  @override
  ConsumerState<_Previa> createState() => _PreviaState();
}

class _PreviaState extends ConsumerState<_Previa> {
  late Future<int> _impacto = _calcular();
  Future<int> _calcular() => ref.read(lavanderonRepositoryProvider).impactoMaquina(widget.maquina.id, widget.ate);

  @override
  void didUpdateWidget(_Previa velho) {
    super.didUpdateWidget(velho);
    if (velho.ate != widget.ate) _impacto = _calcular();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<int>(
        future: _impacto,
        builder: (_, s) => FaixaAlerta(
          cor: s.data == 0 ? Cores.livre : Cores.reservada,
          icone: s.data == 0 ? Icons.event_available_rounded : Icons.swap_horiz_rounded,
          titulo: switch (s.data) {
            null => 'Calculando impacto…',
            0 => 'Nenhuma reserva afetada',
            final n => qtd(n, 'reserva afetada', 'reservas afetadas'),
          },
          texto: s.data == 0 ? null : 'Vão para outra máquina livre no mesmo horário. Sem outra livre, a pessoa é avisada para escolher.',
        ),
      );
}

class _JanelaBloqueio extends ConsumerStatefulWidget {
  const _JanelaBloqueio(this.m);
  final Maquina m;
  @override
  ConsumerState<_JanelaBloqueio> createState() => _JanelaBloqueioState();
}

class _JanelaBloqueioState extends ConsumerState<_JanelaBloqueio> {
  final _motivo = TextEditingController();

  @override
  void dispose() {
    _motivo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        scrollable: true,
        title: Text('Bloquear a ${widget.m.nome} hoje'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Text('Volta sozinha no fim do dia. As reservas de hoje vão para outra máquina ou pedem uma escolha ao morador.', style: TextStyle(color: Cores.textoSuave)),
              const SizedBox(height: Medidas.espacoM),
              TextField(controller: _motivo, autofocus: true, maxLength: 80, decoration: const InputDecoration(labelText: 'Motivo (todos veem)', hintText: 'Não está centrifugando', counterText: '')),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
          BotaoAcao(
            rotulo: 'Bloquear',
            expandir: false,
            cor: Cores.problema,
            onPressed: () async {
              final motivo = _motivo.text.trim();
              await ref.read(lavanderonRepositoryProvider).bloquearMaquina(widget.m.id, motivo.isEmpty ? 'Bloqueada pelo síndico' : motivo);
              if (context.mounted) Navigator.pop(context, '${widget.m.nome} bloqueada. As reservas afetadas foram tratadas.');
              return true;
            },
          ),
        ],
      );
}

/// Manutenção com previsão escolhida pela pessoa, ou sem previsão (N8).
class _JanelaManutencao extends ConsumerStatefulWidget {
  const _JanelaManutencao(this.m);
  final Maquina m;
  @override
  ConsumerState<_JanelaManutencao> createState() => _JanelaManutencaoState();
}

class _JanelaManutencaoState extends ConsumerState<_JanelaManutencao> {
  late final bool _jaEsta = widget.m.status == StatusMaquina.manutencao;
  late final _motivo = TextEditingController(text: _jaEsta ? widget.m.motivoIndisponivel : null);
  late final DateTime _agora = ref.read(lavanderonRepositoryProvider).agoraAtual;
  late DateTime? _ate = _jaEsta && (widget.m.indisponivelAte == null || widget.m.indisponivelAte!.isAfter(_agora)) ? widget.m.indisponivelAte : _fimDoDia(1);

  /// A máquina volta no fim do dia escolhido: as reservas dele também mudam.
  DateTime _fimDoDia(int dias) => dataComo(_agora, _agora.year, _agora.month, _agora.day + dias, 23, 59);

  @override
  void dispose() {
    _motivo.dispose();
    super.dispose();
  }

  Future<void> _escolherData() async {
    final atual = _ate ?? _fimDoDia(1);
    final d = await showDatePicker(
      context: context,
      initialDate: DateTime(atual.year, atual.month, atual.day),
      firstDate: DateTime(_agora.year, _agora.month, _agora.day),
      lastDate: DateTime(_agora.year + 1, _agora.month, _agora.day),
      helpText: 'Previsão de volta',
    );
    if (d != null && mounted) setState(() => _ate = dataComo(_agora, d.year, d.month, d.day, 23, 59));
  }

  @override
  Widget build(BuildContext context) {
    const prontas = [1, 3, 7, 15];
    final outra = _ate != null && !prontas.any((n) => _ate == _fimDoDia(n));
    return AlertDialog(
      scrollable: true,
      title: Text(_jaEsta ? 'Manutenção da ${widget.m.nome}' : 'Colocar a ${widget.m.nome} em manutenção'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const SizedBox(height: 6),
            TextField(controller: _motivo, maxLength: 80, decoration: const InputDecoration(labelText: 'Motivo (todos veem)', hintText: 'Troca da correia', counterText: '')),
            const SizedBox(height: Medidas.espacoM),
            const Text('Quando deve voltar?', style: TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: Medidas.espacoP),
            GrupoChips(children: [
              for (final n in prontas)
                ChoiceChip(label: Text(n == 1 ? 'Amanhã' : 'Em $n dias'), selected: _ate == _fimDoDia(n), onSelected: (_) => setState(() => _ate = _fimDoDia(n))),
              ChoiceChip(
                showCheckmark: false, avatar: Icon(Icons.calendar_today_rounded, size: 16, color: outra ? Colors.white : Cores.marca),
                label: Text(outra ? Fmt.dataCurta(_ate!) : 'Outra data'),
                selected: outra,
                onSelected: (_) => _escolherData(),
              ),
              ChoiceChip(label: const Text('Sem previsão'), selected: _ate == null, onSelected: (_) => setState(() => _ate = null)),
            ]),
            const SizedBox(height: Medidas.espacoP),
            Text(
              _ate == null
                  ? 'Ninguém consegue reservar até você colocar a máquina de volta.'
                  : 'Dá para reservar a partir de ${Fmt.dia(_ate!.add(const Duration(days: 1)), _agora).toLowerCase()}. Se ficar pronta antes, toque em "Voltar à circulação".',
              style: const TextStyle(color: Cores.textoSuave, fontSize: 13),
            ),
            const SizedBox(height: Medidas.espacoM),
            _Previa(maquina: widget.m, ate: _ate),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        BotaoAcao(
          rotulo: _jaEsta ? 'Salvar' : 'Colocar em manutenção',
          expandir: false,
          onPressed: () async {
            final motivo = _motivo.text.trim();
            await ref.read(lavanderonRepositoryProvider).colocarManutencao(widget.m.id, motivo.isEmpty ? 'Em manutenção' : motivo, _ate);
            if (context.mounted) Navigator.pop(context, '${widget.m.nome} em manutenção, ${_ate == null ? 'sem previsão' : 'previsão ${Fmt.dataCurta(_ate!)}'}.');
            return true;
          },
        ),
      ],
    );
  }
}

/// Adicionar ([maquina] `null`) ou renomear. Na adição devolve o nome dela;
/// ao renomear, a mensagem de sucesso.
class _JanelaMaquina extends ConsumerStatefulWidget {
  const _JanelaMaquina({this.maquina});
  final Maquina? maquina;
  @override
  ConsumerState<_JanelaMaquina> createState() => _JanelaMaquinaState();
}

class _JanelaMaquinaState extends ConsumerState<_JanelaMaquina> {
  late final bool _nova = widget.maquina == null;
  late TipoMaquina _tipo = widget.maquina?.tipo ?? TipoMaquina.lavadora;
  late final _nome = TextEditingController(text: widget.maquina?.nome ?? _sugestao(_tipo));
  final _botao = GlobalKey<BotaoAcaoState>();

  /// "Lavadora 7": o primeiro número livre do tipo.
  String _sugestao(TipoMaquina t) {
    final nomes = {for (final m in ref.read(maquinasProvider).value ?? const <Maquina>[]) m.nome.toLowerCase()};
    for (var n = 1;; n++) {
      if (!nomes.contains('${t.rotulo} $n'.toLowerCase())) return '${t.rotulo} $n';
    }
  }

  @override
  void dispose() {
    _nome.dispose();
    super.dispose();
  }

  Future<bool> _salvar() async {
    final repo = ref.read(lavanderonRepositoryProvider);
    final String resposta;
    if (_nova) {
      resposta = (await repo.adicionarMaquina(nome: _nome.text, tipo: _tipo)).nome;
    } else {
      await repo.renomearMaquina(widget.maquina!.id, _nome.text);
      resposta = 'Agora ela se chama ${_nome.text.trim()}.';
    }
    if (mounted) Navigator.pop(context, resposta);
    return true;
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        scrollable: true,
        title: Text(_nova ? 'Adicionar máquina' : 'Renomear a ${widget.maquina!.nome}'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const SizedBox(height: 6),
              if (_nova) ...[
                SegmentedButton<TipoMaquina>(
                  segments: [for (final t in TipoMaquina.values) ButtonSegment(value: t, label: Text(t.rotulo), icon: IconeTipo(t))],
                  selected: {_tipo},
                  onSelectionChanged: (s) => setState(() {
                    // Só troca o nome se a pessoa não escreveu o dela.
                    if (_nome.text == _sugestao(_tipo)) _nome.text = _sugestao(s.first);
                    _tipo = s.first;
                  }),
                ),
                const SizedBox(height: Medidas.espacoM),
              ],
              TextField(
                controller: _nome,
                autofocus: true,
                maxLength: 30,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _botao.currentState?.executar(),
                decoration: const InputDecoration(labelText: 'Nome', helperText: 'O mesmo da etiqueta na máquina.', counterText: ''),
              ),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
          BotaoAcao(key: _botao, rotulo: _nova ? 'Adicionar' : 'Salvar', expandir: false, onPressed: _salvar),
        ],
      );
}

class _JanelaDesativar extends ConsumerWidget {
  const _JanelaDesativar(this.m);
  final Maquina m;
  @override
  Widget build(BuildContext context, WidgetRef ref) => AlertDialog(
        scrollable: true,
        title: Text('Desativar a ${m.nome}?'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Text('Ela some das telas dos moradores. Quem estiver usando termina o ciclo. Dá para reativar depois.'),
              const SizedBox(height: Medidas.espacoM),
              _Previa(maquina: m, ate: null),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Voltar')),
          BotaoAcao(
            rotulo: 'Desativar',
            expandir: false,
            cor: Cores.problema,
            onPressed: () async {
              final n = await ref.read(lavanderonRepositoryProvider).desativarMaquina(m.id);
              if (context.mounted) Navigator.pop(context, '${m.nome} desativada.${n == 0 ? '' : ' ${qtd(n, 'reserva afetada', 'reservas afetadas')}: os moradores foram avisados.'}');
              return true;
            },
          ),
        ],
      );
}
