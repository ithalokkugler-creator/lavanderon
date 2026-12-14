import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/navegador.dart';
import '../../../core/texto.dart' show qtd;
import '../../../domain/exportar.dart';
import '../../dominio.dart';
import '../../tema/tema.dart';
import '../../util/fmt.dart';
import '../../widgets/base.dart';

/// Período máximo de uma planilha (um ano).
const _maximoDias = 366;

/// Janela "Exportar reservas": escolhe o período e baixa o CSV.
Future<void> exportarReservas(BuildContext context) async {
  final msg = await showDialog<String>(context: context, builder: (_) => const _JanelaExportar());
  if (msg != null && context.mounted) mostrarSucesso(context, msg);
}

/// Reservas que começam entre [de] e [ate] (os dois dias entram).
Future<List<Reserva>> reservasDoPeriodo(LavanderonRepository repo, DateTime de, DateTime ate) async {
  final porId = <String, Reserva>{};
  for (var d = inicioDoDia(de); !d.isAfter(inicioDoDia(ate)); d = d.add(const Duration(days: 1))) {
    for (final r in await repo.reservasDoDia(d).first) {
      // A que virou a noite aparece nos dois dias: conta no que começou.
      if (inicioDoDia(r.inicio) == d) porId[r.id] = r;
    }
  }
  return porId.values.toList();
}

class _JanelaExportar extends ConsumerStatefulWidget {
  const _JanelaExportar();
  @override
  ConsumerState<_JanelaExportar> createState() => _JanelaExportarState();
}

class _JanelaExportarState extends ConsumerState<_JanelaExportar> {
  late final DateTime _hoje = inicioDoDia(ref.read(lavanderonRepositoryProvider).agoraAtual);
  late DateTime _de = dataComo(_hoje, _hoje.year, _hoje.month);
  late DateTime _ate = _hoje;

  late final List<(String, DateTime, DateTime)> _prontos = [
    ('Este mês', dataComo(_hoje, _hoje.year, _hoje.month), _hoje),
    ('Mês passado', dataComo(_hoje, _hoje.year, _hoje.month - 1), dataComo(_hoje, _hoje.year, _hoje.month, 0)),
    ('Últimos 30 dias', dataComo(_hoje, _hoje.year, _hoje.month, _hoje.day - 29), _hoje),
  ];

  bool get _outro => !_prontos.any((p) => p.$2 == _de && p.$3 == _ate);

  Future<void> _escolher() async {
    DateTime local(DateTime d) => DateTime(d.year, d.month, d.day);
    final cfg = ref.read(configProvider).value ?? const ConfigRegras();
    final p = await showDateRangePicker(
      context: context,
      initialDateRange: DateTimeRange(start: local(_de), end: local(_ate)),
      firstDate: DateTime(_hoje.year - 3),
      lastDate: DateTime(_hoje.year, _hoje.month, _hoje.day + cfg.antecedenciaDias),
      helpText: 'Período da planilha',
      saveText: 'Usar',
    );
    if (p == null || !mounted) return;
    setState(() {
      _de = dataComo(_hoje, p.start.year, p.start.month, p.start.day);
      _ate = dataComo(_hoje, p.end.year, p.end.month, p.end.day);
    });
  }

  Future<bool> _baixar() async {
    if (_ate.difference(_de).inDays >= _maximoDias) {
      throw const AppErro('PERIODO', 'Escolha no máximo um ano de cada vez.');
    }
    final lista = await reservasDoPeriodo(ref.read(lavanderonRepositoryProvider), _de, _ate);
    if (lista.isEmpty) throw const AppErro('VAZIO', 'Não há nenhuma reserva nesse período.');
    baixarArquivo(nomeArquivoReservas(ref.read(condoAbertoProvider), _de, _ate), 'text/csv', csvReservas(lista));
    if (mounted) Navigator.pop(context, 'Planilha baixada com ${qtd(lista.length, 'reserva')}.');
    return true;
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        scrollable: true,
        title: const Text('Exportar reservas'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Text('Uma planilha com apartamento, máquina, horário e situação de cada reserva. Abre no Excel e no Google Planilhas.', style: TextStyle(color: Cores.textoSuave)),
              const SizedBox(height: Medidas.espaco),
              const Text('Período', style: TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: Medidas.espacoP),
              GrupoChips(children: [
                for (final (nome, de, ate) in _prontos)
                  ChoiceChip(
                    label: Text(nome),
                    selected: _de == de && _ate == ate,
                    onSelected: (_) => setState(() {
                      _de = de;
                      _ate = ate;
                    }),
                  ),
                ChoiceChip(label: const Text('Escolher datas'), selected: _outro, onSelected: (_) => _escolher()),
              ]),
              const SizedBox(height: Medidas.espacoM),
              LinhaInfo(Icons.date_range_rounded, '${_data(_de)} até ${_data(_ate)}'),
              const LinhaInfo(Icons.lock_outline_rounded, 'A planilha tem nomes de moradores: guarde com cuidado.'),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
          BotaoAcao(rotulo: 'Baixar CSV', icone: Icons.download_rounded, expandir: false, onPressed: _baixar),
        ],
      );

  static String _data(DateTime d) => '${Fmt.dataCurta(d)}/${d.year}';
}
