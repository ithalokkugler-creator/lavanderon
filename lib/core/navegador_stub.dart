import 'navegador_tipos.dart';

/// Fora do navegador: guarda o que foi pedido, para os testes conferirem.
final arquivosBaixados = <({String nome, String conteudo})>[];
final paginasImpressas = <String>[];
final notificacoes = <({String titulo, String corpo, String id})>[];
var permissaoNotificacao = PermissaoNotificacao.semSuporte;

void baixarArquivo(String nome, String tipo, String conteudo) =>
    arquivosBaixados.add((nome: nome, conteudo: conteudo));

final linksAbertos = <String>[];
void abrirLink(String url) => linksAbertos.add(url);

void imprimirHtml(String html) => paginasImpressas.add(html);

PermissaoNotificacao lerPermissaoNotificacao() => permissaoNotificacao;

Future<PermissaoNotificacao> pedirPermissaoNotificacao() async =>
    permissaoNotificacao;

Future<bool> notificar(String titulo, String corpo, {required String id}) async {
  notificacoes.add((titulo: titulo, corpo: corpo, id: id));
  return true;
}

void prepararSom() {}

void tocarSom() {}

var paginaEscondida = false;
bool paginaEmSegundoPlano() => paginaEscondida;

void chamarPeloTitulo(String texto) {}

void voltarNoNavegador(void Function() seNaoVoltar) => seNaoVoltar();

var primeiroPasso = false;
bool noComecoDoHistorico() => primeiroPasso;

var passosParaTras = 0;
void voltarUmPasso() => passosParaTras++;
