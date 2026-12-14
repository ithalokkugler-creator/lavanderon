/// O que o app pede ao navegador: baixar arquivo, imprimir, avisar em segundo
/// plano (notificação, som e título da aba). Fora da web (testes), só anota o
/// que seria feito.
library;

export 'navegador_stub.dart'
    if (dart.library.js_interop) 'navegador_web.dart';
export 'navegador_tipos.dart';
