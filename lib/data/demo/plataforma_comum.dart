import 'package:collection/collection.dart';

import '../../domain/app_erro.dart';
import '../../domain/lavanderon_repository.dart';
import '../../domain/models/models.dart';
import 'estado_demo.dart';

/// Contas da Área da Plataforma usadas igualmente pela demonstração
/// (`DemoPlataformaRepository`) e pela nuvem (`FirestorePlataformaRepository`):
/// o resumo de cada condomínio e as tarefas em massa. Tudo parte do estado
/// do motor de cada condomínio.

/// Um condomínio aberto: o código, o motor e o estado dele.
typedef CondoAberto = ({String id, LavanderonRepository motor, EstadoDemo estado});

ResumoCondominio resumoDoEstado(
  EstadoDemo e, {
  required String id,
  required DateTime criadoEm,
  required String chave,
  required int equipe,
  required int convitesPendentes,
}) {
  final info = e.info;
  final agora = e.agora;
  bool hoje(DateTime d) =>
      d.year == agora.year && d.month == agora.month && d.day == agora.day;
  return ResumoCondominio(
    id: id,
    nome: info.nome,
    nomeCurto: info.nomeCurto,
    situacao: info.suspensao != null
        ? SituacaoCondominio.suspenso
        : SituacaoCondominio.ativo,
    mensagemSuspensao: info.suspensao,
    criadoEm: criadoEm,
    chave: chave,
    apartamentos: e.apartamentos.where((a) => a.existe).length,
    moradores: e.moradores.where((m) => m.ativo).length,
    lavadoras:
        e.maquinas.values.where((m) => m.tipo == TipoMaquina.lavadora).length,
    secadoras:
        e.maquinas.values.where((m) => m.tipo == TipoMaquina.secadora).length,
    ocorrenciasAbertas:
        e.ocorrencias.where((o) => o.status == StatusOcorrencia.aberta).length,
    pedidosAcesso: e.pedidos.length,
    reservasHoje: e.reservas.values
        .where((r) => hoje(r.inicio) && r.status != StatusReserva.cancelada)
        .length,
    equipe: equipe,
    convitesPendentes: convitesPendentes,
    personalizadas: Set.of(e.personalizadas),
    demonstracao: info.demonstracao,
  );
}

/// Confere o pedido (valores dentro dos limites técnicos, comunicado
/// preenchido...). Lança [AppErro] com a mensagem para a tela.
void conferirPedido(PedidoTarefa p) {
  final campo = p.campoRegra;
  if (p.tipo != TipoTarefa.comunicado && campo == null) {
    throw const AppErro('NAO_PERMITIDO', 'Escolha a regra.');
  }
  if (p.tipo == TipoTarefa.regra) {
    final v = p.valor;
    if (v == null || v < campo!.min || v > campo.max) {
      throw AppErro('NAO_PERMITIDO',
          '${campo!.rotulo} deve ficar entre ${campo.formatar(campo.min)} e ${campo.formatar(campo.max)}.');
    }
  }
  if (p.tipo == TipoTarefa.trava) {
    final f = p.faixa;
    if (f == null || f.min > f.max || f.min < campo!.min || f.max > campo.max) {
      throw AppErro('NAO_PERMITIDO',
          'A faixa deve ficar entre ${campo!.formatar(campo.min)} e ${campo.formatar(campo.max)}.');
    }
  }
  if (p.tipo == TipoTarefa.comunicado &&
      ((p.titulo ?? '').trim().isEmpty || (p.corpo ?? '').trim().isEmpty)) {
    throw const AppErro(
        'NAO_PERMITIDO', 'Escreva o título e o texto do comunicado.');
  }
  if (p.escopo == EscopoTarefa.selecionados && p.condominios.isEmpty) {
    throw const AppErro('NAO_PERMITIDO', 'Escolha pelo menos um condomínio.');
  }
}

/// A prévia: o que acontece em cada condomínio.
List<ItemTarefa> itensDaTarefa(PedidoTarefa p, Iterable<CondoAberto> condos) {
  conferirPedido(p);
  final campo = p.campoRegra;
  String faixaTexto(FaixaRegra? f) => f == null
      ? 'sem faixa'
      : f.travada
          ? 'travada'
          : '${campo!.formatar(f.min)} a ${campo.formatar(f.max)}';

  final itens = <ItemTarefa>[];
  for (final c in condos.sortedBy((c) => c.estado.nome)) {
    if (p.escopo == EscopoTarefa.selecionados && !p.condominios.contains(c.id)) {
      continue;
    }
    final e = c.estado;
    final nome = e.nome;
    if (e.info.suspensao != null) {
      itens.add(ItemTarefa(
          condoId: c.id, nome: nome, situacao: SituacaoItem.fora, mensagem: 'Suspenso'));
      continue;
    }
    switch (p.tipo) {
      case TipoTarefa.regra:
        final atual = campo!.ler(e.config);
        final situacao = atual == p.valor
            ? SituacaoItem.igual
            : p.escopo == EscopoTarefa.padrao && e.personalizadas.contains(campo.chave)
                ? SituacaoItem.mantem
                : SituacaoItem.muda;
        itens.add(ItemTarefa(
            condoId: c.id,
            nome: nome,
            situacao: situacao,
            antes: campo.formatar(atual),
            depois: campo.formatar(p.valor!)));
      case TipoTarefa.trava:
        final atual = e.travas.de(campo!.chave);
        final igual = atual != null &&
            atual.min == p.faixa!.min &&
            atual.max == p.faixa!.max &&
            atual.travada == p.faixa!.travada;
        itens.add(ItemTarefa(
            condoId: c.id,
            nome: nome,
            situacao: igual ? SituacaoItem.igual : SituacaoItem.muda,
            antes: faixaTexto(atual),
            depois: faixaTexto(p.faixa)));
      case TipoTarefa.comunicado:
        itens.add(ItemTarefa(
            condoId: c.id, nome: nome, situacao: SituacaoItem.muda, depois: 'publicar'));
    }
  }
  return itens;
}

/// Aplica a tarefa num condomínio. Devolve o valor de antes (para o
/// desfazer): o número da regra, a faixa (`FaixaRegra?`) ou `null`.
Future<Object?> aplicarTarefa(PedidoTarefa p, CondoAberto c) async {
  final campo = p.campoRegra;
  switch (p.tipo) {
    case TipoTarefa.regra:
      final cfg = c.estado.config;
      final antes = campo!.ler(cfg);
      await c.motor.atualizarConfigPlataforma(campo.escrever(cfg, p.valor!));
      return antes;
    case TipoTarefa.trava:
      final t = c.estado.travas;
      final antes = t.de(campo!.chave);
      await c.motor.atualizarTravas(t.com(campo.chave, p.faixa));
      return antes;
    case TipoTarefa.comunicado:
      await c.motor.publicarNoticia(
          titulo: p.titulo!.trim(),
          corpo: p.corpo!.trim(),
          prioridade: PrioridadeNoticia.importante);
      return null;
  }
}

/// Volta o valor de [antes]. Devolve `false` quando alguém mudou a regra
/// depois da tarefa (o valor novo é mantido).
Future<bool> desfazerTarefa(PedidoTarefa p, CondoAberto c, Object? antes) async {
  final campo = p.campoRegra!;
  switch (p.tipo) {
    case TipoTarefa.regra:
      final cfg = c.estado.config;
      // Sem o valor de antes (gravação perdida) ou mudado depois: mantém.
      if (antes is! int || campo.ler(cfg) != p.valor) return false;
      await c.motor.atualizarConfigPlataforma(campo.escrever(cfg, antes));
    case TipoTarefa.trava:
      await c.motor.atualizarTravas(c.estado.travas.com(campo.chave, antes as FaixaRegra?));
    case TipoTarefa.comunicado:
      break;
  }
  return true;
}

/// Executa a tarefa em todos os condomínios da prévia. [aoAvancar] recebe
/// os itens a cada condomínio concluído (a nuvem grava o andamento).
Future<({List<ItemTarefa> itens, Map<String, Object?> antes})> executarTarefa(
  PedidoTarefa p,
  List<ItemTarefa> previa,
  CondoAberto? Function(String condoId) abrir, {
  Future<void> Function(List<ItemTarefa> itens, Map<String, Object?> antes)? aoAvancar,
}) async {
  final saida = [...previa];
  final antes = <String, Object?>{};
  for (var i = 0; i < saida.length; i++) {
    final item = saida[i];
    if (item.situacao != SituacaoItem.muda) continue;
    try {
      final c = abrir(item.condoId);
      if (c == null) {
        throw const AppErro('NAO_ENCONTRADO', 'Condomínio não encontrado.');
      }
      antes[item.condoId] = await aplicarTarefa(p, c);
      saida[i] = item.copyWith(aplicado: true);
    } catch (e) {
      // Um condomínio com problema não para os outros.
      saida[i] = item.copyWith(situacao: SituacaoItem.erro, mensagem: _mensagem(e));
    }
    try {
      await aoAvancar?.call(saida, antes);
    } catch (_) {
      // O andamento é gravado de novo no fim.
    }
  }
  return (itens: saida, antes: antes);
}

/// Desfaz uma tarefa concluída. Devolve os itens atualizados.
Future<List<ItemTarefa>> desfazerItens(
  TarefaEmMassa t,
  Map<String, Object?> antes,
  CondoAberto? Function(String condoId) abrir,
) async {
  final saida = <ItemTarefa>[];
  for (final item in t.itens) {
    try {
      final c = item.aplicado ? abrir(item.condoId) : null;
      if (c == null) {
        saida.add(item);
        continue;
      }
      final voltou = await desfazerTarefa(t.pedido, c, antes[item.condoId]);
      saida.add(voltou
          ? item.copyWith(situacao: SituacaoItem.desfeito, aplicado: false)
          : item.copyWith(mensagem: 'Mudou depois; mantido'));
    } catch (e) {
      saida.add(item.copyWith(situacao: SituacaoItem.erro, mensagem: _mensagem(e)));
    }
  }
  return saida;
}

String _mensagem(Object e) =>
    e is AppErro ? e.mensagem : 'Não foi possível aplicar neste condomínio.';

/// Confere o convite antes de gravar. Devolve o e-mail normalizado.
String conferirConvite(NovoConvite n, {required Iterable<MembroCondominio> membros}) {
  final email = n.email.trim().toLowerCase();
  if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
    throw const AppErro('NAO_PERMITIDO', 'Confira o e-mail.');
  }
  if (n.nome.trim().isEmpty) {
    throw const AppErro('NAO_PERMITIDO', 'Escreva o nome da pessoa.');
  }
  if (!papeisEquipe.contains(n.papel)) {
    throw const AppErro('NAO_PERMITIDO', 'Escolha o papel da pessoa.');
  }
  if (membros.any((m) => m.ativo && m.email == email)) {
    throw const AppErro('JA_EXISTE', 'Essa pessoa já faz parte da equipe.');
  }
  return email;
}

/// Confere o pedido de "Novo condomínio".
String conferirNovoCondominio(NovoCondominio dados) {
  final codigo = dados.codigo.trim().toLowerCase();
  if (!codigoValido(codigo)) {
    throw const AppErro('NAO_PERMITIDO',
        'Use de 3 a 30 letras minúsculas, números ou hífen no código (ex.: "aurora").');
  }
  final d = dados.definicao;
  if (d.nome.trim().isEmpty || d.nomeCurto.trim().isEmpty) {
    throw const AppErro('NAO_PERMITIDO', 'Preencha o nome do condomínio.');
  }
  if (d.apartamentos.isEmpty) {
    throw const AppErro('NAO_PERMITIDO', 'O condomínio precisa de apartamentos.');
  }
  if (d.maquinas.isEmpty) {
    throw const AppErro(
        'NAO_PERMITIDO', 'O condomínio precisa de pelo menos uma máquina.');
  }
  return codigo;
}
