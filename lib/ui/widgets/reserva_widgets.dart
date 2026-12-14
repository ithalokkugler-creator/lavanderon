import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../dominio.dart';
import '../estado.dart';
import '../fluxos/fluxos.dart';
import '../tema/tema.dart';
import '../util/fmt.dart';
import 'base.dart';
import 'maquina_widgets.dart';

(String, Color, IconData) visualReserva(StatusReserva s) => switch (s) {
      StatusReserva.agendada => ('Agendada', Cores.reservada, Icons.schedule_rounded),
      StatusReserva.emUso => ('Em uso', Cores.emUso, Icons.autorenew_rounded),
      StatusReserva.concluida => ('Concluída', Cores.livre, Icons.check_circle_rounded),
      StatusReserva.cancelada => ('Cancelada', Cores.indisponivel, Icons.cancel_rounded),
      StatusReserva.naoCompareceu => ('Não compareceu', Cores.problema, Icons.person_off_rounded),
      StatusReserva.precisaAcao => ('Precisa de ação', Cores.problema, Icons.priority_high_rounded),
      StatusReserva.interrompida => ('Interrompida', Cores.semRegistro, Icons.pause_circle_rounded),
    };

String nomeOrigem(OrigemAcao o) => switch (o) {
      OrigemAcao.app => 'pelo app',
      OrigemAcao.tablet => 'pelo tablet',
      OrigemAcao.sindico => 'pelo síndico',
    };

/// Reserva "ativa" do apartamento: em uso primeiro; senão a próxima agendada/precisa de ação.
Reserva? reservaEmFoco(List<Reserva> lista, DateTime agora) {
  final emUso = lista.where((r) => r.status == StatusReserva.emUso).toList()..sort((a, b) => a.inicio.compareTo(b.inicio));
  if (emUso.isNotEmpty) return emUso.first;
  final proximas = lista.where((r) => (r.status == StatusReserva.agendada || r.status == StatusReserva.precisaAcao) && r.fim.isAfter(agora)).toList()
    ..sort((a, b) => a.inicio.compareTo(b.inicio));
  return proximas.firstOrNull;
}

/// Cartão principal: cronômetro durante o uso, ou próxima reserva com "Confirmar uso".
///
/// [agora] pode ser a hora com minuto inteiro: durante o uso, o cartão segue
/// sozinho o relógio de segundos.
class CartaoReservaFoco extends ConsumerWidget {
  const CartaoReservaFoco({super.key, required this.reserva, required this.agora, this.onDetalhes, this.grande = false});
  final Reserva reserva;
  final DateTime agora;
  final VoidCallback? onDetalhes;
  final bool grande;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ctx = ref.watch(contextoAcaoProvider);
    if (reserva.status == StatusReserva.emUso) return CartaoCronometro(reserva: reserva, agora: ref.watch(agoraProvider).value ?? agora, ctx: ctx, onDetalhes: onDetalhes, grande: grande);
    if (reserva.status == StatusReserva.precisaAcao) return _CartaoPrecisaAcao(reserva: reserva, ctx: ctx, agora: agora);
    return _CartaoProxima(reserva: reserva, agora: agora, ctx: ctx, onDetalhes: onDetalhes);
  }
}

class CartaoCronometro extends ConsumerWidget {
  const CartaoCronometro({super.key, required this.reserva, required this.agora, required this.ctx, this.onDetalhes, this.grande = false});
  final Reserva reserva;
  final DateTime agora;
  final ContextoAcao? ctx;
  final VoidCallback? onDetalhes;
  final bool grande;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cr = reserva.cronometro;
    final restante = cr?.terminaEm.difference(agora);
    final pronta = restante != null && restante.inSeconds <= 0;
    final cor = pronta ? Cores.pronta : Cores.emUso;
    final total = cr == null ? const Duration(minutes: 45) : Duration(minutes: cr.duracaoMin);
    final prazoMin = ref.watch(configProvider).value?.prazoRetiradaMin ?? 10;
    final t = Theme.of(context).textTheme;

    return Container(
      decoration: BoxDecoration(
        gradient: pronta ? Cores.degradePronta : Cores.degradeUso,
        borderRadius: BorderRadius.circular(Medidas.raio),
        boxShadow: Medidas.sombra(cor),
      ),
      padding: EdgeInsets.all(grande ? Medidas.espacoG : Medidas.espaco),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(pronta ? Icons.notifications_active_rounded : Icons.timer_rounded, color: Colors.white),
          const SizedBox(width: Medidas.espacoP),
          Expanded(
            child: Text(pronta ? 'Sua roupa está pronta!' : 'Em uso · ${reserva.maquinaNome}',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16)),
          ),
          if (onDetalhes != null)
            IconButton(onPressed: onDetalhes, icon: const Icon(Icons.open_in_new_rounded, color: Cores.claroSuave, size: 20), tooltip: 'Detalhes'),
        ]),
        const SizedBox(height: 10),
        if (cr != null && !pronta) ...[
          Text(Fmt.cronometro(restante!), style: t.displayMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w900, fontFeatures: const [FontFeature.tabularFigures()], height: 1)),
          const SizedBox(height: Medidas.espacoM),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              minHeight: 8,
              value: (1 - restante.inSeconds / total.inSeconds).clamp(0.0, 1.0),
              backgroundColor: Colors.white24,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 10),
          TextoPartes('${cr.programa == null ? '' : '${cr.programa} · '}pronta às ${Fmt.hora(cr.terminaEm)}',
              style: const TextStyle(color: Cores.claroSuave, fontWeight: FontWeight.w700)),
        ] else if (pronta) ...[
          Text('Retire da ${reserva.maquinaNome}', style: t.headlineSmall?.copyWith(color: Colors.white)),
          const SizedBox(height: 6),
          Text(
            'Pronta desde ${Fmt.hora(cr!.terminaEm)}. A partir das ${Fmt.hora(cr.terminaEm.add(Duration(minutes: prazoMin)))}, outro morador pode retirá-la e deixá-la no balcão.',
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
          ),
        ] else
          const Text('Uso confirmado.', style: TextStyle(color: Cores.claroSuave)),
        if (ctx != null) ...[
          const SizedBox(height: Medidas.espaco),
          Wrap(spacing: 10, runSpacing: 10, children: [
            if (!pronta && cr != null)
              _BotaoClaro(
                icone: Icons.add_rounded,
                texto: '+5 min',
                onTap: () async {
                  try {
                    await ref.read(lavanderonRepositoryProvider).ajustarCronometro(reserva.id, 5);
                  } catch (e) {
                    if (context.mounted) mostrarErro(context, e);
                  }
                },
              ),
            _BotaoClaro(icone: Icons.check_rounded, texto: 'Já retirei', forte: true, onTap: () => fluxoFinalizar(context, ref, reserva, ctx!)),
          ]),
        ],
      ]),
    );
  }
}

class _BotaoClaro extends StatelessWidget {
  const _BotaoClaro({required this.icone, required this.texto, required this.onTap, this.forte = false});
  final IconData icone;
  final String texto;
  final VoidCallback onTap;
  final bool forte;
  @override
  Widget build(BuildContext context) => Material(
        color: forte ? Colors.white : Colors.white.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(Medidas.raioPequeno),
        child: InkWell(
          borderRadius: BorderRadius.circular(Medidas.raioPequeno),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icone, size: 20, color: forte ? Cores.marca : Colors.white),
              const SizedBox(width: 6),
              Text(texto, style: TextStyle(fontWeight: FontWeight.w800, color: forte ? Cores.marca : Colors.white)),
            ]),
          ),
        ),
      );
}

class _CartaoProxima extends ConsumerWidget {
  const _CartaoProxima({required this.reserva, required this.agora, required this.ctx, this.onDetalhes});
  final Reserva reserva;
  final DateTime agora;
  final ContextoAcao? ctx;
  final VoidCallback? onDetalhes;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cfg = ref.watch(configProvider).value;
    final toler = cfg?.toleranciaMin ?? 15;
    final podeConfirmar = reserva.podeConfirmar(agora, antesMin: cfg?.confirmarAntesMin ?? 10, toleranciaMin: toler);
    final limite = reserva.limiteConfirmacao(toler);
    // Apartamento suspenso não confirma o uso: o botão só daria erro.
    final suspenso = ctx != null && !ref.watch(aptoAtivoProvider);
    final t = Theme.of(context).textTheme;
    final par = reserva.comboId == null
        ? null
        : (ref.watch(reservasDoAptoProvider(reserva.aptoId)).value ?? const <Reserva>[])
            .where((x) => x.comboId == reserva.comboId && x.id != reserva.id && x.status == StatusReserva.agendada)
            .firstOrNull;
    final ciclo = reserva.duracaoPrevistaMin == null ? null : [?reserva.programaPrevisto, Fmt.minutos(reserva.duracaoPrevistaMin!)].join(' ');
    final quando = Fmt.relativo(reserva.inicio, agora);
    const apagado = TextStyle(color: Cores.textoSuave, fontSize: 13, height: 1.35, fontWeight: FontWeight.w700);
    return CartaoBase(
      onTap: onDetalhes,
      corBorda: podeConfirmar ? Cores.marca : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TituloComEtiqueta(
          titulo: Text(podeConfirmar ? 'É AGORA' : 'SUA PRÓXIMA RESERVA',
              style: TextStyle(fontSize: 12, letterSpacing: 1, fontWeight: FontWeight.w900, color: podeConfirmar ? Cores.marca : Cores.textoSuave)),
          etiqueta: Selo(cor: Cores.reservada, icone: Icons.schedule_rounded, texto: reserva.inicio.isAfter(agora) ? quando : 'começou $quando'),
        ),
        const SizedBox(height: Medidas.espacoP),
        Row(children: [
          IconeMaquina(reserva.tipo, tamanho: 44),
          const SizedBox(width: Medidas.espacoM),
          Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(reserva.maquinaNome, style: t.titleLarge?.copyWith(height: 1.2)),
              TextoPartes('${Fmt.intervalo(reserva.inicio, reserva.fim, agora)}${ciclo == null ? '' : ' · $ciclo'}', style: apagado.copyWith(fontSize: 14)),
              if (par != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Row(children: [
                    IconeTipo(par.tipo, tamanho: 16, cor: Cores.aguaEscura),
                    const SizedBox(width: 4),
                    Flexible(child: Text('Depois: ${par.maquinaNome} às ${Fmt.hora(par.inicio)}', style: const TextStyle(color: Cores.aguaEscura, fontWeight: FontWeight.w800, fontSize: 13))),
                  ]),
                ),
            ]),
          ),
        ]),
        const SizedBox(height: Medidas.espacoP),
        // Tolerância: sem confirmação até o limite, a reserva é perdida.
        reserva.status == StatusReserva.agendada && podeConfirmar && agora.isAfter(reserva.inicio)
            ? FaixaAlerta(
                cor: Cores.problema,
                icone: Icons.timer_rounded,
                titulo: 'Confirme até ${Fmt.hora(limite)} (${Fmt.relativo(limite, agora)})',
                texto: 'Depois disso a reserva é perdida e a máquina fica livre para outra pessoa.',
              )
            : Row(children: [
                const Icon(Icons.timer_outlined, size: 18, color: Cores.textoSuave),
                const SizedBox(width: 6),
                Expanded(child: Text('Confirme até ${Fmt.hora(limite)} ou a reserva é perdida.', style: apagado)),
              ]),
        if (suspenso) ...[
          const SizedBox(height: Medidas.espacoM),
          const FaixaAlerta(cor: Cores.problema, icone: Icons.block_rounded, titulo: 'Seu acesso está suspenso', texto: 'Enquanto estiver assim, não dá para confirmar o uso. Fale com o síndico.'),
        ] else if (ctx != null && podeConfirmar) ...[
          const SizedBox(height: Medidas.espacoM),
          BotaoAcao(rotulo: 'Confirmar uso', icone: Icons.play_circle_fill_rounded, onPressed: () async => fluxoConfirmarUso(context, ref, reserva, ctx!)),
          const SizedBox(height: Medidas.espacoP),
          BotaoAcao(
            rotulo: 'A máquina está ocupada',
            icone: Icons.swap_horiz_rounded,
            estilo: EstiloBotao.contorno,
            onPressed: () async => fluxoMaquinaOcupada(context, ref, reserva, ctx!),
          ),
        ] else if (ctx != null) ...[
          const SizedBox(height: 6),
          _ComecarAntes(reserva: reserva, ctx: ctx!),
        ],
        if (ctx != null && onDetalhes != null) ...[
          const SizedBox(height: Medidas.espacoP),
          OutlinedButton(
            onPressed: onDetalhes,
            style: OutlinedButton.styleFrom(
              foregroundColor: Cores.marca,
              minimumSize: const Size.fromHeight(Medidas.alvo),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              side: BorderSide(color: Cores.marca.withValues(alpha: 0.45), width: 1.5),
              textStyle: GoogleFonts.nunito(fontSize: 14, fontWeight: FontWeight.w800),
            ),
            child: const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(Icons.edit_calendar_rounded, size: 18),
              SizedBox(width: 6),
              Flexible(child: RotuloBotao('Editar agendamento ou relatar problema')),
            ]),
          ),
        ],
      ]),
    );
  }
}

/// "Começar agora": se há máquina livre agora, não precisa esperar o horário da reserva.
class _ComecarAntes extends ConsumerWidget {
  const _ComecarAntes({required this.reserva, required this.ctx});
  final Reserva reserva;
  final ContextoAcao ctx;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final maqId = ref.watch(antecipavelProvider(reserva.id)).value;
    Widget linha(IconData icone, Color cor, String texto) => Row(children: [
          Icon(icone, size: 18, color: cor),
          const SizedBox(width: 6),
          Expanded(child: Text(texto, style: TextStyle(color: cor, fontSize: 13, height: 1.35, fontWeight: FontWeight.w800))),
        ]);
    if (maqId == null) {
      final antes = ref.watch(configProvider).value?.confirmarAntesMin ?? 10;
      return linha(Icons.hourglass_empty_rounded, Cores.textoSuave, 'Máquina ocupada agora. Dá para confirmar a partir das ${Fmt.hora(reserva.inicio.subtract(Duration(minutes: antes)))}.');
    }
    final outra = maqId != reserva.maquinaId;
    final nome = (ref.watch(maquinasProvider).value ?? const <Maquina>[]).where((m) => m.id == maqId).firstOrNull?.nome ?? 'máquina';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      linha(Icons.bolt_rounded, Cores.livre, outra ? 'Ela está ocupada, mas a $nome está livre: comece nela sem esperar.' : 'Já está livre: comece sem esperar o horário.'),
      const SizedBox(height: Medidas.espacoP),
      BotaoAcao(
        rotulo: outra ? 'Começar agora na $nome' : 'Começar agora',
        icone: Icons.play_circle_fill_rounded,
        cor: Cores.livre,
        onPressed: () async => fluxoConfirmarUso(context, ref, reserva, ctx, maquinaId: maqId),
      ),
    ]);
  }
}

class _CartaoPrecisaAcao extends ConsumerWidget {
  const _CartaoPrecisaAcao({required this.reserva, required this.ctx, required this.agora});
  final Reserva reserva;
  final ContextoAcao? ctx;
  final DateTime agora;
  @override
  Widget build(BuildContext context, WidgetRef ref) => CartaoBase(
        cor: Cores.fundoDe(Cores.problema),
        corBorda: Cores.problema.withValues(alpha: 0.4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Row(children: [
            Icon(Icons.priority_high_rounded, color: Cores.problema),
            SizedBox(width: Medidas.espacoP),
            Text('SUA RESERVA PRECISA DE AÇÃO', style: TextStyle(fontSize: 12, letterSpacing: 1.1, fontWeight: FontWeight.w900, color: Cores.problema)),
          ]),
          const SizedBox(height: 10),
          TextoPartes('${reserva.maquinaNome} · ${Fmt.intervalo(reserva.inicio, reserva.fim, agora)}', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(reserva.mensagemAcao ?? 'A máquina teve um problema. Escolha outra máquina ou horário.', style: const TextStyle(fontWeight: FontWeight.w600)),
          if (ctx != null) ...[
            const SizedBox(height: Medidas.espacoM),
            BotaoAcao(rotulo: 'Escolher outra máquina', icone: Icons.swap_horiz_rounded, cor: Cores.problema, onPressed: () async => fluxoTrocar(context, ref, reserva, ctx!)),
            const SizedBox(height: Medidas.espacoP),
            BotaoAcao(rotulo: 'Cancelar sem penalidade', estilo: EstiloBotao.texto, onPressed: () async => fluxoCancelar(context, ref, reserva, ctx!)),
          ],
        ]),
      );
}

/// Linha compacta de reserva (listas e histórico).
class LinhaReserva extends StatelessWidget {
  const LinhaReserva({super.key, required this.reserva, required this.agora, this.onTap, this.onCancelar, this.mostrarApto = false});
  final Reserva reserva;
  final DateTime agora;
  final VoidCallback? onTap;
  final bool mostrarApto;

  /// Cancelar direto da lista, sem abrir os detalhes.
  final VoidCallback? onCancelar;
  @override
  Widget build(BuildContext context) {
    final (txt, cor, ic) = visualReserva(reserva.status);
    final linha = Row(children: [
        IconeMaquina(reserva.tipo, cor: cor, tamanho: 40),
        const SizedBox(width: Medidas.espacoM),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextoPartes(mostrarApto ? '${reserva.maquinaNome} · Ap ${reserva.aptoId}' : reserva.maquinaNome, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
            TextoPartes('${Fmt.intervalo(reserva.inicio, reserva.fim, agora)}\n${reserva.criadaPorNome}', style: const TextStyle(color: Cores.textoSuave, fontSize: 13)),
          ]),
        ),
        const SizedBox(width: Medidas.espacoP),
        // Os textos têm a preferência; o selo quebra em duas linhas se faltar lugar.
        ConstrainedBox(constraints: const BoxConstraints(maxWidth: 170), child: Selo(cor: cor, texto: txt, icone: ic)),
      ]);
    return CartaoBase(
      onTap: onTap,
      padding: EdgeInsets.fromLTRB(14, 14, 14, onCancelar == null ? 14 : 4),
      child: onCancelar == null
          ? linha
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              linha,
              const SizedBox(height: 6),
              const Divider(height: 1),
              Wrap(alignment: WrapAlignment.spaceBetween, children: [
                TextButton(onPressed: onTap, child: const Text('Ver detalhes')),
                TextButton(style: TextButton.styleFrom(foregroundColor: Cores.problema), onPressed: onCancelar, child: const Text('Cancelar reserva')),
              ]),
            ]),
    );
  }
}
