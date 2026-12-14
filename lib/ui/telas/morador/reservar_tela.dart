import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/formatos.dart' show mesmoDia;
import '../../../core/texto.dart' show qtd;
import '../../../domain/uso_limites.dart';
import '../../dominio.dart';
import '../../estado.dart';
import '../../fluxos/agenda.dart';
import '../../fluxos/fluxos.dart';
import '../../tema/tema.dart';
import '../../util/fmt.dart';
import '../../util/navegacao.dart';
import '../../widgets/base.dart';
import '../../widgets/maquina_widgets.dart';
import 'shell_morador.dart';

/// Reservar em 3 toques: dia → tipo → horário (seção 6.4). Reutilizado no tablet.
class ReservarTela extends ConsumerWidget {
  const ReservarTela({super.key, this.tipoInicial});
  final TipoMaquina? tipoInicial;
  @override
  Widget build(BuildContext context, WidgetRef ref) => PaginaMorador(
        titulo: 'Reservar',
        subtitulo: 'Escolha o dia, o tipo e o horário',
        filhos: [GradeReserva(tipoInicial: tipoInicial, aoReservar: (r) => abrirTela(context, '/m/reserva/${r.id}'))],
      );
}

class GradeReserva extends ConsumerStatefulWidget {
  const GradeReserva({super.key, this.tipoInicial, this.aoReservar, this.grande = false});
  final TipoMaquina? tipoInicial;
  final void Function(Reserva)? aoReservar;
  final bool grande;
  @override
  ConsumerState<GradeReserva> createState() => _GradeReservaState();
}

/// Ciclo escolhido: nome do programa (null = tempo livre) e minutos.
typedef Ciclo = (String?, int);

class _GradeReservaState extends ConsumerState<GradeReserva> {
  int _diaIdx = 0;
  late _Opcao _op = widget.tipoInicial == TipoMaquina.secadora ? _Opcao.secar : _Opcao.lavar;
  TipoMaquina get _tipo => _op == _Opcao.secar ? TipoMaquina.secadora : TipoMaquina.lavadora;
  final _rolagem = <String, GlobalKey>{};
  Ciclo? _cicloLav, _cicloSec;

  static const _periodos = [('Madrugada', 0, Icons.bedtime_rounded), ('Manhã', 6, Icons.wb_twilight_rounded), ('Tarde', 12, Icons.wb_sunny_rounded), ('Noite', 18, Icons.nights_stay_rounded)];

  static Ciclo _padrao(ConfigRegras? cfg, TipoMaquina t) {
    final p = cfg?.programaPadrao(t);
    return p == null ? (null, t == TipoMaquina.lavadora ? 45 : 60) : (p.nome, p.minutos);
  }

  /// Grade de hoje + amanhã, para reservas que passam da meia-noite.
  static List<SlotGrade> _seq(WidgetRef ref, DateTime dia, TipoMaquina t) => [
        ...?ref.watch(gradeProvider((dia, t))).value,
        ...?ref.watch(gradeProvider((dia.add(const Duration(days: 1)), t))).value,
      ];

  /// [n] horários seguidos a partir de [inicio]: cada máquina conta como
  /// livre só se estiver livre em todos eles.
  static SlotGrade? _periodo(List<SlotGrade> seq, DateTime inicio, int n) {
    final i = seq.indexWhere((s) => s.inicio == inicio);
    if (i < 0 || i + n > seq.length) return null;
    final partes = seq.sublist(i, i + n);
    final base = partes.first;
    final maquinas = [
      for (final m in base.maquinas)
        SlotMaquina(
          maquinaId: m.maquinaId,
          nome: m.nome,
          livre: partes.every((p) => p.maquinas.any((x) => x.maquinaId == m.maquinaId && x.livre)),
          aptoReserva: m.aptoReserva,
          motivoIndisponivel: m.motivoIndisponivel,
        ),
    ];
    return SlotGrade(
      inicio: base.inicio,
      fim: partes.last.fim,
      tipo: base.tipo,
      livres: maquinas.where((m) => m.livre).length,
      total: base.total,
      passado: base.passado,
      // Basta a lavanderia fechar no meio do ciclo para não dar tempo.
      fechado: partes.any((p) => p.fechado),
      maquinas: maquinas,
    );
  }

  @override
  Widget build(BuildContext context) {
    final agora = ref.horaDaTela();
    final cfg = ref.watch(configProvider).value;
    final dias = cfg?.antecedenciaDias ?? 7;
    final hoje = dataComo(agora, agora.year, agora.month, agora.day);
    final dia = hoje.add(Duration(days: _diaIdx));
    final grade = ref.watch(gradeProvider((dia, _tipo)));
    final ctx = ref.watch(contextoAcaoProvider);
    final ativo = ref.watch(aptoAtivoProvider);
    final cicloLav = _cicloLav ?? _padrao(cfg, TipoMaquina.lavadora);
    final cicloSec = _cicloSec ?? _padrao(cfg, TipoMaquina.secadora);
    final ciclo = _tipo == TipoMaquina.lavadora ? cicloLav : cicloSec;
    int horarios(Ciclo c) => cfg?.horariosPara(c.$2) ?? 1;
    final seqTipo = _seq(ref, dia, _tipo);
    final seqSec = _tipo == TipoMaquina.lavadora ? _seq(ref, dia, TipoMaquina.secadora) : const <SlotGrade>[];
    // Secagem logo depois do fim da lavagem.
    SlotGrade? secagemApos(SlotGrade lav) => _periodo(seqSec, lav.fim, horarios(cicloSec));
    int secadorasApos(SlotGrade lav) {
      final x = secagemApos(lav);
      return x == null || x.passado || x.fechado ? 0 : x.livres;
    }

    final max = cfg?.duracaoMaxMin ?? 150;
    final doApto = ctx == null ? const <Reserva>[] : (ref.watch(reservasDoAptoProvider(ctx.aptoId)).value ?? const <Reserva>[]);
    // Reserva do próprio apartamento neste horário (do tipo mostrado).
    Reserva? minhaEm(SlotGrade s) => doApto
        .where((r) => r.tipo == _tipo && r.ativa && r.inicio.isBefore(s.fim) && r.fim.isAfter(s.inicio))
        .firstOrNull;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (!ativo) const Padding(padding: EdgeInsets.only(bottom: 12), child: FaixaAlerta(cor: Cores.problema, icone: Icons.block_rounded, titulo: 'Reservas indisponíveis', texto: 'A lavanderia não está ativa para o seu apartamento.')),
      SizedBox(
        height: 24 + MediaQuery.textScalerOf(context).scale(36),
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          // Os dias seguem até a borda da tela: dá para ver que há mais.
          clipBehavior: Clip.none,
          itemCount: dias,
          separatorBuilder: (_, _) => const SizedBox(width: Medidas.espacoP),
          itemBuilder: (_, i) {
            final d = hoje.add(Duration(days: i));
            final sel = i == _diaIdx;
            return _ChipDia(rotulo: i == 0 ? 'Hoje' : (i == 1 ? 'Amanhã' : Fmt.dataCurta(d).split(',').first), sub: '${d.day}/${d.month}', selecionado: sel, onTap: () => setState(() => _diaIdx = i));
          },
        ),
      ),
      const SizedBox(height: Medidas.espacoP),
      SegmentedButton<_Opcao>(
        showSelectedIcon: false,
        segments: [
          for (final o in _Opcao.values)
            ButtonSegment(
              value: o,
              label: FittedBox(fit: BoxFit.scaleDown, child: Text(o.rotulo, maxLines: 1)),
              icon: MediaQuery.sizeOf(context).width < 460 && o == _Opcao.combo ? null : (o.tipo == null ? const Icon(Icons.auto_awesome_rounded) : IconeTipo(o.tipo!)),
            ),
        ],
        selected: {_op},
        onSelectionChanged: (s) => setState(() => _op = s.first),
      ),
      const SizedBox(height: Medidas.espacoP),
      if (_op != _Opcao.secar)
        SeletorCiclo(
          rotulo: _op == _Opcao.combo ? 'Tempo da lavagem' : 'Quanto tempo vai lavar?',
          tipo: TipoMaquina.lavadora,
          programas: cfg?.programas[TipoMaquina.lavadora] ?? const [],
          atual: cicloLav,
          maxMin: max,
          onChanged: (c) => setState(() => _cicloLav = c),
        ),
      if (_op != _Opcao.lavar) ...[
        if (_op == _Opcao.combo) const SizedBox(height: Medidas.espacoP),
        SeletorCiclo(
          rotulo: _op == _Opcao.combo ? 'Tempo da secagem' : 'Quanto tempo vai secar?',
          tipo: TipoMaquina.secadora,
          programas: cfg?.programas[TipoMaquina.secadora] ?? const [],
          atual: cicloSec,
          maxMin: max,
          onChanged: (c) => setState(() => _cicloSec = c),
        ),
      ],
      // Só o que muda a escolha: um ciclo comum cabe no próprio horário.
      if (_op == _Opcao.combo || horarios(ciclo) > 1)
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(
            _op == _Opcao.combo ? 'A secadora fica reservada a partir do horário em que a lavagem termina.' : 'Esse ciclo ocupa ${horarios(ciclo)} horários seguidos da máquina.',
            style: const TextStyle(color: Cores.textoSuave, fontWeight: FontWeight.w700, fontSize: 13),
          ),
        ),
      if (ctx != null && cfg != null && ativo)
        _UsoDosLimites(reservas: doApto, aptoId: ctx.aptoId, cfg: cfg, dia: dia, agora: agora, tipos: [
          if (_op != _Opcao.secar) TipoMaquina.lavadora,
          if (_op != _Opcao.lavar) TipoMaquina.secadora,
        ]),
      const SizedBox(height: Medidas.espacoM),
      grade.when(
        loading: () => const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())),
        error: (e, _) => ErroAmigavel(erro: e, titulo: 'Não deu para carregar os horários', onTentar: () => ref.invalidate(gradeProvider((dia, _tipo)))),
        data: (slots) {
          // Horários que já terminaram não aparecem. O horário em andamento vira o cartão "Agora".
          final futuros = slots.where((s) => s.fim.isAfter(agora)).toList();
          final atual = futuros.where((s) => !s.inicio.isAfter(agora)).firstOrNull;
          // Cada horário vira o período inteiro do ciclo escolhido.
          final proximos = [
            for (final s in futuros.where((s) => s.inicio.isAfter(agora)))
              _periodo(seqTipo, s.inicio, horarios(ciclo)) ??
                  SlotGrade(inicio: s.inicio, fim: s.fim, tipo: s.tipo, livres: 0, total: s.total, passado: s.passado, fechado: s.fechado),
          ];
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (atual != null) _CartaoAgora(slot: atual, tipo: _tipo, agora: agora, minutos: ciclo.$2, habilitado: ctx != null && ativo),
            if (proximos.isEmpty)
              EstadoVazio(
                icone: Icons.event_busy_rounded,
                titulo: 'Não há mais horários neste dia',
                texto: 'Escolha o dia seguinte para ver os próximos horários.',
                acao: _diaIdx < dias - 1 ? 'Ver o próximo dia' : null,
                onAcao: () => setState(() => _diaIdx++),
              ),
            for (final (nome, h0, ic) in _periodos)
              if (proximos.any((s) => s.inicio.hour >= h0 && s.inicio.hour < h0 + 6)) ...[
                _CabecalhoPeriodo(nome: nome, icone: ic, key: _rolagem.putIfAbsent(nome, GlobalKey.new)),
                LayoutBuilder(builder: (context, c) {
                  final cols = c.maxWidth >= 900 ? 3 : (c.maxWidth >= 560 ? 2 : 1);
                  final lista = proximos.where((s) => s.inicio.hour >= h0 && s.inicio.hour < h0 + 6).toList();
                  return Wrap(spacing: 10, runSpacing: 10, children: [
                    for (final s in lista)
                      SizedBox(
                        width: (c.maxWidth - (cols - 1) * 10) / cols,
                        child: _op == _Opcao.combo
                            ? _CelulaCombo(
                                slot: s,
                                secadoras: secadorasApos(s),
                                secagemFechada: secagemApos(s)?.fechado ?? false,
                                minha: minhaEm(s),
                                grande: widget.grande,
                                habilitado: ctx != null && ativo,
                                onTap: () => _confirmar(s, ctx!, cfg, ciclo: cicloLav, cicloSec: cicloSec, secagem: secagemApos(s), comboObrigatorio: true),
                              )
                            : _CelulaSlot(
                                slot: s,
                                minha: minhaEm(s),
                                grande: widget.grande,
                                habilitado: ctx != null && ativo,
                                onTap: () => _confirmar(s, ctx!, cfg, ciclo: ciclo, cicloSec: cicloSec, secagem: _tipo == TipoMaquina.lavadora ? secagemApos(s) : null),
                              ),
                      ),
                  ]);
                }),
              ],
          ]);
        },
      ),
    ]);
  }

  /// Confirmação da reserva. Para lavagem, oferece "Secar logo depois" (combo,
  /// RN-24) já marcado quando há secadora livre quando a lavagem terminar.
  Future<void> _confirmar(SlotGrade s, ContextoAcao ctx, ConfigRegras? cfg,
      {required Ciclo ciclo, required Ciclo cicloSec, SlotGrade? secagem, bool comboObrigatorio = false}) async {
    String? escolhida, secadora;
    List<SlotMaquina> livresDe(SlotGrade? g) => g == null || g.passado || g.fechado ? const [] : g.maquinas.where((m) => m.livre).toList();
    var combo = comboObrigatorio || livresDe(secagem).isNotEmpty;
    final agora = ref.read(lavanderonRepositoryProvider).agoraAtual;
    final toler = cfg?.toleranciaMin ?? 15;
    final antes = cfg?.confirmarAntesMin ?? 10;
    String txtCiclo(Ciclo c) => '${c.$1 != null ? '${c.$1}, ' : ''}${Fmt.minutos(c.$2)}';
    final r = await abrirFolha<(Reserva, Reserva?)>(
      context,
      (c) => StatefulBuilder(builder: (c, set) => Consumer(builder: (c, ref, _) {
        // Com a folha aberta outra pessoa pode reservar: a lista acompanha.
        List<SlotMaquina> livresAgora(SlotGrade? g) {
          if (g == null) return const [];
          final dia = dataComo(g.inicio, g.inicio.year, g.inicio.month, g.inicio.day);
          final n = g.fim.difference(g.inicio).inMinutes ~/ (cfg?.slotMin ?? 60);
          return livresDe(_periodo(_seq(ref, dia, g.tipo), g.inicio, n) ?? g);
        }

        final livres = livresAgora(s), secLivres = livresAgora(secagem);
        final acabou = livres.isEmpty;
        final podeCombo = s.tipo == TipoMaquina.lavadora && secLivres.isNotEmpty;
        final fazendoCombo = combo && podeCombo;
        // Com uma só livre não há o que escolher: vai a que está na tela.
        String? qual(List<SlotMaquina> lista, String? valor) => lista.length == 1 ? lista.single.maquinaId : valor;
        Widget escolha(String titulo, String? valor, List<SlotMaquina> lista, ValueChanged<String?> mudar) => lista.length == 1
            ? LinhaInfo(Icons.check_circle_rounded, '${lista.single.nome}, a única livre nesse horário', cor: Cores.livre)
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const SizedBox(height: Medidas.espacoM),
              Text(titulo, style: const TextStyle(fontWeight: FontWeight.w800)),
              RadioGroup<String?>(
                groupValue: valor,
                onChanged: (v) => set(() => mudar(v)),
                child: Column(children: [
                  const RadioListTile<String?>(value: null, title: Text('Qualquer uma', style: TextStyle(fontWeight: FontWeight.w800)), subtitle: Text('Escolhemos a menos usada no mês')),
                  for (final m in lista) RadioListTile<String?>(value: m.maquinaId, title: Text(m.nome)),
                ]),
              ),
            ]);
        return FolhaComRodape(
          rodape: BotaoAcao(
            rotulo: fazendoCombo ? 'Reservar lavar + secar' : (combo ? 'Reservar só a lavagem' : 'Confirmar'),
            icone: Icons.check_rounded,
            onPressed: acabou ? null : () async {
              if (!mounted) return false;
              exigirMesmaPessoa(ref, ctx);
              final repo = ref.read(lavanderonRepositoryProvider);
              if (fazendoCombo) {
                final (lav, sec) = await repo.reservarCombo(
                  quem: ctx.quem,
                  inicioLavagem: s.inicio,
                  lavadoraId: qual(livres, escolhida),
                  secadoraId: qual(secLivres, secadora),
                  origem: ctx.origem,
                  duracaoLavagemMin: ciclo.$2,
                  programaLavagem: ciclo.$1,
                  duracaoSecagemMin: cicloSec.$2,
                  programaSecagem: cicloSec.$1,
                );
                if (c.mounted) Navigator.pop(c, (lav, sec));
              } else {
                final res = await repo.reservar(quem: ctx.quem, inicio: s.inicio, tipo: s.tipo, maquinaId: qual(livres, escolhida), origem: ctx.origem, duracaoMin: ciclo.$2, programa: ciclo.$1);
                if (c.mounted) Navigator.pop(c, (res, null));
              }
              return true;
            },
          ),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(fazendoCombo ? 'Confirmar lavar + secar' : 'Confirmar reserva', style: Theme.of(c).textTheme.titleLarge),
            const SizedBox(height: 6),
            LinhaInfo.maquina(s.tipo, '${verboTipo(s.tipo)} · ${Fmt.intervalo(s.inicio, s.fim, agora)} · ${txtCiclo(ciclo)}'),
            if (fazendoCombo) LinhaInfo.maquina(TipoMaquina.secadora, 'Secar · ${Fmt.horas(secagem!.inicio, secagem.fim)} · ${txtCiclo(cicloSec)}'),
            if (acabou)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: FaixaAlerta(cor: Cores.reservada, icone: Icons.info_outline_rounded, titulo: 'Esse horário não está mais livre', texto: 'Ele foi ocupado ou fechado agora há pouco. Volte e escolha outro horário.'),
              )
            else if (combo && !podeCombo)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: FaixaAlerta(cor: Cores.reservada, icone: Icons.info_outline_rounded, titulo: 'Sem secadora livre quando a lavagem termina', texto: 'Dá para reservar só a lavagem, escolher um tempo de secagem menor ou outro horário.'),
              ),
            if (podeCombo && !comboObrigatorio) ...[
              const SizedBox(height: 10),
              CartaoBase(
                raio: Medidas.raioMedio,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                cor: combo ? Cores.fundoDe(Cores.agua) : Colors.white,
                corBorda: combo ? Cores.agua : null,
                child: CheckboxListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                  value: combo,
                  onChanged: (v) => set(() => combo = v ?? false),
                  secondary: const IconeTipo(TipoMaquina.secadora, cor: Cores.aguaEscura),
                  title: TextoPartes('Secar logo depois · ${Fmt.horas(secagem!.inicio, secagem.fim)}', style: const TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: TextoPartes('${qtd(secLivres.length, 'secadora livre', 'secadoras livres')} · ${txtCiclo(cicloSec)}'),
                ),
              ),
            ],
            if (!acabou) escolha(fazendoCombo ? 'Qual lavadora?' : 'Qual máquina?', escolhida, livres, (v) => escolhida = v),
            if (fazendoCombo && !acabou) escolha('Qual secadora?', secadora, secLivres, (v) => secadora = v),
            const SizedBox(height: Medidas.espacoP),
            FaixaAlerta(
              cor: Cores.marca,
              icone: Icons.timer_outlined,
              titulo: 'Confirme o uso até ${Fmt.hora(s.inicio.add(Duration(minutes: toler)))}',
              texto: 'Dá para confirmar a partir das ${Fmt.hora(s.inicio.subtract(Duration(minutes: antes)))}. Sem confirmação em até $toler min depois do início, a reserva é perdida e a máquina liberada.',
            ),
          ]),
        );
      })),
      rola: false,
    );
    if (r == null || !mounted) return;
    final (principal, secagemFeita) = r;
    final container = ProviderScope.containerOf(context, listen: false);
    mostrarSucesso(
      context,
      // No tablet da parede a agenda seria a do tablet, não a da pessoa.
      acao: ctx.origem == OrigemAcao.app ? 'Pôr na agenda' : null,
      onAcao: () => adicionarAAgenda(container, principal),
      secagemFeita == null
          ? 'Reservado! ${principal.maquinaNome}, ${Fmt.intervalo(principal.inicio, principal.fim, agora)}. Confirme o uso até ${Fmt.hora(principal.inicio.add(Duration(minutes: toler)))}.'
          : 'Reservado${mesmoDia(principal.inicio, agora) ? '' : ' para ${Fmt.dia(principal.inicio, agora).toLowerCase()}'}! ${principal.maquinaNome} às ${Fmt.hora(principal.inicio)} e ${secagemFeita.maquinaNome} às ${Fmt.hora(secagemFeita.inicio)}.',
    );
    widget.aoReservar?.call(principal);
  }
}

/// Escolha do tempo do ciclo: os programas do síndico + "Outro tempo".
class SeletorCiclo extends StatelessWidget {
  const SeletorCiclo({super.key, required this.rotulo, required this.tipo, required this.programas, required this.atual, required this.maxMin, required this.onChanged});
  final String rotulo;
  final TipoMaquina tipo;
  final List<Programa> programas;
  final Ciclo atual;
  final int maxMin;
  final ValueChanged<Ciclo> onChanged;

  @override
  Widget build(BuildContext context) {
    final ehPrograma = programas.any((p) => p.nome == atual.$1 && p.minutos == atual.$2);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        IconeTipo(tipo, tamanho: 18, cor: Cores.marca),
        const SizedBox(width: Medidas.espacoP),
        Expanded(child: Text(rotulo, style: const TextStyle(fontWeight: FontWeight.w800))),
      ]),
      const SizedBox(height: 2),
      GrupoChips(children: [
        for (final p in programas)
          ChoiceChip(
            label: Text('${p.nome} · ${Fmt.minutos(p.minutos)}'),
            selected: ehPrograma && atual.$1 == p.nome,
            onSelected: (_) => onChanged((p.nome, p.minutos)),
          ),
        ChoiceChip(
          showCheckmark: false, avatar: Icon(Icons.tune_rounded, size: 18, color: !ehPrograma ? Colors.white : Cores.marca),
          label: Text(ehPrograma ? 'Outro tempo' : 'Outro · ${Fmt.minutos(atual.$2)}'),
          selected: !ehPrograma,
          onSelected: (_) async {
            final m = await pedirMinutos(context, titulo: 'Quanto tempo o ciclo leva?', inicial: atual.$2, max: maxMin);
            if (m != null) onChanged((null, m));
          },
        ),
      ]),
    ]);
  }
}

/// Diálogo com − / + de 5 em 5 minutos.
Future<int?> pedirMinutos(BuildContext context, {required String titulo, required int inicial, int min = 5, required int max, int passo = 5, String? nota}) {
  var v = inicial.clamp(min, max);
  return showDialog<int>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        scrollable: true,
        title: Text(titulo),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            IconButton.filledTonal(tooltip: 'Menos ${Fmt.minutos(passo)}', onPressed: v > min ? () => set(() => v = (v - passo).clamp(min, max)) : null, icon: const Icon(Icons.remove)),
            Flexible(child: SizedBox(width: 130, child: Text(Fmt.minutos(v), textAlign: TextAlign.center, style: Theme.of(c).textTheme.headlineSmall))),
            IconButton.filledTonal(tooltip: 'Mais ${Fmt.minutos(passo)}', onPressed: v < max ? () => set(() => v = (v + passo).clamp(min, max)) : null, icon: const Icon(Icons.add)),
          ]),
          const SizedBox(height: 10),
          Text(nota ?? 'Máximo por reserva: ${Fmt.minutos(max)} (definido pelo síndico).', textAlign: TextAlign.center, style: const TextStyle(color: Cores.textoSuave, fontSize: 13)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(c, v), child: const Text('Usar esse tempo')),
        ],
      ),
    ),
  );
}

enum _Opcao {
  lavar('Lavar', TipoMaquina.lavadora),
  secar('Secar', TipoMaquina.secadora),
  combo('Lavar + Secar', null);

  const _Opcao(this.rotulo, this.tipo);
  final String rotulo;
  final TipoMaquina? tipo;
}

/// Célula do combo: lavar às H → secar às H+1.
class _CelulaCombo extends StatelessWidget {
  const _CelulaCombo({required this.slot, required this.secadoras, required this.onTap, required this.habilitado, this.secagemFechada = false, this.minha, this.grande = false});
  final SlotGrade slot;
  final int secadoras;
  final bool secagemFechada;
  final Reserva? minha;
  final VoidCallback onTap;
  final bool habilitado, grande;
  @override
  Widget build(BuildContext context) {
    final fechada = slot.fechado || secagemFechada;
    final ok = slot.livres > 0 && secadoras > 0 && !fechada;
    final cor = ok ? Cores.livre : (fechada ? Cores.textoSuave : (slot.livres > 0 ? Cores.reservada : Cores.problema));
    final status = ok ? 'Disponível' : (fechada ? 'Fechada' : (slot.livres == 0 ? 'Sem lavadora' : 'Sem secadora'));
    return Opacity(
      opacity: ok ? 1 : 0.7,
      child: CartaoBase(
        onTap: habilitado && slot.livres > 0 && !slot.fechado ? onTap : null,
        raio: Medidas.raioMedio,
        corBorda: minha == null ? null : Cores.marca,
        padding: EdgeInsets.symmetric(horizontal: 14, vertical: grande ? 16 : 12),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 6, children: [
                const Icon(Icons.local_laundry_service_rounded, size: 18, color: Cores.marca),
                Text(Fmt.hora(slot.inicio), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15.5)),
                const Icon(Icons.arrow_forward_rounded, size: 16, color: Cores.textoSuave),
                const IconeTipo(TipoMaquina.secadora, tamanho: 18, cor: Cores.aguaEscura),
                Text(Fmt.hora(slot.fim), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15.5)),
              ]),
              const SizedBox(height: 2),
              TextoPartes('${qtd(slot.livres, 'lavadora')} · ${qtd(secadoras, 'secadora')}', style: const TextStyle(color: Cores.textoSuave, fontSize: 12.5, fontWeight: FontWeight.w600)),
              if (minha != null) _SuaReserva(minha!, slot),
            ]),
          ),
          Text(status, style: TextStyle(color: cor, fontWeight: FontWeight.w800)),
          if (habilitado && slot.livres > 0 && !slot.fechado) const Icon(Icons.chevron_right, color: Cores.textoSuave),
        ]),
      ),
    );
  }
}

/// Horário em andamento: não dá para reservar, só usar agora uma máquina livre.
class _CartaoAgora extends ConsumerWidget {
  const _CartaoAgora({required this.slot, required this.tipo, required this.agora, required this.minutos, required this.habilitado});
  final SlotGrade slot;
  final TipoMaquina tipo;
  final DateTime agora;

  /// Ciclo escolhido no alto da tela.
  final int minutos;
  final bool habilitado;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final livres = maquinasLivresAgora(ref.watch(maquinasProvider).value ?? const <Maquina>[], tipo);
    final ctx = ref.watch(contextoAcaoProvider);
    final cor = livres.isEmpty ? Cores.textoSuave : Cores.livre;
    final selo = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(color: cor, borderRadius: BorderRadius.circular(10)),
      child: const Text('AGORA', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, letterSpacing: 1)),
    );
    final horario = TextoPartes(Fmt.horas(slot.inicio, slot.fim), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16));
    // "Livre agora" não basta: o ciclo pode não caber antes da próxima reserva.
    final termina = agora.add(Duration(minutes: minutos));
    final cabem = livres.where((m) => m.livreDireto(termina)).length;
    final ciclo = Fmt.minutos(minutos);
    final texto = Text(
      livres.isEmpty
          ? 'Nenhuma ${nomeTipo(tipo).toLowerCase()} livre neste momento.'
          : '${qtd(livres.length, 'livre')} agora${cabem == livres.length ? ': é só chegar e usar. O ciclo de $ciclo termina às ${Fmt.hora(termina)}.' : cabem == 0 ? ', mas sem tempo para $ciclo antes da próxima reserva. Escolha um ciclo mais curto.' : ', $cabem com tempo para o ciclo de $ciclo.'}',
      style: const TextStyle(color: Cores.textoSuave, fontWeight: FontWeight.w600, fontSize: 13.5),
    );
    final botao = livres.isNotEmpty && habilitado && ctx != null
        ? FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: Cores.livre),
            onPressed: () async {
              final m = await escolherMaquinaLivre(context, ref, tipo);
              if (m != null && context.mounted) await fluxoUsarAgora(context, ref, m, ctx);
            },
            icon: const Icon(Icons.play_arrow_rounded),
            label: const Text('Usar agora'),
          )
        : null;

    return CartaoBase(
      corBorda: cor.withValues(alpha: 0.5),
      cor: Cores.fundoDe(cor),
      padding: const EdgeInsets.all(14),
      child: LayoutBuilder(builder: (context, c) {
        // Celular: empilhado (selo + horário, texto, botão largo). Tela larga: em linha.
        if (c.maxWidth < 520) {
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [selo, const SizedBox(width: Medidas.espacoM), Flexible(child: horario)]),
            const SizedBox(height: 6),
            texto,
            if (botao != null) ...[const SizedBox(height: 10), botao],
          ]);
        }
        return Row(children: [
          selo,
          const SizedBox(width: Medidas.espacoM),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [horario, texto])),
          if (botao != null) ...[const SizedBox(width: 10), botao],
        ]);
      }),
    );
  }
}

class _ChipDia extends StatelessWidget {
  const _ChipDia({required this.rotulo, required this.sub, required this.selecionado, required this.onTap});
  final String rotulo, sub;
  final bool selecionado;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => SizedBox(
        width: MediaQuery.textScalerOf(context).scale(10) > 13 ? 110 : 78,
        child: CartaoBase(
          onTap: onTap,
          raio: Medidas.raioMedio,
          padding: EdgeInsets.zero,
          cor: selecionado ? Cores.marca : Colors.white,
          corBorda: selecionado ? Cores.marca : null,
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Text(rotulo, maxLines: 1, style: TextStyle(height: 1.3, fontWeight: FontWeight.w900, color: selecionado ? Colors.white : Cores.texto)),
            Text(sub, maxLines: 1, style: TextStyle(height: 1.3, fontSize: 12.5, fontWeight: FontWeight.w700, color: selecionado ? Cores.claroSuave : Cores.textoSuave)),
          ]),
        ),
      );
}

class _CabecalhoPeriodo extends StatelessWidget {
  const _CabecalhoPeriodo({super.key, required this.nome, required this.icone});
  final String nome;
  final IconData icone;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: Medidas.espaco, bottom: Medidas.espacoP),
        child: Row(children: [
          Icon(icone, size: 18, color: Cores.textoSuave),
          const SizedBox(width: Medidas.espacoP),
          Text(nome.toUpperCase(), style: const TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1.2, color: Cores.textoSuave, fontSize: 12.5)),
        ]),
      );
}

class _CelulaSlot extends StatelessWidget {
  const _CelulaSlot({required this.slot, required this.onTap, required this.habilitado, this.minha, this.grande = false});
  final SlotGrade slot;

  /// Reserva que o apartamento já tem neste horário.
  final Reserva? minha;
  final VoidCallback onTap;
  final bool habilitado, grande;
  @override
  Widget build(BuildContext context) {
    final indisponivel = slot.passado || slot.fechado;
    final lotado = !indisponivel && slot.livres == 0;
    final cor = indisponivel ? Cores.textoSuave : (lotado ? Cores.problema : (slot.livres <= 1 ? Cores.reservada : Cores.livre));
    final texto = slot.fechado ? 'Fechada' : (slot.passado ? 'Passou' : (lotado ? 'Lotado' : qtd(slot.livres, 'livre')));
    final pode = habilitado && !indisponivel && !lotado;
    return Opacity(
      opacity: indisponivel && minha == null ? 0.55 : 1,
      child: CartaoBase(
        onTap: pode ? onTap : null,
        raio: Medidas.raioMedio,
        corBorda: minha == null ? null : Cores.marca,
        padding: EdgeInsets.symmetric(horizontal: 14, vertical: grande ? 18 : 13),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              TextoPartes(Fmt.horas(slot.inicio, slot.fim), style: TextStyle(fontWeight: FontWeight.w900, fontSize: grande ? 18 : 15.5)),
              if (minha != null) _SuaReserva(minha!, slot),
            ]),
          ),
          if (!indisponivel)
            Row(mainAxisSize: MainAxisSize.min, children: [
              for (var i = 0; i < slot.total; i++)
                Container(
                  width: 6,
                  height: 14,
                  margin: const EdgeInsets.only(left: 2),
                  decoration: BoxDecoration(color: i < slot.livres ? cor : Cores.borda, borderRadius: BorderRadius.circular(2)),
                ),
              const SizedBox(width: 10),
            ]),
          Text(texto, style: TextStyle(color: cor, fontWeight: FontWeight.w800)),
          if (pode) const Icon(Icons.chevron_right, color: Cores.textoSuave),
        ]),
      ),
    );
  }
}

/// Marca, na lista de horários, o que o apartamento já reservou.
class _SuaReserva extends StatelessWidget {
  const _SuaReserva(this.reserva, this.slot);
  final Reserva reserva;

  /// Horário da linha: se for o mesmo da reserva, não repete.
  final SlotGrade slot;
  bool get mesmoHorario => reserva.inicio == slot.inicio && reserva.fim == slot.fim;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Row(children: [
          const Icon(Icons.person_rounded, size: 15, color: Cores.marca),
          const SizedBox(width: 4),
          Flexible(
            child: TextoPartes('Sua reserva: ${reserva.maquinaNome}${mesmoHorario ? '' : ', ${Fmt.horas(reserva.inicio, reserva.fim)}'}',
                style: const TextStyle(color: Cores.marca, fontWeight: FontWeight.w800, fontSize: 12.5)),
          ),
        ]),
      );
}

/// "Seu apartamento: 2 de 3 lavagens nesta semana · 1 de 2 hoje", com a mesma
/// conta que o motor usa para aceitar ou não a reserva.
class _UsoDosLimites extends StatelessWidget {
  const _UsoDosLimites({required this.reservas, required this.aptoId, required this.cfg, required this.dia, required this.agora, required this.tipos});
  final List<Reserva> reservas;
  final String aptoId;
  final ConfigRegras cfg;
  final DateTime dia, agora;
  final List<TipoMaquina> tipos;

  @override
  Widget build(BuildContext context) {
    final hoje = inicioDoDia(agora);
    DateTime segunda(DateTime d) => inicioDoDia(d).subtract(Duration(days: d.weekday - 1));
    final semana = segunda(dia) == segunda(hoje) ? 'nesta semana' : 'na semana de ${Fmt.dataCurta(segunda(dia)).split(', ').last}';
    final noDia = switch (inicioDoDia(dia).difference(hoje).inDays) { 0 => 'hoje', 1 => 'amanhã', _ => 'em ${Fmt.dataCurta(dia).split(', ').last}' };
    final futuras = UsoLimites.futuras(reservas, aptoId, agora).length;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final t in tipos)
          () {
            final nSem = UsoLimites.daSemana(reservas, aptoId, t, dia).length, nDia = UsoLimites.doDia(reservas, aptoId, t, dia).length;
            final cheio = nSem >= cfg.limiteSemana(t) || nDia >= cfg.limiteDia(t);
            final nome = t == TipoMaquina.lavadora ? ('lavagem', 'lavagens') : ('secagem', 'secagens');
            final texto = '$nSem de ${qtd(cfg.limiteSemana(t), nome.$1, nome.$2)} $semana · $nDia de ${cfg.limiteDia(t)} $noDia';
            return _linha(cheio ? 'Limite atingido: $texto' : 'Seu Ap: $texto', cheio);
          }(),
        if (futuras >= cfg.futurasMax) _linha('Limite atingido: ${qtd(futuras, 'reserva marcada', 'reservas marcadas')} de ${cfg.futurasMax}', true),
      ]),
    );
  }

  Widget _linha(String texto, bool cheio) => Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(cheio ? Icons.block_rounded : Icons.apartment_rounded, size: 16, color: cheio ? Cores.problema : Cores.textoSuave),
          ),
          const SizedBox(width: 6),
          Expanded(child: TextoPartes(texto, style: TextStyle(color: cheio ? Cores.problema : Cores.textoSuave, fontWeight: FontWeight.w700, fontSize: 13))),
        ]),
      );
}
