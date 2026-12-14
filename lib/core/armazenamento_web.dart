import 'package:web/web.dart' as web;

String? lerLocal(String chave) {
  try {
    return web.window.localStorage.getItem(chave);
  } catch (_) {
    return null;
  }
}

/// Devolve `false` se não coube (cota do navegador) ou se o navegador
/// bloqueia o armazenamento (aba anônima de alguns navegadores).
bool gravarLocal(String chave, String valor) {
  try {
    web.window.localStorage.setItem(chave, valor);
    return true;
  } catch (_) {
    return false;
  }
}

void apagarLocal(String chave) {
  try {
    web.window.localStorage.removeItem(chave);
  } catch (_) {}
}

/// Troca o endereço mostrado no navegador sem recarregar (ex.: tirar o
/// `#/convite/...` depois de aceitar o convite).
void trocarEndereco(String caminho) {
  try {
    web.window.history.replaceState(null, '', caminho);
  } catch (_) {}
}

/// Abre o app de novo, para pegar a versão publicada.
void recarregarPagina() => web.window.location.reload();
