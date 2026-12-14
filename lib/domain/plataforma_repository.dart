import 'lavanderon_repository.dart';
import 'models/models.dart';

/// O que a Área da Plataforma faz (item 1.1). Primeiro em memória
/// (`DemoPlataformaRepository`); depois a versão no Firestore, com as
/// mesmas telas.
///
/// Toda operação fica registrada na auditoria.
abstract class PlataformaRepository {
  // ---------------------------------------------------------- Condomínios

  Stream<List<ResumoCondominio>> condominios();

  /// Cria o cadastro, a chave, a fila com a ação nº 1 (`inicializar`) e, se
  /// pedido, o convite do síndico. Devolve o código do condomínio.
  Future<String> criarCondominio(NovoCondominio dados);
  Future<void> atualizarDados(String condoId, DadosCondominio dados);

  /// Suspender cancela as reservas futuras (como um fechamento) e o síndico
  /// não reabre. Devolve quantas reservas foram canceladas.
  Future<int> mudarSituacao(String condoId, SituacaoCondominio s,
      {String? mensagem});

  /// Quantas reservas futuras uma suspensão cancelaria.
  Future<int> impactoSuspensao(String condoId);

  /// Chave que vai no link do condomínio. A equipe lê a do próprio
  /// condomínio; `null` enquanto não chegou (ou sem acesso a ela).
  Stream<String?> chaveAcesso(String condoId);

  /// Gera uma chave nova: todos os aparelhos antigos precisam do link novo.
  Future<String> trocarChave(String condoId);

  /// Começa a fila do zero (nova época) com a definição de agora.
  Future<void> reiniciarFila(String condoId);
  Future<void> excluirCondominio(String condoId);

  /// O "motor" do condomínio: o mesmo repositório que o app do síndico usa
  /// (modo suporte, travas, regras).
  LavanderonRepository motor(String condoId);

  /// Garante que o motor de [condoId] está aberto (na nuvem, abrir a fila
  /// leva um tempo). Depois disso, [motor] responde na hora.
  Future<void> prepararMotor(String condoId);

  // ---------------------------------------------------------------- Equipe

  Stream<List<MembroCondominio>> membros(String condoId);
  Stream<List<Convite>> convites(String condoId);

  // [por]: quem pede, quando é alguém da equipe (área do síndico). Precisa
  // de `equipe.gerenciar` e não dá o que não tem. Sem [por] = a plataforma.

  /// Devolve o link do convite (mandar por WhatsApp ou e-mail).
  Future<String> convidar(String condoId, NovoConvite convite,
      {MembroEquipe? por});
  Future<void> cancelarConvite(String condoId, String token,
      {MembroEquipe? por});

  /// Lê o convite pelo token (tela "Aceitar convite").
  Future<Convite> lerConvite(String condoId, String token);

  /// A pessoa aceita: vira membro com as permissões do convite.
  Future<MembroCondominio> aceitarConvite(
      String condoId, String token, {required String email});

  Future<void> atualizarMembro(String condoId, String uid,
      {Set<String>? permissoes, bool? ativo, String? papel, MembroEquipe? por});

  // ------------------------------------------------------ Tarefas em massa

  Future<PreviaTarefa> prever(PedidoTarefa pedido);

  /// Executa e devolve o id da tarefa.
  Future<String> executar(PedidoTarefa pedido);
  Stream<List<TarefaEmMassa>> tarefas();
  Stream<TarefaEmMassa> acompanhar(String tarefaId);

  /// Volta o valor de antes onde ninguém mexeu depois. Devolve o id.
  Future<String> desfazer(String tarefaId);

  // ------------------------------------------------------- Modelos e mais

  Stream<List<ModeloRegras>> modelos();
  Future<void> salvarModelo(ModeloRegras modelo);
  Future<void> apagarModelo(String id);

  Stream<List<RegistroAuditoria>> auditoria({String? condoId});

  /// Registra algo feito fora destas funções (ex.: entrar em modo suporte).
  Future<void> registrar(String acao, String detalhe, {String? condoId});

  Stream<ConfigPlataforma> config();
  Future<void> atualizarConfig(ConfigPlataforma config);
}
