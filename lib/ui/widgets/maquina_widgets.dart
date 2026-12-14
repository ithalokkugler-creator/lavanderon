import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/texto.dart' show qtd;
import '../dominio.dart';
import '../tema/tema.dart';
import '../util/fmt.dart';
import 'base.dart';
import 'icone_tipo.dart';

export 'icone_tipo.dart';

String nomeTipo(TipoMaquina t, {bool plural = false}) =>
    t == TipoMaquina.lavadora ? (plural ? 'Lavadoras' : 'Lavadora') : (plural ? 'Secadoras' : 'Secadora');
String verboTipo(TipoMaquina t) => t == TipoMaquina.lavadora ? 'Lavar' : 'Secar';

/// Como uma máquina deve aparecer agora: cor, ícone, rótulo e detalhe.
class VisualMaquina {
  const VisualMaquina(this.cor, this.icone, this.rotulo, this.detalhe, {this.restante, this.minha = false});
  final Color cor;
  final IconData icone;
  final String rotulo;
  final String detalhe;
  final Duration? restante;

  /// Está reservada, em uso ou com a roupa do apartamento de quem olha.
  final bool minha;
  bool get disponivel => cor == Cores.livre;
}

/// [meuApto]: apartamento de quem olha, para dizer "Sua reserva" no lugar do
/// número. Só nas telas do morador.
VisualMaquina visualMaquina(Maquina m, DateTime agora, {String? meuApto}) {
  bool meu(String? apto) => meuApto != null && apto == meuApto;
  switch (m.status) {
    case StatusMaquina.desativada:
      return const VisualMaquina(Cores.indisponivel, Icons.block, 'Desativada', 'Fora de uso');
    case StatusMaquina.manutencao:
      final prev = m.indisponivelAte == null ? 'sem previsão' : 'previsão ${Fmt.dataCurta(m.indisponivelAte!)}';
      return VisualMaquina(Cores.indisponivel, Icons.build_rounded, 'Manutenção', '${m.motivoIndisponivel ?? 'Em manutenção'} · $prev');
    case StatusMaquina.bloqueadaHoje:
      final ate = m.indisponivelAte == null ? '' : ' · até ${Fmt.hora(m.indisponivelAte!)}';
      return VisualMaquina(Cores.problema, Icons.warning_rounded, 'Com problema', '${m.motivoIndisponivel ?? 'Bloqueada'}$ate');
    case StatusMaquina.disponivel:
      break;
  }
  switch (m.situacao) {
    case SituacaoMaquina.livre when m.fechada:
      return const VisualMaquina(Cores.indisponivel, Icons.lock_clock_rounded, 'Fechada', 'A lavanderia está fechada');
    case SituacaoMaquina.livre:
      return VisualMaquina(Cores.livre, Icons.check_circle_rounded, 'Livre',
          m.livreAte == null ? 'Livre pelo resto do dia' : 'Livre até ${Fmt.hora(m.livreAte!)}${meu(m.proximaReservaApto) && m.livreAte == m.proximaReservaInicio ? ', sua reserva' : ''}');
    case SituacaoMaquina.reservada:
      final ini = m.proximaReservaInicio;
      final ap = m.aptoAtual ?? m.proximaReservaApto;
      return VisualMaquina(Cores.reservada, Icons.schedule_rounded, meu(ap) ? 'Sua reserva' : 'Reservada',
          [if (ini != null) Fmt.hora(ini), if (ap != null) meu(ap) ? 'Você' : 'Ap $ap'].join(' · '),
          minha: meu(ap));
    case SituacaoMaquina.emUso:
      final fim = m.previsaoFim;
      final rest = fim?.difference(agora);
      final minha = meu(m.aptoAtual) && !m.roupaDeOutroMorador;
      return VisualMaquina(Cores.emUso, Icons.autorenew_rounded,
          m.roupaDeOutroMorador ? 'Em uso (roupa de outro morador)' : (minha ? 'Em uso por você' : 'Em uso'),
          fim == null ? (minha ? 'Você' : 'Ap ${m.aptoAtual ?? '—'}') : 'Pronta ${Fmt.relativo(fim, agora)}',
          restante: rest, minha: minha);
    case SituacaoMaquina.aguardandoRetirada:
      final minha = meu(m.aptoAtual);
      return VisualMaquina(Cores.pronta, Icons.notifications_active_rounded, minha ? 'Sua roupa pronta' : 'Pronta',
          '${minha ? 'Esperando você' : 'Falta retirar'}${m.previsaoFim == null ? '' : ' desde ${Fmt.hora(m.previsaoFim!)}'}',
          minha: minha);
    case SituacaoMaquina.ocupadaSemRegistro:
      return const VisualMaquina(Cores.semRegistro, Icons.report_rounded, 'Ocupada', 'Uso não registrado');
  }
}

class IconeMaquina extends StatelessWidget {
  const IconeMaquina(this.tipo, {super.key, this.cor = Cores.marca, this.tamanho = 44});
  final TipoMaquina tipo;
  final Color cor;
  final double tamanho;
  @override
  Widget build(BuildContext context) => Container(
        width: tamanho,
        height: tamanho,
        decoration: BoxDecoration(color: Cores.fundoDe(cor), borderRadius: BorderRadius.circular(tamanho * 0.32)),
        alignment: Alignment.center,
        child: IconeTipo(tipo, cor: cor, tamanho: tamanho * 0.58),
      );
}

/// Cartão de máquina do painel ao vivo. A situação ("Livre", "Em uso") é o
/// que se lê primeiro: letra grande, com ícone e cor. A altura segue o
/// conteúdo.
class CartaoMaquina extends StatelessWidget {
  const CartaoMaquina({super.key, required this.maquina, required this.agora, this.onTap, this.grande = false, this.escala = 1, this.meuApto});
  final Maquina maquina;
  final DateTime agora;
  final VoidCallback? onTap;

  /// Painel do tablet, para ler de longe. [escala] aumenta mais, se couber.
  final bool grande;
  final double escala;

  /// Ver [visualMaquina].
  final String? meuApto;

  @override
  Widget build(BuildContext context) {
    final v = visualMaquina(maquina, agora, meuApto: meuApto);
    final e = escala;
    final tamStatus = (grande ? 23.0 : 18.0) * e;
    final estiloStatus = TextStyle(color: v.cor, fontWeight: FontWeight.w900, fontSize: tamStatus, height: 1.2);
    // "Em uso (roupa de outro morador)" não cabe em uma linha.
    final longo = v.rotulo.length > 16;
    final restante = v.restante;
    return CartaoBase(
      onTap: onTap,
      raio: Medidas.raioMedio + 2,
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: grande ? 10 : 12),
      cor: v.minha ? Cores.fundoDe(Cores.marca) : null,
      corBorda: v.minha ? Cores.marca : v.cor.withValues(alpha: 0.35),
      // No alto: quando o vizinho é mais alto, os nomes continuam alinhados.
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          IconeMaquina(maquina.tipo, cor: v.cor, tamanho: (grande ? 28 : 30) * e),
          const SizedBox(width: Medidas.espacoP),
          Expanded(
            child: Text(maquina.nome,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: (grande ? 17 : 14) * e, height: 1.2)),
          ),
        ]),
        SizedBox(height: grande ? 4 : 8),
        Row(children: [
          if (restante != null && !restante.isNegative)
            // O anel enche conforme o ciclo anda; os minutos estão no detalhe.
            AnelCronometro(restante: restante, total: Duration(minutes: maquina.cicloMin), cor: v.cor, tamanho: tamStatus + 1, textoCentral: const SizedBox())
          else
            Icon(v.icone, color: v.cor, size: tamStatus + 3),
          const SizedBox(width: 6),
          Expanded(
            child: longo
                ? Text(v.rotulo, maxLines: 2, overflow: TextOverflow.ellipsis, style: estiloStatus.copyWith(fontSize: tamStatus * 0.78))
                : FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(v.rotulo, maxLines: 1, softWrap: false, style: estiloStatus),
                  ),
          ),
        ]),
        const SizedBox(height: 2),
        TextoPartes(v.detalhe,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: Cores.textoSuave, fontSize: (grande ? 15 : 13) * e, fontWeight: FontWeight.w700, height: 1.3)),
        if (maquina.alerta != null && maquina.status == StatusMaquina.disponivel) ...[
          const SizedBox(height: 4),
          Row(children: [
            const Icon(Icons.info_outline, size: 14, color: Cores.reservada),
            const SizedBox(width: 4),
            Expanded(child: Text(maquina.alerta!, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: Cores.reservada, fontWeight: FontWeight.w700))),
          ]),
        ],
      ]),
    );
  }
}

/// Cartões em linhas: todos da mesma linha com a mesma altura, a do maior
/// conteúdo. Em duas colunas, o que sobra no fim ocupa a linha toda em vez de
/// deixar um buraco.
class LinhasIguais extends StatelessWidget {
  const LinhasIguais({super.key, required this.colunas, required this.children, this.espaco = Medidas.espacoM, this.alturaMin = 0});
  final int colunas;
  final List<Widget> children;
  final double espaco, alturaMin;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (var i = 0; i < children.length; i += colunas)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : espaco),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: alturaMin),
              child: IntrinsicHeight(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (var j = 0; j < colunas; j++)
                    if (i + j < children.length || colunas > 2) ...[
                      if (j > 0) SizedBox(width: espaco),
                      Expanded(child: i + j < children.length ? children[i + j] : const SizedBox()),
                    ],
                ]),
              ),
            ),
          ),
      ]);
}

/// Quantas colunas para [n] cartões quando cabem até [cabem]: prefere encher a
/// última linha a espremer mais cartões. Com 6 máquinas dá 2, 3 ou 6, nunca
/// 4 + 2.
int colunasPara(int n, int cabem) {
  if (cabem <= 1) return 1;
  if (n <= 2) return 2;
  final maximo = math.min(n, cabem);
  var melhor = 2;
  var menor = double.infinity;
  for (var c = 2; c <= maximo; c++) {
    final sobra = (c - n % c) % c;
    // Cada coluna a menos pesa um nada mais que um lugar vazio: no empate,
    // ganha a fileira mais larga.
    final custo = sobra + (maximo - c) * 1.01;
    if (custo < menor) {
      menor = custo;
      melhor = c;
    }
  }
  return melhor;
}

/// Grade responsiva de cartões de máquinas de um tipo.
class GradeMaquinas extends StatelessWidget {
  const GradeMaquinas({super.key, required this.maquinas, required this.agora, required this.onTap, this.grande = false, this.escala = 1, this.alturaMin = 0, this.meuApto});
  final List<Maquina> maquinas;
  final DateTime agora;
  final void Function(Maquina) onTap;
  final bool grande;
  final double escala, alturaMin;
  final String? meuApto;

  static const _espaco = 10.0;

  /// Colunas para uma largura, contando a letra do aparelho: aumentada, os
  /// cartões precisam ser mais largos (no limite, um por linha).
  static int colunas(BuildContext context, double largura, int n, {bool grande = false}) {
    final letra = (MediaQuery.textScalerOf(context).scale(10) / 10).clamp(1.0, 2.0);
    final minimo = (grande ? 172.0 : 150.0) * letra;
    final cabem = ((largura + _espaco) / (minimo + _espaco)).floor();
    return colunasPara(n, letra > 1.35 ? cabem : math.max(2, cabem).clamp(2, 6));
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, c) => LinhasIguais(
          colunas: colunas(context, c.maxWidth, maquinas.length, grande: grande),
          espaco: _espaco,
          alturaMin: alturaMin,
          children: [
            for (final m in maquinas)
              CartaoMaquina(key: ValueKey(m.id), maquina: m, agora: agora, grande: grande, escala: escala, meuApto: meuApto, onTap: () => onTap(m)),
          ],
        ),
      );
}

/// Anel de progresso com o tempo restante no centro.
class AnelCronometro extends StatelessWidget {
  const AnelCronometro({super.key, required this.restante, required this.total, required this.cor, this.tamanho = 44, this.grosso = false, this.textoCentral});
  final Duration restante;
  final Duration total;
  final Color cor;
  final double tamanho;
  final bool grosso;
  final Widget? textoCentral;

  @override
  Widget build(BuildContext context) {
    final p = total.inSeconds == 0 ? 0.0 : (1 - restante.inSeconds / total.inSeconds).clamp(0.0, 1.0);
    return SizedBox.square(
      dimension: tamanho,
      child: Stack(alignment: Alignment.center, children: [
        SizedBox.expand(
          child: CircularProgressIndicator(
            value: p,
            strokeWidth: grosso ? tamanho * 0.07 : tamanho * 0.13,
            // Traço todo dentro do quadrado: não encosta no texto ao lado.
            strokeAlign: CircularProgressIndicator.strokeAlignInside,
            strokeCap: StrokeCap.round,
            // Translúcido: aparece também no cartão azul da própria pessoa, em
            // que o anel recém-ligado parecia um espaço vazio.
            backgroundColor: cor.withValues(alpha: 0.28),
            color: cor,
          ),
        ),
        textoCentral ??
            Text('${math.max(0, restante.inMinutes + (restante.inSeconds % 60 > 0 ? 1 : 0))}′',
                style: TextStyle(fontSize: tamanho * 0.28, fontWeight: FontWeight.w900, color: cor)),
      ]),
    );
  }
}

/// Legenda de cores do painel.
class LegendaStatus extends StatelessWidget {
  const LegendaStatus({super.key});
  @override
  Widget build(BuildContext context) => Wrap(spacing: 14, runSpacing: 6, children: const [
        _ItemLegenda(Cores.livre, 'Livre'),
        _ItemLegenda(Cores.reservada, 'Reservada'),
        _ItemLegenda(Cores.emUso, 'Em uso'),
        _ItemLegenda(Cores.pronta, 'Pronta'),
        _ItemLegenda(Cores.problema, 'Com problema'),
        _ItemLegenda(Cores.indisponivel, 'Manutenção'),
      ]);
}

class _ItemLegenda extends StatelessWidget {
  const _ItemLegenda(this.cor, this.texto);
  final Color cor;
  final String texto;
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 10, height: 10, decoration: BoxDecoration(color: cor, shape: BoxShape.circle)),
        const SizedBox(width: 6),
        Text(texto, style: const TextStyle(fontSize: 12.5, color: Cores.textoSuave, fontWeight: FontWeight.w700)),
      ]);
}

/// Máquinas de um tipo que aparecem no painel, na ordem da lavanderia.
List<Maquina> maquinasDoPainel(List<Maquina> todas, TipoMaquina tipo) =>
    todas.where((m) => m.tipo == tipo && m.status != StatusMaquina.desativada).toList()..sort((a, b) => a.ordem.compareTo(b.ordem));

/// Seção com título "Lavadoras"/"Secadoras" + contagem de livres.
class SecaoMaquinas extends StatelessWidget {
  const SecaoMaquinas({super.key, required this.tipo, required this.maquinas, required this.agora, required this.onTap, this.grande = false, this.escala = 1, this.alturaMin = 0, this.meuApto});
  final TipoMaquina tipo;
  final List<Maquina> maquinas;
  final DateTime agora;
  final void Function(Maquina) onTap;

  /// Ver [CartaoMaquina].
  final bool grande;
  final double escala;

  /// Altura mínima de cada linha de cartões (o tablet enche a parede).
  final double alturaMin;
  final String? meuApto;
  @override
  Widget build(BuildContext context) {
    final lista = maquinasDoPainel(maquinas, tipo);
    final livres = lista.where((m) => visualMaquina(m, agora).disponivel).length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.only(bottom: Medidas.espacoP),
        child: Wrap(spacing: Medidas.espacoP, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
          IconeTipo(tipo, cor: Cores.marca, tamanho: 22),
          Text(nomeTipo(tipo, plural: true), style: Theme.of(context).textTheme.titleMedium?.copyWith(height: 1.2, fontSize: grande ? 17 : null)),
          Selo(cor: livres > 0 ? Cores.livre : Cores.problema, texto: qtd(livres, 'livre')),
        ]),
      ),
      GradeMaquinas(maquinas: lista, agora: agora, onTap: onTap, grande: grande, escala: escala, alturaMin: alturaMin, meuApto: meuApto),
    ]);
  }
}
