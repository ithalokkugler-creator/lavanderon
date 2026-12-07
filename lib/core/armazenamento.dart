/// Guarda pequenos textos no próprio aparelho (no navegador, o
/// `localStorage`). Fora da web (testes), fica só na memória.
library;

export 'armazenamento_stub.dart'
    if (dart.library.js_interop) 'armazenamento_web.dart';
