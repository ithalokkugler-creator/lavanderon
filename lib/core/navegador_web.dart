import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import 'navegador_tipos.dart';

/// Baixa um texto como arquivo. [tipo] é o MIME, ex.: "text/calendar".
void baixarArquivo(String nome, String tipo, String conteudo) {
  final blob = web.Blob(
      <JSAny>[conteudo.toJS].toJS, web.BlobPropertyBag(type: '$tipo;charset=utf-8'));
  final url = web.URL.createObjectURL(blob);
  final a = web.HTMLAnchorElement()
    ..href = url
    ..download = nome
    ..style.display = 'none';
  web.document.body!.append(a);
  a.click();
  a.remove();
  // O navegador ainda está lendo o arquivo: só solta depois.
  Timer(const Duration(minutes: 1), () => web.URL.revokeObjectURL(url));
}

/// Abre um endereço de fora (WhatsApp, e-mail) sem sair do app.
void abrirLink(String url) => web.window.open(url, '_blank', 'noopener');

/// Abre a impressão do navegador com uma página própria. O app é desenhado
/// num quadro só, do tamanho da tela: imprimir a aba cortaria o resto.
void imprimirHtml(String html) {
  // No iPhone e no iPad, imprimir um quadro interno imprime a aba inteira:
  // lá abre numa aba nova, que tem o próprio botão Imprimir.
  final ua = web.window.navigator.userAgent;
  if (RegExp('iPhone|iPad|iPod').hasMatch(ua) ||
      (ua.contains('Macintosh') && web.window.navigator.maxTouchPoints > 1)) {
    final blob = web.Blob(
        <JSAny>[html.toJS].toJS, web.BlobPropertyBag(type: 'text/html;charset=utf-8'));
    web.window.open(web.URL.createObjectURL(blob), '_blank');
    return;
  }
  final quadro = web.HTMLIFrameElement()
    ..setAttribute('aria-hidden', 'true')
    ..setAttribute('style',
        'position:fixed;right:0;bottom:0;width:0;height:0;border:0;visibility:hidden');
  quadro.onload = (web.Event _) {
    final w = quadro.contentWindow;
    if (w == null) return;
    w.focus();
    w.print();
    Timer(const Duration(minutes: 2), () => quadro.remove());
  }.toJS;
  quadro.srcdoc = html.toJS;
  web.document.body!.append(quadro);
}

PermissaoNotificacao lerPermissaoNotificacao() {
  if (!globalContext.has('Notification')) return PermissaoNotificacao.semSuporte;
  return switch (web.Notification.permission) {
    'granted' => PermissaoNotificacao.permitida,
    'denied' => PermissaoNotificacao.negada,
    _ => PermissaoNotificacao.perguntar,
  };
}

/// Só pode ser chamada a partir de um toque da pessoa.
Future<PermissaoNotificacao> pedirPermissaoNotificacao() async {
  final antes = lerPermissaoNotificacao();
  if (antes != PermissaoNotificacao.perguntar) return antes;
  try {
    await web.Notification.requestPermission().toDart;
  } catch (_) {
    // Navegadores antigos não devolvem uma promessa: vale o que ficou gravado.
  }
  return lerPermissaoNotificacao();
}

/// Mostra uma notificação do aparelho. [id] igual troca a anterior em vez de
/// empilhar. Devolve `false` se o navegador não mostrou.
Future<bool> notificar(String titulo, String corpo, {required String id}) async {
  if (lerPermissaoNotificacao() != PermissaoNotificacao.permitida) return false;
  final opcoes = web.NotificationOptions(
      body: corpo, tag: id, icon: 'icons/Icon-192.png', lang: 'pt-BR');
  try {
    final n = web.Notification(titulo, opcoes);
    n.onclick = (web.Event _) {
      web.window.focus();
      n.close();
    }.toJS;
    return true;
  } catch (_) {
    // O Chrome do Android só aceita notificação por um service worker.
    return _notificarPeloWorker(titulo, opcoes);
  }
}

Future<bool> _notificarPeloWorker(String titulo, web.NotificationOptions opcoes) async {
  try {
    final sw = web.window.navigator.serviceWorker;
    final reg = await sw
        .register('avisos-sw.js'.toJS, web.RegistrationOptions(scope: 'avisos/'))
        .toDart;
    // Recém-registrado, leva um instante para ficar ativo.
    for (var i = 0; i < 20 && reg.active == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    await reg.showNotification(titulo, opcoes).toDart;
    return true;
  } catch (_) {
    return false;
  }
}

web.AudioContext? _audio;

/// O navegador só deixa tocar som depois de um toque na página: chamar
/// quando a pessoa liga o aviso.
void prepararSom() {
  try {
    final a = _audio ??= web.AudioContext();
    if (a.state != 'running') unawaited(a.resume().toDart);
  } catch (_) {}
}

/// Duas notas curtas e baixas.
void tocarSom() {
  try {
    prepararSom();
    final a = _audio!;
    var t = a.currentTime + 0.05;
    for (final nota in const [880.0, 1174.66]) {
      final o = a.createOscillator()..type = 'sine';
      final g = a.createGain();
      o.frequency.value = nota;
      g.gain.setValueAtTime(0.0001, t);
      g.gain.exponentialRampToValueAtTime(0.25, t + 0.03);
      g.gain.exponentialRampToValueAtTime(0.0001, t + 0.35);
      o.connect(g);
      g.connect(a.destination);
      o.start(t);
      o.stop(t + 0.4);
      t += 0.28;
    }
  } catch (_) {}
}

/// Outra aba na frente, janela minimizada ou outro programa em uso.
bool paginaEmSegundoPlano() =>
    web.document.hidden || !web.document.hasFocus();

String? _tituloDeAntes;
Timer? _pisca;

/// Troca o título da aba por [texto] (piscando) até a pessoa voltar.
void chamarPeloTitulo(String texto) {
  if (_tituloDeAntes != null) return;
  final antes = _tituloDeAntes = web.document.title;
  var aceso = true;
  web.document.title = texto;
  _pisca = Timer.periodic(const Duration(seconds: 1), (_) {
    if (!paginaEmSegundoPlano()) {
      _pisca?.cancel();
      _pisca = null;
      _tituloDeAntes = null;
      web.document.title = antes;
      return;
    }
    aceso = !aceso;
    web.document.title = aceso ? texto : antes;
  });
}

/// A tela de agora é a primeira do app no histórico: voltar sai dele.
bool noComecoDoHistorico() {
  final estado = web.window.history.state;
  if (estado == null || !estado.isA<JSObject>()) return false;
  final passo = (estado as JSObject)['serialCount'];
  return passo.isA<JSNumber>() && (passo as JSNumber).toDartDouble == 0;
}

void voltarUmPasso() => web.window.history.back();

/// Volta pelo histórico do navegador, para o botão "voltar" da tela e o do
/// aparelho andarem pelo mesmo caminho. Se o endereço não mudar, chama
/// [seNaoVoltar].
void voltarNoNavegador(void Function() seNaoVoltar) {
  final antes = web.window.location.href;
  web.window.history.back();
  Timer(const Duration(milliseconds: 400), () {
    if (web.window.location.href == antes) seNaoVoltar();
  });
}
