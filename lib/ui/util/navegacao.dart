import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../../core/navegador.dart';

/// Telas do morador que são abas da barra: trocar de aba recomeça o caminho.
const _abasMorador = {'/m/inicio', '/m/reservar', '/m/noticias', '/m/tutoriais', '/m/mais'};

/// Abre uma tela do morador por cima da atual, para o voltar (da tela, do
/// navegador ou do Android) devolver a pessoa exatamente de onde ela veio.
void abrirTela(BuildContext context, String rota) {
  final router = GoRouter.of(context);
  // Dois toques rápidos no mesmo cartão não abrem a tela duas vezes.
  if (router.state.uri.toString() == rota) return;
  if (_abasMorador.contains(Uri.parse(rota).path)) {
    router.go(rota);
  } else {
    router.push(rota);
  }
}

/// Volta para a tela de origem. Quem abriu a página direto por um link (o QR
/// de uma máquina, por exemplo) não tem para onde voltar: vai para o Início.
void voltarTela(BuildContext context) {
  final router = GoRouter.of(context);
  if (!router.canPop()) return router.go('/m/inicio');
  voltarNoNavegador(() {
    if (router.canPop()) router.pop();
  });
}
