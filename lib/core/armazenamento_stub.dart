final _memoria = <String, String>{};

String? lerLocal(String chave) => _memoria[chave];

/// Devolve `false` se não coube (cota do navegador).
bool gravarLocal(String chave, String valor) {
  _memoria[chave] = valor;
  return true;
}

void apagarLocal(String chave) => _memoria.remove(chave);

void trocarEndereco(String caminho) {}

void recarregarPagina() {}
