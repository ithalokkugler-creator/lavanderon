import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/texto.dart' show qtd;
import '../../dominio.dart';
import '../../tema/tema.dart';
import '../../util/fmt.dart';
import '../../widgets/base.dart';

/// Quantas reservas o fechamento cancela, antes de confirmar.
class PreviaFechamento extends ConsumerStatefulWidget {
  const PreviaFechamento({super.key, this.de, required this.ate});

  /// `null` = agora.
  final DateTime? de;

  /// `null` = até o síndico reabrir.
  final DateTime? ate;
  @override
  ConsumerState<PreviaFechamento> createState() => _PreviaFechamentoState();
}

class _PreviaFechamentoState extends ConsumerState<PreviaFechamento> {
  late Future<int> _impacto = _calcular();

  Future<int> _calcular() => ref.read(lavanderonRepositoryProvider).impactoFechamento(widget.ate, de: widget.de);

  @override
  void didUpdateWidget(PreviaFechamento velho) {
    super.didUpdateWidget(velho);
    if (velho.de != widget.de || velho.ate != widget.ate) _impacto = _calcular();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<int>(
        future: _impacto,
        builder: (_, s) => FaixaAlerta(
          cor: s.data == 0 ? Cores.livre : Cores.reservada,
          icone: s.data == 0 ? Icons.event_available_rounded : Icons.event_busy_rounded,
          titulo: switch (s.data) {
            null => 'Calculando impacto…',
            0 => 'Nenhuma reserva será cancelada',
            final n => '${qtd(n, 'reserva será cancelada', 'reservas serão canceladas')} sem penalidade',
          },
          texto: 'Quem estiver usando uma máquina termina o ciclo normalmente. Cada apartamento com reserva cancelada é avisado.',
        ),
      );
}

/// Janela "Marcar fechamento": quando começa, quando termina e por quê.
Future<void> marcarFechamento(BuildContext context, WidgetRef ref) => showDialog<void>(
      context: context,
      builder: (_) => _MarcarFechamento(
        onPronto: (n, semComunicado) => mostrarSucesso(
          context,
          'Fechamento marcado. ${n == 0 ? 'Nenhuma reserva foi cancelada.' : '${qtd(n, 'reserva cancelada', 'reservas canceladas')} e moradores avisados.'}'
          '${semComunicado ? ' O comunicado não saiu: publique em Comunicados.' : ''}',
        ),
      ),
    );

class _MarcarFechamento extends ConsumerStatefulWidget {
  const _MarcarFechamento({required this.onPronto});
  final void Function(int canceladas, bool semComunicado) onPronto;
  @override
  ConsumerState<_MarcarFechamento> createState() => _MarcarFechamentoState();
}

class _MarcarFechamentoState extends ConsumerState<_MarcarFechamento> {
  final _motivo = TextEditingController();
  late final DateTime _agora = ref.read(lavanderonRepositoryProvider).agoraAtual;
  late DateTime _inicio = dataComo(_agora, _agora.year, _agora.month, _agora.day + 1, 8);
  late DateTime _fim = dataComo(_agora, _agora.year, _agora.month, _agora.day + 1, 12);
  bool _comunicado = false;

  @override
  void dispose() {
    _motivo.dispose();
    super.dispose();
  }

  /// Muda o início levando o fim junto (a duração continua a mesma).
  void _mudarInicio(DateTime d) => setState(() {
        final duracao = _fim.difference(_inicio);
        _inicio = d;
        _fim = d.add(duracao);
      });

  Future<DateTime?> _escolherDia(DateTime atual) async {
    final d = await showDatePicker(
      context: context,
      initialDate: DateTime(atual.year, atual.month, atual.day),
      firstDate: DateTime(_agora.year, _agora.month, _agora.day),
      lastDate: DateTime(_agora.year + 1, _agora.month, _agora.day),
    );
    return d == null ? null : dataComo(_agora, d.year, d.month, d.day, atual.hour, atual.minute);
  }

  Future<DateTime?> _escolherHora(DateTime atual) async {
    final h = await showTimePicker(context: context, initialTime: TimeOfDay(hour: atual.hour, minute: atual.minute));
    return h == null ? null : dataComo(_agora, atual.year, atual.month, atual.day, h.hour, h.minute);
  }

  String? get _problema {
    if (!_inicio.isAfter(_agora)) return 'O início precisa ser depois de agora. Para fechar já, use "Fechar agora".';
    if (!_fim.isAfter(_inicio)) return 'O fim precisa ser depois do início.';
    return null;
  }

  Widget _quando(String rotulo, DateTime valor, void Function(DateTime) mudar) => Padding(
        padding: const EdgeInsets.only(bottom: Medidas.entreCartoes),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(rotulo, style: const TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(
              flex: 3,
              child: OutlinedButton.icon(
                onPressed: () async {
                  final d = await _escolherDia(valor);
                  if (d != null && mounted) mudar(d);
                },
                icon: const Icon(Icons.calendar_today_rounded, size: 18),
                label: Text(Fmt.dia(valor, _agora), maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ),
            const SizedBox(width: Medidas.espacoP),
            Expanded(
              flex: 2,
              child: OutlinedButton(
                onPressed: () async {
                  final d = await _escolherHora(valor);
                  if (d != null && mounted) mudar(d);
                },
                child: Text(Fmt.hora(valor)),
              ),
            ),
          ]),
        ]),
      );

  Future<bool> _salvar() async {
    final problema = _problema;
    if (problema != null) throw AppErro('NAO_PERMITIDO', problema);
    final motivo = _motivo.text.trim();
    if (motivo.isEmpty) throw const AppErro('NAO_PERMITIDO', 'Escreva o motivo: ele aparece para os moradores.');
    final repo = ref.read(lavanderonRepositoryProvider);
    final n = await repo.programarFechamento(motivo: motivo, inicio: _inicio, fim: _fim);
    var falhou = false;
    if (_comunicado) {
      try {
        // "Informativo" não manda aviso: quem perdeu a reserva já recebeu um.
        await repo.publicarNoticia(
          titulo: 'Lavanderia fechada: $motivo',
          corpo: 'A lavanderia fecha de ${Fmt.dataLonga(_inicio)}, ${Fmt.hora(_inicio)}, até ${Fmt.dataLonga(_fim)}, ${Fmt.hora(_fim)}.\n\n'
              'Motivo: $motivo.\n\n'
              'As reservas nesse período foram canceladas sem penalidade. Você pode reservar outro horário.',
          prioridade: PrioridadeNoticia.informativo,
        );
      } catch (_) {
        // O fechamento já está marcado: não deixa a pessoa marcar de novo.
        falhou = true;
      }
    }
    if (mounted) Navigator.pop(context);
    widget.onPronto(n, falhou);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final podePublicar = ref.watch(sessaoProvider).pode(Permissoes.comunicadosPublicar);
    final problema = _problema;
    return AlertDialog(
      scrollable: true,
      title: const Text('Marcar fechamento'),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const SizedBox(height: 6),
            TextField(
              controller: _motivo,
              maxLength: 80,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Motivo (todos veem)', hintText: 'Dedetização', counterText: ''),
            ),
            const SizedBox(height: Medidas.espacoM),
            _quando('Começa', _inicio, _mudarInicio),
            _quando('Termina', _fim, (d) => setState(() => _fim = d)),
            const SizedBox(height: 4),
            if (problema != null)
              FaixaAlerta(cor: Cores.problema, icone: Icons.error_outline_rounded, titulo: problema)
            else
              PreviaFechamento(de: _inicio, ate: _fim),
            if (podePublicar)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _comunicado,
                onChanged: (v) => setState(() => _comunicado = v ?? false),
                title: const Text('Publicar também um comunicado', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text('Aparece em Notícias, sem mandar outro aviso.'),
              ),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Voltar')),
        BotaoAcao(rotulo: 'Marcar fechamento', expandir: false, onPressed: problema == null ? _salvar : null),
      ],
    );
  }
}

/// Fechamentos marcados que ainda não começaram (some quando não há nenhum).
class ProximosFechamentos extends ConsumerWidget {
  const ProximosFechamentos({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lista = ref.watch(fechamentosProgramadosProvider).value ?? const <Fechamento>[];
    if (lista.isEmpty) return const SizedBox.shrink();
    final agora = ref.horaDaTela();
    final pode = ref.watch(sessaoProvider).pode(Permissoes.lavanderiaAbrirFechar);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: CartaoBase(
        padding: const EdgeInsets.fromLTRB(18, 14, 10, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Próximos fechamentos', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          for (final f in lista)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(children: [
                const Icon(Icons.event_busy_rounded, color: Cores.indisponivel),
                const SizedBox(width: Medidas.espacoM),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(Fmt.periodo(f.inicio, f.fim, agora), style: const TextStyle(fontWeight: FontWeight.w800)),
                    Text(f.motivo, style: const TextStyle(color: Cores.textoSuave)),
                  ]),
                ),
                if (pode) TextButton(onPressed: () => _cancelar(context, ref, f, agora), child: const Text('Cancelar')),
              ]),
            ),
        ]),
      ),
    );
  }

  Future<void> _cancelar(BuildContext context, WidgetRef ref, Fechamento f, DateTime agora) async {
    final ok = await confirmar(
      context,
      titulo: 'Cancelar este fechamento?',
      texto: '${f.motivo}: ${Fmt.periodo(f.inicio, f.fim, agora)}.\n\nOs horários voltam a ficar livres e quem perdeu a reserva é avisado para reservar de novo. Se você publicou um comunicado sobre isso, atualize em Comunicados.',
      sim: 'Cancelar fechamento',
      perigo: true,
    );
    if (!ok) return;
    try {
      await ref.read(lavanderonRepositoryProvider).cancelarFechamento(f.id);
      if (context.mounted) mostrarSucesso(context, 'Fechamento cancelado. A lavanderia abre normalmente.');
    } catch (e) {
      if (context.mounted) mostrarErro(context, e);
    }
  }
}
