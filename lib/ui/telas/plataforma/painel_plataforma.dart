import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/texto.dart' show qtd;
import '../../dominio.dart';
import '../../tema/tema.dart';
import '../../util/fmt.dart';
import '../../widgets/base.dart';
import '../../widgets/kpi.dart';
import '../sindico/sindico_shell.dart';
import 'plataforma_shell.dart';

class PainelPlataformaTela extends ConsumerWidget {
  const PainelPlataformaTela({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final condos = ref.watch(condominiosPlataformaProvider).value ?? const <ResumoCondominio>[];
    final registros = ref.watch(auditoriaProvider(null)).value ?? const <RegistroAuditoria>[];
    final ativos = condos.where((c) => !c.suspenso).toList();
    int soma(int Function(ResumoCondominio) f) => condos.fold(0, (t, c) => t + f(c));
    final atencao = condos.where(precisaAtencao).toList();
    final carregando = condos.where((c) => c.carregando).length;

    return PaginaSindico(
      titulo: 'Plataforma',
      subtitulo: 'Todos os condomínios atendidos pela CicloCerto.',
      acoes: [
        FilledButton.icon(onPressed: () => context.go('/plataforma/novo'), icon: const Icon(Icons.add_business_rounded), label: const Text('Novo condomínio')),
      ],
      filhos: [
        GradeKpis([
          Kpi(valor: '${ativos.length}', rotulo: ativos.length == 1 ? 'Condomínio ativo' : 'Condomínios ativos', icone: Icons.apartment_rounded, cor: Cores.marca, sub: condos.length > ativos.length ? qtd(condos.length - ativos.length, 'suspenso') : null),
          Kpi(valor: '${soma((c) => c.apartamentos)}', rotulo: 'Apartamentos', icone: Icons.door_front_door_rounded, cor: Cores.aguaEscura, sub: carregando > 0 ? 'carregando ${qtd(carregando, 'condomínio')}…' : null),
          Kpi(valor: '${soma((c) => c.moradores)}', rotulo: 'Moradores cadastrados', icone: Icons.people_alt_rounded, cor: Cores.livre, sub: soma((c) => c.pedidosAcesso) > 0 ? qtd(soma((c) => c.pedidosAcesso), 'pedido de acesso', 'pedidos de acesso') : null),
          Kpi(valor: '${soma((c) => c.reservasHoje)}', rotulo: 'Reservas hoje', icone: Icons.event_available_rounded, cor: Cores.reservada),
        ]),
        const SizedBox(height: Medidas.espaco),
        LayoutBuilder(builder: (context, c) {
          final atencaoW = _Atencao(atencao, carregando: carregando);
          final atividades = _Atividades(registros.take(8).toList(), condos);
          return c.maxWidth >= 1000
              ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: atencaoW), const SizedBox(width: Medidas.espaco), Expanded(child: atividades)])
              : Column(children: [atencaoW, const SizedBox(height: Medidas.espaco), atividades]);
        }),
      ],
    );
  }
}

class _Atencao extends StatelessWidget {
  const _Atencao(this.condos, {this.carregando = 0});
  final List<ResumoCondominio> condos;
  final int carregando;

  @override
  Widget build(BuildContext context) => CartaoBase(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Precisa de atenção', style: Theme.of(context).textTheme.titleMedium),
          const Text('Suspensos, sem equipe ou com ocorrências abertas.', style: TextStyle(color: Cores.textoSuave, fontSize: 13)),
          const SizedBox(height: Medidas.espacoP),
          if (condos.isEmpty && carregando > 0)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 18),
              child: Center(child: Text('Carregando os condomínios…', style: TextStyle(color: Cores.textoSuave))),
            )
          else if (condos.isEmpty)
            const EstadoVazio(icone: Icons.thumb_up_alt_rounded, titulo: 'Tudo em ordem')
          else
            for (final c in condos)
              ListTile(
                contentPadding: EdgeInsets.zero,
                onTap: () => context.go('/plataforma/condominio/${c.id}'),
                leading: Icon(
                  c.suspenso ? Icons.pause_circle_rounded : (c.semEquipe ? Icons.person_off_rounded : Icons.assignment_late_rounded),
                  color: c.suspenso ? Cores.problema : Cores.reservada,
                ),
                title: Text(c.nome, style: const TextStyle(fontWeight: FontWeight.w800)),
                subtitle: TextoPartes([
                  if (c.suspenso) 'Suspenso',
                  if (c.semEquipe) 'Sem síndico cadastrado${c.convitesPendentes > 0 ? ' (convite enviado)' : ''}',
                  if (c.ocorrenciasAbertas > 0) qtd(c.ocorrenciasAbertas, 'ocorrência aberta', 'ocorrências abertas'),
                ].join(' · ')),
                trailing: const Icon(Icons.chevron_right),
              ),
        ]),
      );
}

class _Atividades extends StatelessWidget {
  const _Atividades(this.registros, this.condos);
  final List<RegistroAuditoria> registros;
  final List<ResumoCondominio> condos;

  @override
  Widget build(BuildContext context) => CartaoBase(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text('Últimas atividades', style: Theme.of(context).textTheme.titleMedium)),
            TextButton(onPressed: () => context.go('/plataforma/auditoria'), child: const Text('Ver tudo')),
          ]),
          if (registros.isEmpty)
            const EstadoVazio(icone: Icons.history_rounded, titulo: 'Nada por aqui ainda', texto: 'O que você fizer na plataforma aparece nesta lista.'),
          for (final r in registros)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(iconeAuditoria(r.acao), size: 20, color: Cores.textoSuave),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(r.detalhe, style: const TextStyle(fontWeight: FontWeight.w700)),
                    TextoPartes('${r.autor} · ${Fmt.dataCurta(r.quando)}, ${Fmt.hora(r.quando)}', style: const TextStyle(color: Cores.textoSuave, fontSize: 12.5)),
                  ]),
                ),
              ]),
            ),
        ]),
      );
}

IconData iconeAuditoria(String acao) => switch (acao.split('.').first) {
      'condominio' => Icons.apartment_rounded,
      'equipe' => Icons.group_rounded,
      'tarefa' => Icons.auto_fix_high_rounded,
      'suporte' => Icons.support_agent_rounded,
      'modelo' => Icons.library_books_rounded,
      _ => Icons.settings_rounded,
    };
