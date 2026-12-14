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

  /// O que [exigidaPara] devolve para um tipo de ação que não está na lista:
  /// nenhuma pessoa da equipe tem, só a plataforma passa. Assim uma ação nova
  /// esquecida aqui (ou no `firestore.rules`) fica barrada, e não liberada.
  static const desconhecida = 'acao.desconhecida';

  /// Ações da fila que qualquer aparelho do condomínio pode gravar.
  static const acoesDeMorador = {
    'pedirAcesso',
    'reservar',
    'reservarCombo',
    'usarAgora',
    'confirmarUso',
    'ajustarCronometro',
    'finalizar',
    'cancelar',
    'trocarMaquina',
    'maquinaOcupada',
    'relatarProblemaMaquina',
    'relatarProblemaLavanderia',
    'roupaNaMaquina',
    'minhaRoupaFoiRetirada',
    'roupaRecolhida',
    'marcarAvisoLido',
    'marcarAvisosLidos',
    'marcarNoticiaLida',
    'criarSugestao',
    'votarSugestao',
    'responderAvisoConduta',
  };

  /// Permissão exigida por cada tipo de ação da fila ('' = ação de
  /// morador, liberada para qualquer aparelho do condomínio). Igual à
  /// função `exigida` do `firestore.rules` (um teste compara).
  static String exigidaPara(String tipoAcao) => switch (tipoAcao) {
        'atualizarConfig' => regrasEditar,
        'publicarNoticia' ||
        'editarNoticia' ||
        'fixarNoticia' ||
        'apagarNoticia' ||
        'responderSugestao' =>
          comunicadosPublicar,
        'fecharLavanderia' ||
        'reabrirLavanderia' ||
        'programarFechamento' ||
        'cancelarFechamento' =>
          lavanderiaAbrirFechar,
        'adicionarMaquina' ||
        'renomearMaquina' ||
        'desativarMaquina' ||
        'reativarMaquina' =>
          estruturaEditar,
        'bloquearMaquina' ||
        'liberarMaquina' ||
        'colocarManutencao' ||
        'voltarCirculacao' =>
          maquinasOperar,
        'atualizarOcorrencia' || 'darBaixaRoupa' => ocorrenciasResolver,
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
        _ => acoesDeMorador.contains(tipoAcao) ? '' : desconhecida,
      };
}

/// Confere se [por] pode dar [permissoes] a alguém da equipe (seção 4.4):
/// precisa de `equipe.gerenciar` e não concede o que ele mesmo não tem. A
/// plataforma pode tudo. Devolve a mensagem do problema ou `null`.
String? problemaNaConcessao(MembroEquipe por, Set<String> permissoes) {
  if (por.plataforma) return null;
  if (!por.pode(Permissoes.equipeGerenciar)) {
    return 'Você não tem permissão para cuidar da equipe.';
  }
  final faltam = permissoes.difference(por.permissoes);
  if (faltam.isNotEmpty) {
    return 'Você não pode dar permissões que não tem: ${faltam.map(rotuloPermissao).join(', ')}.';
  }
  return null;
}

/// Nome de cada permissão para as telas.
String rotuloPermissao(String p) => switch (p) {
      Permissoes.agendaVer => 'Ver a agenda',
      Permissoes.reservasGerenciar => 'Cancelar reservas',
      Permissoes.maquinasOperar => 'Bloquear e liberar máquinas',
      Permissoes.ocorrenciasResolver => 'Resolver ocorrências',
      Permissoes.condutaAvisar => 'Avisar sobre conduta',
      Permissoes.apartamentosSuspender => 'Suspender apartamentos',
      Permissoes.moradoresGerenciar => 'Cadastrar moradores',
      Permissoes.comunicadosPublicar => 'Publicar comunicados e responder sugestões',
      Permissoes.lavanderiaAbrirFechar => 'Abrir e fechar a lavanderia',
      Permissoes.regrasEditar => 'Mudar as regras',
      Permissoes.estatisticasVer => 'Ver estatísticas',
      Permissoes.equipeGerenciar => 'Cuidar da equipe',
      Permissoes.tabletsGerenciar => 'Cuidar dos tablets',
      Permissoes.dadosExportar => 'Exportar dados',
      Permissoes.estruturaEditar => 'Mudar apartamentos e máquinas',
      _ => p,
    };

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
