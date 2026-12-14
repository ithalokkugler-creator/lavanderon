import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../widgets/base.dart';
import '../widgets/logo.dart';

/// Endereço que não existe no app (link antigo ou digitado errado).
class PaginaNaoEncontrada extends StatelessWidget {
  const PaginaNaoEncontrada({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const LogoCicloCerto(altura: 30),
                EstadoVazio(
                  icone: Icons.link_off_rounded,
                  titulo: 'Esta página não existe',
                  texto: 'O endereço pode estar errado ou ter mudado.',
                  acao: 'Ir para o início',
                  onAcao: () => context.go('/'),
                ),
              ]),
            ),
          ),
        ),
      );
}
