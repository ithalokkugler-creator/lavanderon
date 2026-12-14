import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../dominio.dart';
import '../../estado.dart';
import '../../tema/tema.dart';
import '../../util/fmt.dart';
import '../../widgets/base.dart';
import 'shell_morador.dart';

/// Avisos de conduta recebidos pelo apartamento, com espaço para a versão de
/// quem mora nele (RN-29). Não mostra quem relatou nem o texto do relato, que
/// poderia entregar a pessoa.
class CondutaTela extends ConsumerWidget {
  const CondutaTela({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ctx = ref.watch(contextoAcaoProvider);
    if (ctx == null) return const SizedBox();
    final agora = ref.horaDaTela();
    final avisos = ref.watch(avisosCondutaProvider(ctx.aptoId));
    final lista = avisos.value ?? const <Ocorrencia>[];
    return PaginaMorador(titulo: 'Avisos de conduta', subtitulo: 'Do síndico para o Ap ${ctx.aptoId}', voltar: true, filhos: [
      if (lista.isEmpty)
        CarregandoOuNada(
          carregando: avisos.isLoading && !avisos.hasValue,
          vazio: const EstadoVazio(icone: Icons.verified_user_outlined, titulo: 'Nenhum aviso de conduta', texto: 'Se o síndico avisar algo sobre o uso da lavanderia, aparece aqui e você pode responder.'),
        )
      else ...[
        const Text('Aviso não é multa: é o espaço para você contar a sua versão. A resposta vai para o síndico; os outros apartamentos não veem.', style: TextStyle(color: Cores.textoSuave)),
        const SizedBox(height: Medidas.espacoM),
        for (final o in lista)
          Padding(padding: const EdgeInsets.only(bottom: 12), child: _CartaoConduta(key: ValueKey(o.id), ocorrencia: o, ctx: ctx, agora: agora)),
      ],
    ]);
  }
}

/// Frase própria, e não a categoria do registro: "(relato do dono)" contaria
/// quem reclamou.
String oQueHouve(Ocorrencia o) => switch (o.tipo) {
      TipoOcorrencia.roupaRetirada when o.categoria.contains('secadora') => 'Roupa de outro morador colocada na secadora',
      TipoOcorrencia.roupaRetirada => 'Roupa de outro morador retirada antes do prazo',
      TipoOcorrencia.roupaEsquecida => 'Roupa esquecida na máquina',
      TipoOcorrencia.usoIndevido => 'Máquina usada fora do horário reservado',
      _ => 'Problema no uso da lavanderia',
    };

class _CartaoConduta extends ConsumerStatefulWidget {
  const _CartaoConduta({super.key, required this.ocorrencia, required this.ctx, required this.agora});
  final Ocorrencia ocorrencia;
  final ContextoAcao ctx;
  final DateTime agora;
  @override
  ConsumerState<_CartaoConduta> createState() => _CartaoCondutaState();
}

class _CartaoCondutaState extends ConsumerState<_CartaoConduta> {
  final _texto = TextEditingController();
  bool _mudando = false;

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final o = widget.ocorrencia;
    final respondido = o.respostaApto != null && !_mudando;
    return CartaoBase(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.gavel_rounded, color: Cores.problema),
          const SizedBox(width: Medidas.espacoM),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(oQueHouve(o), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5)),
              TextoPartes(
                [if (o.maquinaNome != null) o.maquinaNome!, '${Fmt.dia(o.criadaEm, widget.agora)}, ${Fmt.hora(o.criadaEm)}'].join(' · '),
                style: const TextStyle(color: Cores.textoSuave, fontWeight: FontWeight.w600, fontSize: 13),
              ),
            ]),
          ),
          if (!o.aberta) const Selo(cor: Cores.livre, texto: 'Encerrado'),
        ]),
        const SizedBox(height: Medidas.espacoM),
        if (respondido) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: Cores.fundoDe(Cores.marca), borderRadius: BorderRadius.circular(Medidas.raioPequeno)),
            child: Text('Sua resposta: ${o.respostaApto}', style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
          if (o.aberta)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => setState(() {
                  _texto.text = o.respostaApto!;
                  _mudando = true;
                }),
                child: const Text('Mudar a resposta'),
              ),
            ),
        ] else if (o.aberta) ...[
          TextField(
            controller: _texto,
            minLines: 2,
            maxLines: 5,
            maxLength: 500,
            decoration: const InputDecoration(labelText: 'Sua versão', hintText: 'Ex.: cheguei atrasado e a máquina ainda estava batendo', alignLabelWithHint: true),
          ),
          const SizedBox(height: 4),
          BotaoAcao(
            rotulo: 'Responder ao síndico',
            icone: Icons.send_rounded,
            onPressed: () async {
              if (_texto.text.trim().isEmpty) throw const AppErro('RESPOSTA', 'Escreva a sua resposta.');
              exigirMesmaPessoa(ref, widget.ctx);
              await ref.read(lavanderonRepositoryProvider).responderAvisoConduta(o.id, _texto.text.trim(), quem: widget.ctx.quem);
              if (mounted) setState(() => _mudando = false);
              return true;
            },
            sucesso: 'Resposta enviada ao síndico.',
          ),
        ],
      ]),
    );
  }
}
