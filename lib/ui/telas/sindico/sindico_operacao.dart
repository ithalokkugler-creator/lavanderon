import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/texto.dart' show qtd;
import '../../dominio.dart';
import '../../tema/tema.dart';
import '../../util/fmt.dart';
import '../../widgets/base.dart';
import '../../widgets/reserva_widgets.dart';
import '../morador/mais_telas.dart';
import 'sindico_shell.dart';

// ───────────────────────── Ocorrências ─────────────────────────

IconData iconeTipoOcorrencia(TipoOcorrencia t) => switch (t) {
      TipoOcorrencia.maquina => Icons.build_circle_rounded,
      TipoOcorrencia.lavanderia => Icons.home_repair_service_rounded,
      TipoOcorrencia.usoIndevido => Icons.report_rounded,
      TipoOcorrencia.roupaEsquecida => Icons.checkroom_rounded,
      TipoOcorrencia.roupaRetirada => Icons.inventory_2_rounded,
    };

class CartaoOcorrencia extends ConsumerWidget {
  const CartaoOcorrencia({super.key, required this.ocorrencia, required this.agora, this.compacto = false});
  final Ocorrencia ocorrencia;
  final DateTime agora;
  final bool compacto;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final o = ocorrencia;
    final (st, cor) = visualStatusOcorrencia(o.status);
    final selo = Selo(cor: cor, texto: st);
    return CartaoBase(
      corBorda: o.urgente ? Cores.problema.withValues(alpha: 0.5) : null,
      onTap: () => _detalhe(context, ref, o),
      padding: const EdgeInsets.all(14),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(color: Cores.fundoDe(o.urgente ? Cores.problema : Cores.marca), borderRadius: BorderRadius.circular(Medidas.raioPequeno)),
          child: Icon(iconeTipoOcorrencia(o.tipo), color: o.urgente ? Cores.problema : Cores.marca, size: 22),
        ),
        const SizedBox(width: Medidas.espacoM),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
              TextoPartes('${o.categoria}${o.maquinaNome == null ? '' : ' · ${o.maquinaNome}'}', style: const TextStyle(fontWeight: FontWeight.w800)),
              if (o.urgente) const Selo(cor: Cores.problema, texto: 'Urgente', forte: true),
              if (o.bloqueouMaquina) const Selo(cor: Cores.problema, texto: 'Bloqueou'),
              if (o.confirmacoes > 1) Selo(cor: Cores.marca, texto: '+${qtd(o.confirmacoes - 1, 'confirmou', 'confirmaram')}'),
              if (o.respostaApto != null) const Selo(cor: Cores.semRegistro, texto: 'Apartamento respondeu', icone: Icons.reply_rounded),
              selo,
            ]),
            const SizedBox(height: 2),
            TextoPartes('${nomeTipoOcorrencia(o.tipo)} · Ap ${o.relatorApto ?? '—'} (${o.relatorNome}) · ${Fmt.relativo(o.criadaEm, agora)}', style: const TextStyle(color: Cores.textoSuave, fontSize: 12.5, fontWeight: FontWeight.w600)),
            if (!compacto && o.deducao != null) ...[
              const SizedBox(height: 6),
              Text('Dedução: ${o.deducao}', style: const TextStyle(fontSize: 13, fontStyle: FontStyle.italic)),
            ],
            if (!compacto && o.respostaApto != null) ...[
              const SizedBox(height: 6),
              Text('Ap ${o.aptoProvavel ?? '—'} respondeu: "${o.respostaApto}"', maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Cores.semRegistro)),
            ],
          ]),
        ),
      ]),
    );
  }

  void _detalhe(BuildContext context, WidgetRef ref, Ocorrencia o) {
    final repo = ref.read(lavanderonRepositoryProvider);
    final sessao = ref.read(sessaoProvider);
    final resolve = sessao.pode(Permissoes.ocorrenciasResolver);
    final resp = TextEditingController(text: o.resposta);

    /// Muda o andamento, avisa quem relatou e fecha a folha.
    Future<bool> mudar(BuildContext c, StatusOcorrencia novo) async {
      await repo.atualizarOcorrencia(o.id, novo, resposta: resp.text.trim().isEmpty ? null : resp.text.trim());
      if (c.mounted) Navigator.pop(c);
      return true;
    }

    abrirFolha<void>(
      context,
      (c) => SafeArea(
        child: Padding(
          padding: Medidas.folha,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(o.categoria, style: Theme.of(c).textTheme.titleLarge),
            TextoPartes('${nomeTipoOcorrencia(o.tipo)}${o.maquinaNome == null ? '' : ' · ${o.maquinaNome}'}', style: const TextStyle(color: Cores.textoSuave, fontWeight: FontWeight.w700)),
            const SizedBox(height: Medidas.espacoM),
            LinhaInfo(Icons.person_rounded, 'Relatado por ${o.relatorNome} · Ap ${o.relatorApto ?? '—'} · ${nomeOrigem(o.origem)}'),
            LinhaInfo(Icons.schedule_rounded, '${Fmt.dataLonga(o.criadaEm)} às ${Fmt.hora(o.criadaEm)}'),
            if (o.descricao != null) LinhaInfo(Icons.notes_rounded, o.descricao!),
            if (o.deducao != null) ...[
              const SizedBox(height: 10),
              FaixaAlerta(
                cor: Cores.semRegistro,
                icone: Icons.psychology_alt_rounded,
                titulo: o.deducaoConfiavel ? 'Dedução do sistema (confiável)' : 'Dedução do sistema (só uma pista)',
                texto: '${o.deducao}${o.aptoProvavel == null ? '' : ' · Ap provável: ${o.aptoProvavel}'}',
              ),
            ],
            if (o.respostaApto != null) ...[const SizedBox(height: 10), FaixaAlerta(cor: Cores.marca, icone: Icons.reply_rounded, titulo: 'Resposta do Ap ${o.aptoProvavel ?? '—'} ao aviso de conduta', texto: o.respostaApto)],
            const SizedBox(height: Medidas.espacoM),
            if (o.aptoProvavel != null)
              if (o.avisoCondutaEnviado)
                LinhaInfo(Icons.mark_email_read_rounded, 'Aviso de conduta enviado ao Ap ${o.aptoProvavel}${o.respostaApto == null ? ', ainda sem resposta' : ''}', cor: Cores.livre)
              else if (sessao.pode(Permissoes.condutaAvisar))
                BotaoAcao(
                      rotulo: 'Avisar o Ap ${o.aptoProvavel} ("o síndico foi informado")',
                      icone: Icons.gavel_rounded,
                      estilo: EstiloBotao.contorno,
                      cor: Cores.semRegistro,
                      onPressed: () async {
                        await repo.enviarAvisoConduta(o.id);
                        if (c.mounted) Navigator.pop(c);
                        return true;
                      },
                      sucesso: 'Aviso de conduta enviado. Não é penalidade.',
                    ),
            const SizedBox(height: Medidas.espacoM),
            if (!resolve) ...[
              if (o.resposta != null) LinhaInfo(Icons.admin_panel_settings_rounded, 'Resposta ao morador: ${o.resposta}'),
              const Text('Você pode ver as ocorrências, mas não mudar.', style: TextStyle(color: Cores.textoSuave)),
            ] else ...[
              TextField(controller: resp, maxLines: 2, maxLength: 500, decoration: const InputDecoration(labelText: 'Resposta ao morador', counterText: '')),
              const SizedBox(height: Medidas.espacoM),
              Row(children: [
                Expanded(
                  child: BotaoAcao(
                    rotulo: 'Em andamento',
                    estilo: EstiloBotao.contorno,
                    onPressed: () => mudar(c, StatusOcorrencia.emAndamento),
                    sucesso: 'Ocorrência em andamento. O morador foi avisado.',
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: BotaoAcao(
                    rotulo: 'Resolvida',
                    cor: Cores.livre,
                    onPressed: () => mudar(c, StatusOcorrencia.resolvida),
                    sucesso: 'Ocorrência resolvida. O morador foi avisado.',
                  ),
                ),
              ]),
              if (o.aberta)
                BotaoAcao(
                  rotulo: 'Descartar (relato indevido ou duplicado)',
                  estilo: EstiloBotao.texto,
                  onPressed: () async {
                    final ok = await confirmar(c, titulo: 'Descartar esta ocorrência?', texto: 'Ela sai da lista de abertas e quem relatou recebe um aviso de que foi encerrada.', sim: 'Descartar', perigo: true);
                    return ok && c.mounted ? mudar(c, StatusOcorrencia.descartada) : false;
                  },
                  sucesso: 'Ocorrência descartada.',
                ),
            ],
          ]),
        ),
      ),
    );
  }
}

class OcorrenciasSindicoTela extends ConsumerStatefulWidget {
  const OcorrenciasSindicoTela({super.key});
  @override
  ConsumerState<OcorrenciasSindicoTela> createState() => _OcorrenciasSindicoState();
}

class _OcorrenciasSindicoState extends ConsumerState<OcorrenciasSindicoTela> {
  TipoOcorrencia? _tipo;
  bool _soAbertas = true;
  @override
  Widget build(BuildContext context) {
    final agora = ref.horaDaTela();
    final dados = ref.watch(ocorrenciasProvider);
    final todas = dados.value ?? const <Ocorrencia>[];
    final daSituacao = todas.where((o) => !_soAbertas || o.aberta).toList();
    final abertas = todas.where((o) => o.aberta).length;
    final lista = daSituacao
        .where((o) => _tipo == null || o.tipo == _tipo)
        .sortedBy((o) => o.criadaEm)
        .reversed
        .toList();
    return PaginaSindico(titulo: 'Ocorrências', subtitulo: 'Problemas, uso indevido e roupas', sobDemanda: true, filhos: [
      // Duas perguntas separadas: a situação e o tipo.
      Align(
        alignment: Alignment.centerLeft,
        child: SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: [
            ButtonSegment(value: true, label: Text('Abertas ($abertas)')),
            ButtonSegment(value: false, label: Text('Todas (${todas.length})')),
          ],
          selected: {_soAbertas},
          onSelectionChanged: (s) => setState(() => _soAbertas = s.first),
        ),
      ),
      const SizedBox(height: Medidas.espacoP),
      // No celular, uma fileira só que rola de lado: cinco linhas de filtros
      // empurravam a lista para fora da tela.
      GrupoChips(umaLinha: true, children: [
        ChoiceChip(label: const Text('Qualquer tipo'), selected: _tipo == null, onSelected: (_) => setState(() => _tipo = null)),
        for (final t in TipoOcorrencia.values)
          ChoiceChip(
            showCheckmark: false, avatar: Icon(iconeTipoOcorrencia(t), size: 18, color: _tipo == t ? Colors.white : Cores.marca),
            label: Text('${nomeTipoOcorrencia(t)} (${daSituacao.where((o) => o.tipo == t).length})'),
            selected: _tipo == t,
            onSelected: (_) => setState(() => _tipo = t),
          ),
      ]),
      const SizedBox(height: Medidas.espacoM),
      if (lista.isEmpty)
        dados.hasError
            ? ErroAmigavel(erro: dados.error!, onTentar: () => ref.invalidate(ocorrenciasProvider))
            : CarregandoOuNada(
                carregando: !dados.hasValue,
                vazio: EstadoVazio(icone: Icons.assignment_turned_in_rounded, titulo: _soAbertas ? 'Nenhuma ocorrência aberta' : 'Nenhuma ocorrência'),
              ),
      for (final o in lista) Padding(padding: const EdgeInsets.only(bottom: Medidas.entreCartoes), child: CartaoOcorrencia(ocorrencia: o, agora: agora)),
    ]);
  }
}
