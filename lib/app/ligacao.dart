import 'dart:ui' show ViewFocusEvent;

import 'package:flutter/widgets.dart';

/// Ao abrir a página, o navegador avisa que ela ganhou o foco antes de existir
/// o primeiro desenho. O Flutter então procura o primeiro campo medindo telas
/// que ainda não têm tamanho e dá erro ("RenderBox was not laid out"). Aqui o
/// aviso espera o primeiro desenho.
class LigacaoCicloCerto extends WidgetsFlutterBinding {
  bool _desenhou = false;

  @override
  void attachRootWidget(Widget rootWidget) {
    super.attachRootWidget(rootWidget);
    addPostFrameCallback((_) => _desenhou = true);
  }

  @override
  void handleViewFocusChanged(ViewFocusEvent event) {
    if (_desenhou) return super.handleViewFocusChanged(event);
    addPostFrameCallback((_) => super.handleViewFocusChanged(event));
  }
}
