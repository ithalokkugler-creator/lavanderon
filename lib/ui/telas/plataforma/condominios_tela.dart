import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/texto.dart' show normalizarTexto, qtd;
import '../../dominio.dart';
import '../../tema/tema.dart';
import '../../widgets/base.dart';
import '../sindico/sindico_shell.dart';
import 'plataforma_shell.dart';

class CondominiosTela extends ConsumerStatefulWidget {
  const CondominiosTela({super.key});
  @override
  ConsumerState<CondominiosTela> createState() => _CondominiosTelaState();
}

enum _Filtro { todos, ativos, suspensos, atencao }

class _CondominiosTelaState extends ConsumerState<CondominiosTela> {
  String _busca = '';
  _Filtro _filtro = _Filtro.todos;

  @override
  Widget build(BuildContext context) {
    final todos = ref.watch(condominiosPlataformaProvider).value ?? const <ResumoCondominio>[];
    final b = normalizarTexto(_busca);
    final lista = todos.where((c) {
      if (b.isNotEmpty && !normalizarTexto(c.nome).contains(b) && !c.id.contains(b)) return false;
      return switch (_filtro) {
        _Filtro.todos => true,
        _Filtro.ativos => !c.suspenso,
        _Filtro.suspensos => c.suspenso,
        _Filtro.atencao => precisaAtencao(c),
      };
    }).toList();

    return PaginaSindico(
      titulo: 'Condomínios',
      subtitulo: qtd(todos.length, 'condomínio'),
      acoes: [
        FilledButton.icon(onPressed: () => context.go('/plataforma/novo'), icon: const Icon(Icons.add_business_rounded), label: const Text('Novo condomínio')),
      ],
      filhos: [
        Wrap(spacing: 12, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
          SizedBox(
            width: 360,
            child: TextField(
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Buscar por nome ou código'),
              onChanged: (v) => setState(() => _busca = v),
            ),
          ),
          SegmentedButton<_Filtro>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: _Filtro.todos, label: RotuloBotao('Todos')),
              ButtonSegment(value: _Filtro.ativos, label: RotuloBotao('Ativos')),
              ButtonSegment(value: _Filtro.suspensos, label: RotuloBotao('Suspensos')),
              ButtonSegment(value: _Filtro.atencao, label: RotuloBotao('Atenção')),
            ],
            selected: {_filtro},
            onSelectionChanged: (s) => setState(() => _filtro = s.first),
          ),
        ]),
        const SizedBox(height: Medidas.espaco),
        if (lista.isEmpty)
          const EstadoVazio(icone: Icons.apartment_rounded, titulo: 'Nenhum condomínio encontrado')
        else
          for (final c in lista)
            Padding(
              padding: const EdgeInsets.only(bottom: Medidas.entreCartoes),
              child: CartaoBase(
                onTap: () => context.go('/plataforma/condominio/${c.id}'),
                child: Row(children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(color: Cores.fundoDe(c.suspenso ? Cores.problema : Cores.marca), borderRadius: BorderRadius.circular(Medidas.raioMedio)),
                    child: Icon(Icons.apartment_rounded, color: c.suspenso ? Cores.problema : Cores.marca),
                  ),
                  const SizedBox(width: Medidas.espacoM),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                        Text(c.nome, style: Theme.of(context).textTheme.titleMedium),
                        SeloSituacao(c),
                        if (c.demonstracao) const Selo(cor: Cores.semRegistro, texto: 'Demonstração'),
                        if (c.ocorrenciasAbertas > 0) Selo(cor: Cores.reservada, texto: '${c.ocorrenciasAbertas} ocorr.', icone: Icons.assignment_late_rounded),
                      ]),
                      const SizedBox(height: 2),
                      TextoPartes(
                        c.carregando ? '/c/${c.id} · carregando…' : '/c/${c.id} · ${qtd(c.apartamentos, 'apto')} · ${c.lavadoras} lav. + ${c.secadoras} sec. · ${qtd(c.moradores, 'morador', 'moradores')} · equipe: ${c.equipe}',
                        style: const TextStyle(color: Cores.textoSuave, fontSize: 13),
                      ),
                    ]),
                  ),
                  const Icon(Icons.chevron_right),
                ]),
              ),
            ),
      ],
    );
  }
}
