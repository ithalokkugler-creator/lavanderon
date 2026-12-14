import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../dominio.dart';
import '../../tema/tema.dart';
import '../../widgets/base.dart';
import '../sindico/sindico_shell.dart';
import 'ficha_condominio.dart' show LinhaAuditoria;

/// Tudo o que a plataforma fez, do mais novo ao mais antigo (item 1.7).
class AuditoriaTela extends ConsumerStatefulWidget {
  const AuditoriaTela({super.key});
  @override
  ConsumerState<AuditoriaTela> createState() => _AuditoriaTelaState();
}

class _AuditoriaTelaState extends ConsumerState<AuditoriaTela> {
  String? _condo;

  @override
  Widget build(BuildContext context) {
    final condos = ref.watch(condominiosPlataformaProvider).value ?? const <ResumoCondominio>[];
    final nomes = {for (final c in condos) c.id: c.nome};
    final registros = ref.watch(auditoriaProvider(_condo)).value ?? const <RegistroAuditoria>[];
    return PaginaSindico(
      titulo: 'Auditoria',
      subtitulo: 'Registro de tudo o que a plataforma fez. Nada aqui é apagado.',
      filhos: [
        // O rótulo do campo sobe acima da borda: sem esta folga encosta no texto.
        const SizedBox(height: Medidas.espacoP),
        Align(
          alignment: Alignment.centerLeft,
          child: SizedBox(
            width: 320,
            child: DropdownButtonFormField<String?>(
              isExpanded: true,
              initialValue: _condo,
              decoration: const InputDecoration(labelText: 'Condomínio'),
              items: [
                const DropdownMenuItem(value: null, child: Text('Todos')),
                for (final c in condos) DropdownMenuItem(value: c.id, child: Text(c.nome)),
              ],
              onChanged: (v) => setState(() => _condo = v),
            ),
          ),
        ),
        const SizedBox(height: Medidas.espacoM),
        CartaoBase(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (registros.isEmpty) const EstadoVazio(icone: Icons.history_rounded, titulo: 'Nada registrado'),
            for (final r in registros) LinhaAuditoria(r, condominio: r.condoId == null ? null : nomes[r.condoId] ?? r.condoId),
          ]),
        ),
      ],
    );
  }
}
