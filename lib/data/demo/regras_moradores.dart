import 'package:collection/collection.dart';

import '../../core/texto.dart';
import '../../domain/app_erro.dart';
import '../../domain/models/models.dart';
import 'estado_demo.dart';

/// Cadastro de moradores pelo síndico e pedidos de acesso (item 0.7).
class RegrasMoradores {
  RegrasMoradores(this.e);
  final EstadoDemo e;

  Apartamento _apto(String entrada) =>
      e.aptoPorRotulo(entrada) ?? (throw EstadoDemo.aptoInexistente);

  static String nomeLimpo(String nome) {
    final n = nome.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (n.isEmpty) {
      throw const AppErro('NOME_VAZIO', 'Informe o primeiro nome.');
    }
    if (n.length > 40) {
      throw const AppErro('NOME_LONGO', 'Use só o primeiro nome (até 40 letras).');
    }
    return n;
  }

  Morador? _mesmoNome(String aptoId, String nome, {String? exceto}) {
    final alvo = normalizarTexto(nome);
    return e.moradores.firstWhereOrNull((m) =>
        m.aptoId == aptoId &&
        m.id != exceto &&
        normalizarTexto(m.nome) == alvo);
  }

  void _sincronizarNomes(String aptoId) {
    final i = e.apartamentos.indexWhere((a) => a.id == aptoId);
    if (i < 0) return;
    e.apartamentos[i] = e.apartamentos[i].copyWith(moradoresNomes: [
      for (final m in e.moradores)
        if (m.aptoId == aptoId && m.ativo) m.nome,
    ]);
  }

  Morador cadastrar(String apto, String nome) {
    final a = _apto(apto);
    final n = nomeLimpo(nome);
    if (_mesmoNome(a.id, n) != null) {
      throw AppErro('DUPLICADO', 'Já existe "$n" no ${e.nomeApto(a.id)}.');
    }
    final m = Morador(id: e.novoId('m'), aptoId: a.id, nome: n);
    e.moradores.add(m);
    _sincronizarNomes(a.id);
    return m;
  }

  void editar(String id, String nome) {
    final i = e.moradores.indexWhere((m) => m.id == id);
    if (i < 0) {
      throw const AppErro('NAO_ENCONTRADO', 'Morador não encontrado.');
    }
    final n = nomeLimpo(nome);
    final atual = e.moradores[i];
    if (_mesmoNome(atual.aptoId, n, exceto: id) != null) {
      throw AppErro('DUPLICADO', 'Já existe "$n" no ${e.nomeApto(atual.aptoId)}.');
    }
    e.moradores[i] = atual.copyWith(nome: n);
    _sincronizarNomes(atual.aptoId);
  }

  /// Apaga o cadastro (guarda o mínimo de dados pessoais). As reservas do
  /// apartamento continuam; quem estava logado com esse nome perde o acesso.
  void remover(String id) {
    final m = e.moradores.firstWhereOrNull((m) => m.id == id);
    if (m == null) {
      throw const AppErro('NAO_ENCONTRADO', 'Morador não encontrado.');
    }
    e.moradores.remove(m);
    _sincronizarNomes(m.aptoId);
  }

  void pedir(String apto, String nome, String? obs) {
    final a = _apto(apto);
    final n = nomeLimpo(nome);
    if (_mesmoNome(a.id, n) != null) {
      throw AppErro('JA_CADASTRADO',
          '"$n" já tem cadastro no ${e.nomeApto(a.id)}. Use Entrar.');
    }
    final alvo = normalizarTexto(n);
    final repetido = e.pedidos.any(
        (p) => p.aptoId == a.id && normalizarTexto(p.nome) == alvo);
    if (repetido) return; // já está na fila do síndico
    final o = obs?.trim();
    e.pedidos.add(PedidoAcesso(
      id: e.novoId('p'),
      aptoId: a.id,
      nome: n,
      obs: o == null || o.isEmpty ? null : o,
      em: e.agora,
    ));
    e.avisar(
      'sindico',
      'Pedido de acesso',
      '$n (${e.nomeApto(a.id)}) pediu acesso ao CicloCerto.${o != null && o.isNotEmpty ? ' Obs.: $o' : ''}',
      CategoriaAviso.sistema,
    );
  }

  PedidoAcesso _pedido(String id) =>
      e.pedidos.firstWhereOrNull((p) => p.id == id) ??
      (throw const AppErro('NAO_ENCONTRADO',
          'Esse pedido já foi respondido.'));

  void aprovar(String pedidoId) {
    final p = _pedido(pedidoId);
    e.pedidos.remove(p);
    if (_mesmoNome(p.aptoId, p.nome) == null) {
      e.moradores.add(Morador(id: e.novoId('m'), aptoId: p.aptoId, nome: p.nome));
      _sincronizarNomes(p.aptoId);
    }
    e.avisar(
      p.aptoId,
      'Acesso liberado',
      '${p.nome}, seu cadastro foi aprovado. Entre com o apartamento e o seu primeiro nome.',
      CategoriaAviso.sistema,
    );
  }

  void recusar(String pedidoId) => e.pedidos.remove(_pedido(pedidoId));

  ResultadoImportacao importar(String texto) {
    var adicionados = 0;
    final ignorados = <String>[];
    final linhas = texto.split(RegExp(r'\r?\n'));
    for (var i = 0; i < linhas.length; i++) {
      final linha = linhas[i].trim();
      if (linha.isEmpty) continue;
      final partes = linha.split(RegExp(r'\s*[;\t,]\s*'));
      if (partes.length < 2 || partes[0].isEmpty || partes[1].isEmpty) {
        // Cabeçalho da planilha ("apartamento;nome") é ignorado sem aviso.
        if (i == 0) continue;
        ignorados.add('Linha ${i + 1}: use "apartamento;nome".');
        continue;
      }
      try {
        cadastrar(partes[0], partes[1]);
        adicionados++;
      } on AppErro catch (erro) {
        final cabecalho = i == 0 && erro.codigo == 'APTO_INEXISTENTE';
        if (!cabecalho) ignorados.add('Linha ${i + 1} (${partes[0]}; ${partes[1]}): ${erro.mensagem}');
      }
    }
    return ResultadoImportacao(adicionados: adicionados, ignorados: ignorados);
  }
}
