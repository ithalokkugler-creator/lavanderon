/// Catálogo de permissões da equipe de um condomínio (seção 4.2) e os
/// pacotes prontos (seção 4.3). Os nomes são os mesmos gravados em
/// `condominios/{c}/membros/{uid}.permissoes` e conferidos pelas regras do
/// Firestore.
abstract final class Permissoes {
  static const agendaVer = 'agenda.ver';
  static const reservasGerenciar = 'reservas.gerenciar';
  static const maquinasOperar = 'maquinas.operar';
  static const ocorrenciasResolver = 'ocorrencias.resolver';
  static const condutaAvisar = 'conduta.avisar';
  static const apartamentosSuspender = 'apartamentos.suspender';
  static const moradoresGerenciar = 'moradores.gerenciar';
  static const comunicadosPublicar = 'comunicados.publicar';
  static const lavanderiaAbrirFechar = 'lavanderia.abrirFechar';
  static const regrasEditar = 'regras.editar';
  static const estatisticasVer = 'estatisticas.ver';
  static const equipeGerenciar = 'equipe.gerenciar';
  static const tabletsGerenciar = 'tablets.gerenciar';
  static const dadosExportar = 'dados.exportar';
  static const estruturaEditar = 'estrutura.editar';

  static const todas = {
    agendaVer,
    reservasGerenciar,
    maquinasOperar,
    ocorrenciasResolver,
    condutaAvisar,
    apartamentosSuspender,
    moradoresGerenciar,
    comunicadosPublicar,
    lavanderiaAbrirFechar,
    regrasEditar,
    estatisticasVer,
    equipeGerenciar,
    tabletsGerenciar,
    dadosExportar,
    estruturaEditar,
  };

  static const sindico = {
    agendaVer,
    reservasGerenciar,
    maquinasOperar,
    ocorrenciasResolver,
    condutaAvisar,
    apartamentosSuspender,
    moradoresGerenciar,
    comunicadosPublicar,
    lavanderiaAbrirFechar,
    regrasEditar,
    estatisticasVer,
    equipeGerenciar,
    tabletsGerenciar,
    dadosExportar,
  };

  static const subsindico = {
    agendaVer,
    reservasGerenciar,
    maquinasOperar,
    ocorrenciasResolver,
    condutaAvisar,
    apartamentosSuspender,
    moradoresGerenciar,
    comunicadosPublicar,
    lavanderiaAbrirFechar,
    regrasEditar,
    estatisticasVer,
    tabletsGerenciar,
  };

  static const zelador = {
    agendaVer,
    maquinasOperar,
    ocorrenciasResolver,
  };

  static const conselho = {
    agendaVer,
    estatisticasVer,
    dadosExportar,
  };

  /// Pacote padrão de cada papel.
  static Set<String> pacote(String papel) => switch (papel) {
        'sindico' => sindico,
        'subsindico' => subsindico,
        'zelador' => zelador,
        'conselho' => conselho,
        _ => const {},
      };

  /// Permissão exigida por cada tipo de ação da fila ('' = ação de
  /// morador, liberada para qualquer aparelho do condomínio). Igual à
  /// função `exigida` do `firestore.rules`.
  static String exigidaPara(String tipoAcao) => switch (tipoAcao) {
        'atualizarConfig' => regrasEditar,
        'publicarNoticia' ||
        'editarNoticia' ||
        'fixarNoticia' ||
        'apagarNoticia' =>
          comunicadosPublicar,
        'fecharLavanderia' || 'reabrirLavanderia' => lavanderiaAbrirFechar,
        'bloquearMaquina' ||
        'liberarMaquina' ||
        'colocarManutencao' ||
        'voltarCirculacao' =>
          maquinasOperar,
        'atualizarOcorrencia' => ocorrenciasResolver,
        'enviarAvisoConduta' => condutaAvisar,
        'definirAptoAtivo' => apartamentosSuspender,
        'cancelarReservaAdmin' => reservasGerenciar,
        'cadastrarMorador' ||
        'editarMorador' ||
        'removerMorador' ||
        'importarMoradores' ||
        'aprovarPedido' ||
        'recusarPedido' =>
          moradoresGerenciar,
        _ => '',
      };
}

/// Pessoa da equipe logada (síndico, subsíndico, zelador, conselho) ou
/// alguém da plataforma (dono, suporte).
class MembroEquipe {
  const MembroEquipe({
    required this.uid,
    required this.nome,
    this.email = '',
    required this.papel,
    this.permissoes = const {},
    this.plataforma = false,
  });

  final String uid;
  final String nome;
  final String email;

  /// 'sindico', 'subsindico', 'zelador', 'conselho'; na plataforma,
  /// 'dono' ou 'suporte'.
  final String papel;
  final Set<String> permissoes;

  /// Dono ou suporte da plataforma: pode tudo em qualquer condomínio.
  final bool plataforma;

  bool pode(String permissao) =>
      plataforma || permissao.isEmpty || permissoes.contains(permissao);

  String get papelLegivel => switch (papel) {
        'sindico' => 'Síndico',
        'subsindico' => 'Subsíndico',
        'zelador' => 'Zelador',
        'conselho' => 'Conselho',
        'dono' => 'CicloCerto',
        'suporte' => 'Suporte CicloCerto',
        _ => papel,
      };
}
