import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../dominio.dart';
import '../../tema/tema.dart';
import '../../util/fmt.dart';
import '../../widgets/base.dart';
import '../equipe_widgets.dart';
import '../sindico/sindico_shell.dart';
import 'painel_plataforma.dart' show iconeAuditoria;
import 'plataforma_shell.dart';

enum _Aba { resumo, equipe, regras, situacao, historico }

/// Ficha de um condomínio na plataforma.
class FichaCondominioTela extends ConsumerStatefulWidget {
  const FichaCondominioTela({super.key, required this.condoId});
  final String condoId;
  @override
  ConsumerState<FichaCondominioTela> createState() => _FichaCondominioTelaState();
}

class _FichaCondominioTelaState extends ConsumerState<FichaCondominioTela> {
  _Aba _aba = _Aba.resumo;

  @override
  Widget build(BuildContext context) {
    final condos = ref.watch(condominiosPlataformaProvider);
    final c = condos.value?.where((c) => c.id == widget.condoId).firstOrNull;
    if (c == null) {
      return PaginaSindico(titulo: 'Condomínio', filhos: [
        if (condos.hasValue)
          EstadoVazio(icone: Icons.search_off_rounded, titulo: 'Condomínio não encontrado', acao: 'Ver todos', onAcao: () => context.go('/plataforma/condominios')),
      ]);
    }
    return PaginaSindico(
      titulo: c.nome,
      subtitulo: '/c/${c.id} · criado em ${Fmt.dataLonga(c.criadoEm)}',
      acoes: [
        SeloSituacao(c),
        const SizedBox(width: 8),
        FilledButton.tonalIcon(
          onPressed: () => entrarModoSuporte(context, ref, c.id, c.nome),
          icon: const Icon(Icons.support_agent_rounded),
          label: const Text('Abrir como síndico'),
        ),
      ],
      filhos: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SegmentedButton<_Aba>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: _Aba.resumo, label: Text('Resumo'), icon: Icon(Icons.info_outline_rounded)),
              ButtonSegment(value: _Aba.equipe, label: Text('Equipe'), icon: Icon(Icons.group_rounded)),
              ButtonSegment(value: _Aba.regras, label: Text('Regras'), icon: Icon(Icons.rule_rounded)),
              ButtonSegment(value: _Aba.situacao, label: Text('Situação'), icon: Icon(Icons.toggle_on_rounded)),
              ButtonSegment(value: _Aba.historico, label: Text('Histórico'), icon: Icon(Icons.history_rounded)),
            ],
            selected: {_aba},
            onSelectionChanged: (s) => setState(() => _aba = s.first),
          ),
        ),
        const SizedBox(height: 16),
        switch (_aba) {
          _Aba.resumo => _Resumo(c),
          _Aba.equipe => PainelEquipe(condoId: c.id),
          _Aba.regras => _Regras(c),
          _Aba.situacao => _Situacao(c),
          _Aba.historico => _Historico(c.id),
        },
      ],
    );
  }
}

// ─────────────────────────── Resumo ───────────────────────────

class _Resumo extends ConsumerWidget {
  const _Resumo(this.c);
  final ResumoCondominio c;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cfg = ref.watch(configPlataformaProvider).value ?? const ConfigPlataforma();
    final plataforma = ref.read(plataformaRepositoryProvider)!;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (c.suspenso) ...[
        FaixaAlerta(cor: Cores.problema, icone: Icons.pause_circle_rounded, titulo: 'Suspenso', texto: c.mensagemSuspensao),
        const SizedBox(height: 14),
      ],
      LinhaResponsiva(filhos: [
        Kpi(valor: '${c.apartamentos}', rotulo: 'Apartamentos', icone: Icons.door_front_door_rounded, cor: Cores.marca),
        Kpi(valor: '${c.moradores}', rotulo: 'Moradores', icone: Icons.people_alt_rounded, cor: Cores.livre, sub: c.pedidosAcesso > 0 ? '${c.pedidosAcesso} pedido(s)' : null),
        Kpi(valor: '${c.lavadoras + c.secadoras}', rotulo: 'Máquinas', icone: Icons.local_laundry_service_rounded, cor: Cores.agua, sub: '${c.lavadoras} lav. + ${c.secadoras} sec.'),
        Kpi(valor: '${c.reservasHoje}', rotulo: 'Reservas hoje', icone: Icons.event_available_rounded, cor: Cores.reservada, sub: c.ocorrenciasAbertas > 0 ? '${c.ocorrenciasAbertas} ocorrência(s)' : null),
      ]),
      const SizedBox(height: 16),
      CartaoLinkQr(
        titulo: 'Link dos moradores',
        texto: 'Para o cartaz da lavanderia e o grupo do prédio. Quem abre entra direto no ${c.nomeCurto}.',
        link: cfg.linkCondominio(c.id, c.chave),
      ),
      const SizedBox(height: 14),
      Wrap(spacing: 10, runSpacing: 10, children: [
        OutlinedButton.icon(
          onPressed: () => _editarDados(context, plataforma),
          icon: const Icon(Icons.edit_rounded),
          label: const Text('Mudar o nome'),
        ),
        OutlinedButton.icon(
          onPressed: () async {
            final ok = await confirmar(context,
                titulo: 'Trocar a chave de acesso?',
                texto: 'Todos os aparelhos (celulares e tablet) precisam abrir o link novo. Use se o link vazou para fora do prédio.',
                sim: 'Trocar a chave',
                perigo: true);
            if (!ok) return;
            try {
              await plataforma.trocarChave(c.id);
              if (context.mounted) mostrarSucesso(context, 'Chave trocada. Divulgue o link novo.');
            } catch (e) {
              if (context.mounted) mostrarErro(context, e);
            }
          },
          icon: const Icon(Icons.key_rounded),
          label: const Text('Trocar a chave'),
        ),
      ]),
    ]);
  }

  Future<void> _editarDados(BuildContext context, PlataformaRepository plataforma) async {
    final nome = TextEditingController(text: c.nome), curto = TextEditingController(text: c.nomeCurto);
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Nome do condomínio'),
        content: SizedBox(
          width: 380,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: nome, decoration: const InputDecoration(labelText: 'Nome')),
            const SizedBox(height: 10),
            TextField(controller: curto, decoration: const InputDecoration(labelText: 'Nome curto')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Salvar')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await plataforma.atualizarDados(c.id, DadosCondominio(nome: nome.text, nomeCurto: curto.text));
      if (context.mounted) mostrarSucesso(context, 'Nome atualizado.');
    } catch (e) {
      if (context.mounted) mostrarErro(context, e);
    }
  }
}

// ─────────────────────────── Regras e travas ───────────────────────────

class _Regras extends ConsumerWidget {
  const _Regras(this.c);
  final ResumoCondominio c;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cfg = ref.watch(configCondoProvider(c.id)).value;
    final info = ref.watch(infoCondoProvider(c.id)).value;
    if (cfg == null || info == null) return const SizedBox();
    final plataforma = ref.read(plataformaRepositoryProvider)!;
    final motor = plataforma.motor(c.id);

    Future<void> mudarValor(CampoRegra campo) async {
      final v = await pedirInteiro(context, titulo: campo.rotulo, ajuda: 'Valor que vale para todos os moradores (passa por cima da faixa do síndico).', inicial: campo.ler(cfg), min: campo.min, max: campo.max);
      if (v == null || v == campo.ler(cfg)) return;
      try {
        await motor.atualizarConfigPlataforma(campo.escrever(cfg, v));
        await plataforma.registrar('condominio.regra', '${campo.rotulo}: ${campo.formatar(campo.ler(cfg))} → ${campo.formatar(v)}', condoId: c.id);
        if (context.mounted) mostrarSucesso(context, 'Regra atualizada.');
      } catch (e) {
        if (context.mounted) mostrarErro(context, e);
      }
    }

    Future<void> mudarFaixa(CampoRegra campo) async {
      final atual = info.travas.de(campo.chave);
      final r = await editarFaixa(context, campo, atual);
      if (r == null) return;
      try {
        await motor.atualizarTravas(info.travas.com(campo.chave, r.$1));
        await plataforma.registrar('condominio.trava', '${campo.rotulo}: ${descreverFaixa(campo, atual)} → ${descreverFaixa(campo, r.$1)}', condoId: c.id);
        if (context.mounted) mostrarSucesso(context, 'Faixa atualizada.');
      } catch (e) {
        if (context.mounted) mostrarErro(context, e);
      }
    }

    return CartaoBase(
      padding: const EdgeInsets.fromLTRB(16, 16, 8, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Regras e faixas do síndico', style: Theme.of(context).textTheme.titleMedium),
        const Text('O síndico só muda dentro da faixa. Cadeado = a CicloCerto decide. Mudanças aqui ficam na auditoria.', style: TextStyle(color: Cores.textoSuave, fontSize: 13)),
        const SizedBox(height: 8),
        for (final campo in camposRegras)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Wrap(spacing: 10, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              SizedBox(
                width: 260,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(campo.rotulo, style: const TextStyle(fontWeight: FontWeight.w700)),
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    Text(campo.formatar(campo.ler(cfg)), style: const TextStyle(fontWeight: FontWeight.w900, color: Cores.marca)),
                    if (info.personalizadas.contains(campo.chave)) ...[
                      const SizedBox(width: 6),
                      const Selo(cor: Cores.semRegistro, texto: 'escolha do síndico'),
                    ],
                  ]),
                ]),
              ),
              SizedBox(
                width: 190,
                child: Row(children: [
                  Icon(info.travas.de(campo.chave)?.travada ?? false ? Icons.lock_rounded : Icons.lock_open_rounded, size: 18, color: Cores.textoSuave),
                  const SizedBox(width: 6),
                  Expanded(child: Text(descreverFaixa(campo, info.travas.de(campo.chave)), style: const TextStyle(color: Cores.textoSuave, fontWeight: FontWeight.w700))),
                ]),
              ),
              TextButton(onPressed: () => mudarValor(campo), child: const Text('Mudar valor')),
              TextButton(onPressed: () => mudarFaixa(campo), child: const Text('Mudar faixa')),
            ]),
          ),
      ]),
    );
  }
}

String descreverFaixa(CampoRegra campo, FaixaRegra? f) => f == null
    ? 'Livre (${campo.formatar(campo.min)} a ${campo.formatar(campo.max)})'
    : f.travada
        ? 'Travada'
        : '${campo.formatar(f.min)} a ${campo.formatar(f.max)}';

/// Devolve `(faixa,)` (faixa `null` = sem trava) ou `null` se cancelou.
Future<(FaixaRegra?,)?> editarFaixa(BuildContext context, CampoRegra campo, FaixaRegra? atual) {
  var livre = atual == null;
  var travada = atual?.travada ?? false;
  final min = TextEditingController(text: '${atual?.min ?? campo.min}');
  final max = TextEditingController(text: '${atual?.max ?? campo.max}');
  return showDialog<(FaixaRegra?,)>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (d, set) => AlertDialog(
        title: Text('Faixa: ${campo.rotulo}'),
        content: SizedBox(
          width: 380,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Limite do sistema: ${campo.formatar(campo.min)} a ${campo.formatar(campo.max)}.', style: const TextStyle(color: Cores.textoSuave)),
            SwitchListTile(contentPadding: EdgeInsets.zero, value: livre, title: const Text('Sem faixa (síndico usa todo o limite)'), onChanged: (v) => set(() => livre = v)),
            if (!livre) ...[
              SwitchListTile(contentPadding: EdgeInsets.zero, value: travada, title: const Text('Travada (só a CicloCerto muda)'), onChanged: (v) => set(() => travada = v)),
              if (!travada)
                Row(children: [
                  Expanded(child: TextField(controller: min, keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly], decoration: const InputDecoration(labelText: 'Mínimo'))),
                  const SizedBox(width: 12),
                  Expanded(child: TextField(controller: max, keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly], decoration: const InputDecoration(labelText: 'Máximo'))),
                ]),
            ],
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancelar')),
          FilledButton(
            onPressed: () {
              if (livre) return Navigator.pop(d, (null,));
              final a = int.tryParse(min.text) ?? campo.min, b = int.tryParse(max.text) ?? campo.max;
              Navigator.pop(d, (travada ? FaixaRegra(a, b, travada: true) : FaixaRegra(a, b),));
            },
            child: const Text('Salvar'),
          ),
        ],
      ),
    ),
  );
}

/// Pede um número inteiro entre [min] e [max].
Future<int?> pedirInteiro(BuildContext context, {required String titulo, String? ajuda, required int inicial, required int min, required int max}) {
  final t = TextEditingController(text: '$inicial');
  return showDialog<int>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(titulo),
      content: SizedBox(
        width: 360,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (ajuda != null) Text(ajuda, style: const TextStyle(color: Cores.textoSuave)),
          const SizedBox(height: 10),
          TextField(
            controller: t,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(helperText: 'De $min a $max'),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancelar')),
        FilledButton(
          onPressed: () {
            final v = int.tryParse(t.text);
            if (v == null || v < min || v > max) return;
            Navigator.pop(d, v);
          },
          child: const Text('Salvar'),
        ),
      ],
    ),
  );
}

// ─────────────────────────── Situação ───────────────────────────

class _Situacao extends ConsumerWidget {
  const _Situacao(this.c);
  final ResumoCondominio c;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plataforma = ref.read(plataformaRepositoryProvider)!;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      CartaoBase(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(c.suspenso ? 'Condomínio suspenso' : 'Suspender o condomínio', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
            c.suspenso
                ? 'Os moradores veem a lavanderia fechada com a mensagem: "${c.mensagemSuspensao}". Reativar abre a lavanderia de novo; nada se perdeu.'
                : 'Para condomínio sem pagamento. A lavanderia fecha com a sua mensagem, as reservas futuras são canceladas e o síndico não consegue reabrir. Nada se perde.',
            style: const TextStyle(color: Cores.textoSuave),
          ),
          const SizedBox(height: 12),
          if (c.suspenso)
            BotaoAcao(
              rotulo: 'Reativar',
              icone: Icons.play_circle_rounded,
              expandir: false,
              sucesso: 'Condomínio reativado.',
              onPressed: () => plataforma.mudarSituacao(c.id, SituacaoCondominio.ativo),
            )
          else
            BotaoAcao(
              rotulo: 'Suspender…',
              icone: Icons.pause_circle_rounded,
              estilo: EstiloBotao.contorno,
              cor: Cores.problema,
              expandir: false,
              onPressed: () => _suspender(context, plataforma),
            ),
        ]),
      ),
      const SizedBox(height: 14),
      CartaoBase(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Começar do zero', style: Theme.of(context).textTheme.titleMedium),
          const Text('Apaga reservas, ocorrências e moradores cadastrados depois da criação e começa a fila de novo com a estrutura e as regras de hoje. Para piloto que deu errado.', style: TextStyle(color: Cores.textoSuave)),
          const SizedBox(height: 12),
          BotaoAcao(
            rotulo: 'Começar do zero…',
            icone: Icons.restart_alt_rounded,
            estilo: EstiloBotao.contorno,
            expandir: false,
            onPressed: () async {
              final ok = await confirmar(context, titulo: 'Começar ${c.nome} do zero?', texto: 'Tudo o que aconteceu até agora some para os moradores. Não dá para desfazer.', sim: 'Começar do zero', perigo: true);
              if (!ok) return;
              await plataforma.reiniciarFila(c.id);
              if (context.mounted) mostrarSucesso(context, 'Fila reiniciada.');
            },
          ),
        ]),
      ),
      const SizedBox(height: 14),
      CartaoBase(
        corBorda: Cores.problema.withValues(alpha: 0.4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Excluir', style: Theme.of(context).textTheme.titleMedium?.copyWith(color: Cores.problema)),
          const Text('Some da plataforma. Antes, exporte os dados que quiser guardar.', style: TextStyle(color: Cores.textoSuave)),
          const SizedBox(height: 12),
          BotaoAcao(
            rotulo: 'Excluir condomínio…',
            icone: Icons.delete_forever_rounded,
            estilo: EstiloBotao.contorno,
            cor: Cores.problema,
            expandir: false,
            onPressed: () => _excluir(context, plataforma),
          ),
        ]),
      ),
    ]);
  }

  Future<void> _suspender(BuildContext context, PlataformaRepository plataforma) async {
    final impacto = await plataforma.impactoSuspensao(c.id);
    if (!context.mounted) return;
    final msg = TextEditingController(text: 'Lavanderia suspensa. Fale com a administração do condomínio.');
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('Suspender ${c.nome}?'),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(impacto == 0 ? 'Nenhuma reserva futura será cancelada.' : '$impacto reserva(s) futura(s) serão canceladas (quem está usando agora termina normalmente).',
                style: const TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            TextField(controller: msg, maxLines: 3, decoration: const InputDecoration(labelText: 'Mensagem para os moradores')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Voltar')),
          FilledButton(style: FilledButton.styleFrom(backgroundColor: Cores.problema), onPressed: () => Navigator.pop(d, true), child: const Text('Suspender')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final n = await plataforma.mudarSituacao(c.id, SituacaoCondominio.suspenso, mensagem: msg.text);
      if (context.mounted) mostrarSucesso(context, 'Suspenso. $n reserva(s) canceladas.');
    } catch (e) {
      if (context.mounted) mostrarErro(context, e);
    }
  }

  Future<void> _excluir(BuildContext context, PlataformaRepository plataforma) async {
    final t = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('Excluir ${c.nome}?'),
        content: SizedBox(
          width: 400,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Não dá para desfazer. Para confirmar, digite o código: ${c.id}'),
            const SizedBox(height: 10),
            TextField(controller: t, autofocus: true, decoration: const InputDecoration(labelText: 'Código')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Voltar')),
          FilledButton(style: FilledButton.styleFrom(backgroundColor: Cores.problema), onPressed: () => Navigator.pop(d, t.text.trim() == c.id), child: const Text('Excluir')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await plataforma.excluirCondominio(c.id);
      if (context.mounted) {
        mostrarSucesso(context, '${c.nome} excluído.');
        context.go('/plataforma/condominios');
      }
    } catch (e) {
      if (context.mounted) mostrarErro(context, e);
    }
  }
}

// ─────────────────────────── Histórico ───────────────────────────

class _Historico extends ConsumerWidget {
  const _Historico(this.condoId);
  final String condoId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final registros = ref.watch(auditoriaProvider(condoId)).value ?? const <RegistroAuditoria>[];
    return CartaoBase(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('O que a plataforma fez aqui', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 6),
        if (registros.isEmpty) const EstadoVazio(icone: Icons.history_rounded, titulo: 'Nada registrado ainda'),
        for (final r in registros) LinhaAuditoria(r),
      ]),
    );
  }
}

class LinhaAuditoria extends StatelessWidget {
  const LinhaAuditoria(this.r, {super.key, this.condominio});
  final RegistroAuditoria r;
  final String? condominio;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(iconeAuditoria(r.acao), size: 20, color: Cores.textoSuave),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(r.detalhe, style: const TextStyle(fontWeight: FontWeight.w700)),
              Text(
                [r.autor, ?condominio, '${Fmt.dataCurta(r.quando)}, ${Fmt.hora(r.quando)}'].join(' · '),
                style: const TextStyle(color: Cores.textoSuave, fontSize: 12.5),
              ),
            ]),
          ),
        ]),
      );
}
