import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/texto.dart' show qtd;
import '../../dominio.dart';
import '../../tema/tema.dart';
import '../../util/fmt.dart';
import '../../widgets/base.dart';
import '../../widgets/maquina_widgets.dart';
import '../../widgets/reserva_widgets.dart';
import 'sindico_shell.dart';

/// Até quantos dias para trás a agenda vai (consulta).
const diasPassadosAgenda = 365;

/// Reservas de um dia, uma coluna por máquina e uma linha por horário (na
/// duração configurada). As horas ficam paradas enquanto as máquinas rolam.
class AgendaSindicoTela extends ConsumerStatefulWidget {
  const AgendaSindicoTela({super.key});
  @override
  ConsumerState<AgendaSindicoTela> createState() => _AgendaSindicoState();
}

class _AgendaSindicoState extends ConsumerState<AgendaSindicoTela> {
  int _dia = 0;
  bool _mostrarPassadas = false;

  Future<void> _escolherDia(DateTime hoje, int maximo) async {
    final atual = hoje.add(Duration(days: _dia));
    DateTime local(DateTime d) => DateTime(d.year, d.month, d.day);
    final d = await showDatePicker(
      context: context,
      initialDate: local(atual),
      firstDate: local(hoje.subtract(const Duration(days: diasPassadosAgenda))),
      lastDate: local(hoje.add(Duration(days: maximo))),
    );
    if (d == null || !mounted) return;
    setState(() => _dia = dataComo(hoje, d.year, d.month, d.day).difference(hoje).inDays);
  }

  @override
  Widget build(BuildContext context) {
    final agora = ref.horaDaTela();
    final cfg = ref.watch(configProvider).value ?? const ConfigRegras();
    final hoje = dataComo(agora, agora.year, agora.month, agora.day);
    final dia = hoje.add(Duration(days: _dia));
    final dados = ref.watch(reservasDoDiaProvider(dia));
    final reservas = (dados.value ?? const <Reserva>[]).where((r) => r.status != StatusReserva.cancelada).toList();
    // Máquina desativada só aparece no dia em que ainda tinha reserva.
    final maquinas = (ref.watch(maquinasProvider).value ?? const <Maquina>[])
        .where((m) => m.status != StatusMaquina.desativada || reservas.any((r) => r.maquinaId == m.id))
        .toList();
    final fechamentos = [?ref.watch(fechamentoProvider).value, ...?ref.watch(fechamentosProgramadosProvider).value];

    final slot = Duration(minutes: cfg.slotMin);
    final inicios = [for (var t = dia; t.isBefore(dia.add(const Duration(days: 1))); t = t.add(slot)) t];
    // Hoje: por padrão começa no horário atual; os outros dias mostram tudo.
    final visiveis = _dia == 0 && !_mostrarPassadas ? inicios.where((t) => t.add(slot).isAfter(agora)).toList() : inicios;

    return PaginaSindico(
      titulo: 'Agenda',
      subtitulo: '${Fmt.dataLonga(dia)} · ${qtd(reservas.length, 'reserva')}',
      acoes: [
        IconButton(tooltip: 'Dia anterior', onPressed: _dia > -diasPassadosAgenda ? () => setState(() => _dia--) : null, icon: const Icon(Icons.chevron_left_rounded)),
        TextButton.icon(
          onPressed: () => _escolherDia(hoje, cfg.antecedenciaDias),
          icon: const Icon(Icons.calendar_today_rounded, size: 18),
          label: Text(Fmt.dia(dia, agora)),
        ),
        IconButton(tooltip: 'Dia seguinte', onPressed: _dia < cfg.antecedenciaDias ? () => setState(() => _dia++) : null, icon: const Icon(Icons.chevron_right_rounded)),
        if (_dia != 0) TextButton(onPressed: () => setState(() => _dia = 0), child: const Text('Voltar para hoje')),
      ],
      filhos: [
        if (_dia == 0)
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(bottom: Medidas.entreCartoes),
              child: FilterChip(
                avatar: _mostrarPassadas ? null : const Icon(Icons.history_rounded, size: 18, color: Cores.marca),
                label: const Text('Mostrar horas que já passaram'),
                selected: _mostrarPassadas,
                onSelected: (v) => setState(() => _mostrarPassadas = v),
              ),
            ),
          ),
        if (dados.hasError)
          ErroAmigavel(erro: dados.error!, onTentar: () => ref.invalidate(reservasDoDiaProvider(dia)))
        else if (maquinas.isEmpty)
          const EstadoVazio(icone: Icons.local_laundry_service_rounded, titulo: 'Nenhuma máquina em uso')
        else
          CartaoBase(
            padding: const EdgeInsets.fromLTRB(12, 12, 0, 12),
            child: _Quadro(
              maquinas: maquinas,
              inicios: visiveis,
              slot: slot,
              agora: agora,
              reservas: reservas,
              fechamentos: fechamentos,
              onReserva: (r) => _detalhe(context, r),
            ),
          ),
        const SizedBox(height: Medidas.espacoM),
        const Wrap(spacing: 14, runSpacing: 6, children: [
          _Leg(Cores.reservada, 'Agendada'),
          _Leg(Cores.emUso, 'Em uso'),
          _Leg(Cores.livre, 'Concluída'),
          _Leg(Cores.problema, 'Não compareceu / precisa de ação'),
          _Leg(Cores.indisponivel, 'Fechada ou máquina parada'),
        ]),
      ],
    );
  }

  void _detalhe(BuildContext context, Reserva r) {
    final repo = ref.read(lavanderonRepositoryProvider);
    final pode = ref.read(sessaoProvider).pode(Permissoes.reservasGerenciar);
    abrirFolha<void>(
      context,
      (c) => SafeArea(
        child: Padding(
          padding: Medidas.folha,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            LinhaReserva(reserva: r, agora: repo.agoraAtual, mostrarApto: true),
            const SizedBox(height: Medidas.espacoM),
            for (final h in r.historico) Text('• $h', style: const TextStyle(color: Cores.textoSuave)),
            if (pode && (r.status == StatusReserva.agendada || r.status == StatusReserva.precisaAcao)) ...[
              const SizedBox(height: Medidas.espacoM),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: Cores.problema),
                onPressed: () async {
                  Navigator.pop(c);
                  final feito = await showDialog<bool>(context: context, builder: (_) => _JanelaCancelar(r));
                  if (feito == true && context.mounted) mostrarSucesso(context, 'Reserva cancelada e Ap ${r.aptoId} avisado.');
                },
                icon: const Icon(Icons.cancel_rounded),
                label: const Text('Cancelar reserva'),
              ),
            ],
          ]),
        ),
      ),
    );
  }
}

/// Pergunta o motivo e confirma: o apartamento recebe o texto no aviso.
class _JanelaCancelar extends ConsumerStatefulWidget {
  const _JanelaCancelar(this.r);
  final Reserva r;
  @override
  ConsumerState<_JanelaCancelar> createState() => _JanelaCancelarState();
}

class _JanelaCancelarState extends ConsumerState<_JanelaCancelar> {
  final _motivo = TextEditingController();

  @override
  void dispose() {
    _motivo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.r;
    final agora = ref.read(lavanderonRepositoryProvider).agoraAtual;
    return AlertDialog(
      scrollable: true,
      title: const Text('Cancelar esta reserva?'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextoPartes('Ap ${r.aptoId} · ${r.maquinaNome} · ${Fmt.intervalo(r.inicio, r.fim, agora)}', style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            const Text('O apartamento recebe um aviso com o motivo. Não dá para desfazer.', style: TextStyle(color: Cores.textoSuave)),
            const SizedBox(height: Medidas.espacoM),
            TextField(controller: _motivo, maxLength: 120, decoration: const InputDecoration(labelText: 'Motivo', hintText: 'Pedido do próprio morador', counterText: '')),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Voltar')),
        BotaoAcao(
          rotulo: 'Cancelar reserva',
          expandir: false,
          cor: Cores.problema,
          onPressed: () async {
            final motivo = _motivo.text.trim();
            await ref.read(lavanderonRepositoryProvider).cancelarReservaAdmin(r.id, motivo.isEmpty ? 'Cancelada pelo síndico' : motivo);
            if (context.mounted) Navigator.pop(context, true);
            return true;
          },
        ),
      ],
    );
  }
}

/// A tabela: horas fixas à esquerda e máquinas rolando de lado, com um botão
/// na borda enquanto houver mais colunas para ver.
class _Quadro extends StatefulWidget {
  const _Quadro({required this.maquinas, required this.inicios, required this.slot, required this.agora, required this.reservas, required this.fechamentos, required this.onReserva});
  final List<Maquina> maquinas;
  final List<DateTime> inicios;
  final Duration slot;
  final DateTime agora;
  final List<Reserva> reservas;
  final List<Fechamento> fechamentos;
  final void Function(Reserva) onReserva;

  /// As colunas dividem a largura do cartão; mais estreitas que isto, rolam.
  static const larguraMinima = 72.0;

  @override
  State<_Quadro> createState() => _QuadroState();
}

class _QuadroState extends State<_Quadro> {
  final _rolagem = ScrollController();
  bool _antes = false, _depois = false;
  double _larguraCelula = _Quadro.larguraMinima;

  /// Respiro à direita da última coluna.
  static const _folga = 12.0;

  /// No celular, altura para o dedo; com mouse, mais horas na tela.
  double get _alturaLinha => MediaQuery.sizeOf(context).width < Medidas.breakTablet ? Medidas.alvo + 4 : 36;
  double get _alturaTopo => 26 + MediaQuery.textScalerOf(context).scale(20);

  @override
  void initState() {
    super.initState();
    _rolagem.addListener(_conferir);
    WidgetsBinding.instance.addPostFrameCallback((_) => _conferir());
  }

  @override
  void dispose() {
    _rolagem.dispose();
    super.dispose();
  }

  void _conferir() {
    if (!mounted || !_rolagem.hasClients) return;
    final p = _rolagem.position;
    final antes = p.extentBefore > 4, depois = p.extentAfter > 4;
    if (antes != _antes || depois != _depois) {
      setState(() {
        _antes = antes;
        _depois = depois;
      });
    }
  }

  void _rolar(int sentido) {
    final p = _rolagem.position;
    final alvo = (p.pixels + sentido * p.viewportDimension * 0.8).clamp(0.0, p.maxScrollExtent);
    _rolagem.animateTo(alvo, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  }

  Reserva? _em(String maquinaId, DateTime ini, DateTime fim) {
    final dela = widget.reservas.where((r) => r.maquinaId == maquinaId && r.inicio.isBefore(fim) && r.fim.isAfter(ini));
    // Duas no mesmo horário (uma faltou, outra entrou no lugar): vale a ativa.
    return dela.firstWhereOrNull((r) => r.ativa) ?? dela.firstOrNull;
  }

  /// Por que o horário não pode ser usado (`null` = pode).
  String? _parada(Maquina m, DateTime ini, DateTime fim) {
    if (!fim.isAfter(widget.agora)) return null;
    final f = widget.fechamentos.firstWhereOrNull((f) => f.cobre(ini, fim));
    if (f != null) return 'Fechada: ${f.motivo}';
    if (m.status == StatusMaquina.disponivel) return null;
    final ate = m.indisponivelAte;
    return ate == null || ini.isBefore(ate) ? m.motivoIndisponivel ?? 'Máquina parada' : null;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        const horas = 52.0;
        // "Ap 302" cabe também com a letra do aparelho aumentada.
        final minima = math.max(_Quadro.larguraMinima, MediaQuery.textScalerOf(context).scale(46) + 8);
        final sobra = c.maxWidth - horas - _folga;
        _larguraCelula = math.max(minima, sobra / widget.maquinas.length);
        final tabela = _tabela(context, horas);
        if (minima * widget.maquinas.length <= sobra) return tabela;
        return Column(mainAxisSize: MainAxisSize.min, children: [_Setas(antes: _antes, depois: _depois, onRolar: _rolar), tabela]);
      });

  Widget _tabela(BuildContext context, double larguraHoras) {
    final colunas = NotificationListener<ScrollMetricsNotification>(
      onNotification: (_) {
        // A janela mudou de tamanho ou entraram máquinas.
        WidgetsBinding.instance.addPostFrameCallback((_) => _conferir());
        return false;
      },
      child: Scrollbar(
        controller: _rolagem,
        thumbVisibility: true,
        child: SingleChildScrollView(
          controller: _rolagem,
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.only(right: _folga, bottom: 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(
              height: _alturaTopo,
              child: Row(children: [
                for (final m in widget.maquinas)
                  SizedBox(
                    width: _larguraCelula,
                    child: Column(children: [
                      IconeTipo(m.tipo, tamanho: 18, cor: Cores.marca),
                      Text(m.nomeCurto, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
                    ]),
                  ),
              ]),
            ),
            for (final ini in widget.inicios)
              SizedBox(
                height: _alturaLinha,
                child: Row(children: [for (final m in widget.maquinas) _celula(m, ini, ini.add(widget.slot))]),
              ),
          ]),
        ),
      ),
    );
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Column(children: [
        SizedBox(height: _alturaTopo),
        for (final ini in widget.inicios)
          SizedBox(
            width: larguraHoras,
            height: _alturaLinha,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                Fmt.hora(ini),
                style: TextStyle(
                  fontWeight: ini.minute == 0 ? FontWeight.w800 : FontWeight.w600,
                  color: !ini.isAfter(widget.agora) && ini.add(widget.slot).isAfter(widget.agora) ? Cores.marca : Cores.textoSuave,
                  fontSize: 12.5,
                ),
              ),
            ),
          ),
      ]),
      Expanded(child: colunas),
    ]);
  }

  Widget _celula(Maquina m, DateTime ini, DateTime fim) {
    final r = _em(m.id, ini, fim);
    final parada = r == null ? _parada(m, ini, fim) : null;
    final cor = r == null ? Cores.borda : visualReserva(r.status).$2;
    final caixa = Container(
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: r != null ? Cores.fundoDe(cor) : (parada != null ? const Color(0xFFEDEFF3) : Colors.white),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: r == null ? Cores.borda : cor.withValues(alpha: 0.5)),
      ),
      child: r != null
          ? Text('Ap ${r.aptoId}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12, color: cor))
          : (parada != null ? const Icon(Icons.block, size: 14, color: Cores.textoFraco) : null),
    );
    return SizedBox(
      width: _larguraCelula,
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: r != null
            ? Tooltip(
                message: '${r.maquinaNome} · Ap ${r.aptoId} (${r.criadaPorNome}) · ${Fmt.horas(r.inicio, r.fim)} · ${visualReserva(r.status).$1}',
                child: InkWell(onTap: () => widget.onReserva(r), borderRadius: BorderRadius.circular(8), child: caixa),
              )
            : (parada != null ? Tooltip(message: parada, child: caixa) : caixa),
      ),
    );
  }
}

/// Setas para as máquinas que não couberam na largura. Ficam acima do quadro,
/// sem cobrir nenhuma coluna.
class _Setas extends StatelessWidget {
  const _Setas({required this.antes, required this.depois, required this.onRolar});
  final bool antes, depois;
  final ValueChanged<int> onRolar;

  Widget _seta(String dica, IconData icone, VoidCallback? onTap) => IconButton.filledTonal(tooltip: dica, onPressed: onTap, icon: Icon(icone));

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(right: 12, bottom: Medidas.espacoP),
        child: Row(children: [
          _seta('Ver as máquinas anteriores', Icons.chevron_left_rounded, antes ? () => onRolar(-1) : null),
          const Expanded(
            child: Text(
              'Deslize para ver as outras máquinas',
              textAlign: TextAlign.center,
              style: TextStyle(color: Cores.textoSuave, fontSize: 13, fontWeight: FontWeight.w700),
            ),
          ),
          _seta('Ver mais máquinas', Icons.chevron_right_rounded, depois ? () => onRolar(1) : null),
        ]),
      );
}

class _Leg extends StatelessWidget {
  const _Leg(this.cor, this.t);
  final Color cor;
  final String t;
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 14, height: 14, decoration: BoxDecoration(color: Cores.fundoDe(cor), border: Border.all(color: cor), borderRadius: BorderRadius.circular(4))),
        const SizedBox(width: 6),
        Flexible(child: Text(t, style: const TextStyle(color: Cores.textoSuave, fontWeight: FontWeight.w700, fontSize: 12.5))),
      ]);
}
