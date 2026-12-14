import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/texto.dart' show qtd;
import '../../dominio.dart';
import '../../tema/tema.dart';
import '../../util/fmt.dart';
import '../../widgets/base.dart';
import '../morador/mais_telas.dart' show corStatusSugestao, nomeStatusSugestao;
import 'sindico_shell.dart';

enum _Filtro { novas, andamento, encerradas, todas }

/// Sugestões dos moradores: o síndico vê os votos, muda o andamento e
/// responde (quem sugeriu é avisado). Sem `comunicados.publicar`, só lê.
class SugestoesSindicoTela extends ConsumerStatefulWidget {
  const SugestoesSindicoTela({super.key});
  @override
  ConsumerState<SugestoesSindicoTela> createState() => _SugestoesSindicoState();
}

class _SugestoesSindicoState extends ConsumerState<SugestoesSindicoTela> {
  _Filtro _filtro = _Filtro.todas;

  static bool _cabe(_Filtro f, StatusSugestao s) => switch (f) {
        _Filtro.novas => s == StatusSugestao.recebida,
        _Filtro.andamento => s == StatusSugestao.emAvaliacao || s == StatusSugestao.planejada,
        _Filtro.encerradas => s == StatusSugestao.implementada || s == StatusSugestao.recusada,
        _Filtro.todas => true,
      };

  static String _nome(_Filtro f) => switch (f) {
        _Filtro.novas => 'Novas',
        _Filtro.andamento => 'Em andamento',
        _Filtro.encerradas => 'Encerradas',
        _Filtro.todas => 'Todas',
      };

  @override
  Widget build(BuildContext context) {
    final agora = ref.horaDaTela();
    final dados = ref.watch(sugestoesProvider);
    final todas = dados.value ?? const <Sugestao>[];
    final lista = todas.where((s) => _cabe(_filtro, s.status)).sortedByCompare((s) => s, (Sugestao a, Sugestao b) {
      final c = b.votos.compareTo(a.votos);
      return c != 0 ? c : b.criadaEm.compareTo(a.criadaEm);
    });
    final pode = ref.watch(sessaoProvider).pode(Permissoes.comunicadosPublicar);
    return PaginaSindico(
      titulo: 'Sugestões',
      subtitulo: 'Ideias dos moradores, das mais votadas para as menos',
      filhos: [
        GrupoChips(umaLinha: true, children: [
          for (final f in [_Filtro.todas, _Filtro.novas, _Filtro.andamento, _Filtro.encerradas])
            ChoiceChip(
              label: Text('${_nome(f)} (${todas.where((s) => _cabe(f, s.status)).length})'),
              selected: _filtro == f,
              onSelected: (_) => setState(() => _filtro = f),
            ),
        ]),
        const SizedBox(height: Medidas.espaco),
        if (lista.isEmpty)
          dados.hasError
              ? ErroAmigavel(erro: dados.error!, onTentar: () => ref.invalidate(sugestoesProvider))
              : CarregandoOuNada(
                  carregando: !dados.hasValue,
                  vazio: todas.isEmpty
                      ? const EstadoVazio(icone: Icons.lightbulb_outline_rounded, titulo: 'Nenhuma sugestão ainda', texto: 'Quando um morador enviar uma ideia, ela aparece aqui.')
                      : const EstadoVazio(icone: Icons.filter_list_off_rounded, titulo: 'Nenhuma sugestão nesse filtro'),
                ),
        for (final s in lista)
          Padding(
            padding: const EdgeInsets.only(bottom: Medidas.entreCartoes),
            child: CartaoBase(
              onTap: pode ? () => _responder(s) : null,
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(
                  width: 52,
                  child: Column(children: [
                    const Icon(Icons.thumb_up_alt_rounded, color: Cores.marca, size: 22),
                    Text('${s.votos}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
                    Text(s.votos == 1 ? 'voto' : 'votos', style: const TextStyle(color: Cores.textoSuave, fontSize: 12)),
                  ]),
                ),
                const SizedBox(width: Medidas.espacoM),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Wrap(spacing: 8, runSpacing: 6, children: [Selo(cor: corStatusSugestao(s.status), texto: nomeStatusSugestao(s.status)), Selo(cor: Cores.marca, texto: s.categoria)]),
                    const SizedBox(height: Medidas.espacoP),
                    Text(s.titulo, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5)),
                    if (s.descricao.isNotEmpty) Text(s.descricao, style: const TextStyle(color: Cores.textoSuave)),
                    const SizedBox(height: 4),
                    TextoPartes('Ap ${s.aptoAutor} · ${Fmt.relativo(s.criadaEm, agora)}', style: const TextStyle(color: Cores.textoSuave, fontSize: 12.5, fontWeight: FontWeight.w600)),
                    if (s.resposta != null) ...[
                      const SizedBox(height: Medidas.espacoP),
                      Text('Sua resposta: ${s.resposta}', style: const TextStyle(fontWeight: FontWeight.w600, fontStyle: FontStyle.italic)),
                    ],
                  ]),
                ),
                if (pode) const Icon(Icons.chevron_right_rounded, color: Cores.textoSuave),
              ]),
            ),
          ),
      ],
    );
  }

  Future<void> _responder(Sugestao s) async {
    final ok = await abrirFolha<bool>(context, (_) => _FolhaResposta(s));
    if (ok == true && mounted) mostrarSucesso(context, 'Resposta salva. O Ap ${s.aptoAutor} foi avisado.');
  }
}

class _FolhaResposta extends ConsumerStatefulWidget {
  const _FolhaResposta(this.s);
  final Sugestao s;
  @override
  ConsumerState<_FolhaResposta> createState() => _FolhaRespostaState();
}

class _FolhaRespostaState extends ConsumerState<_FolhaResposta> {
  late StatusSugestao _status = widget.s.status;
  late final _texto = TextEditingController(text: widget.s.resposta);

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  bool get _mudou => _status != widget.s.status || _texto.text.trim() != (widget.s.resposta ?? '');

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Padding(
          padding: Medidas.folha,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(widget.s.titulo, style: Theme.of(context).textTheme.titleLarge),
            TextoPartes('Ap ${widget.s.aptoAutor} · ${qtd(widget.s.votos, 'voto')}', style: const TextStyle(color: Cores.textoSuave, fontWeight: FontWeight.w700)),
            if (widget.s.descricao.isNotEmpty) ...[const SizedBox(height: Medidas.espacoP), Text(widget.s.descricao)],
            const SizedBox(height: Medidas.espaco),
            const Text('Andamento', style: TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: Medidas.espacoP),
            GrupoChips(children: [
              for (final st in StatusSugestao.values) ChoiceChip(label: Text(nomeStatusSugestao(st)), selected: _status == st, onSelected: (_) => setState(() => _status = st)),
            ]),
            const SizedBox(height: Medidas.espaco),
            TextField(
              controller: _texto,
              maxLines: 3,
              maxLength: 400,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Resposta (todos os moradores veem)'),
            ),
            const SizedBox(height: Medidas.espacoP),
            BotaoAcao(
              rotulo: 'Salvar e avisar o morador',
              icone: Icons.send_rounded,
              onPressed: !_mudou
                  ? null
                  : () async {
                      await ref.read(lavanderonRepositoryProvider).responderSugestao(widget.s.id, _status, resposta: _texto.text.trim());
                      if (context.mounted) Navigator.pop(context, true);
                      return true;
                    },
            ),
          ]),
        ),
      );
}
