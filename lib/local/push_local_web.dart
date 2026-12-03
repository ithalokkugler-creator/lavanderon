import 'dart:js_interop';
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;
import 'firebase_local.dart';

@JS('lavanderonPush.ativo') external JSBoolean _ativo(JSString uid);
@JS('lavanderonPush.tokenSalvo') external JSString _tokenSalvo(JSString uid);
@JS('lavanderonPush.guardar') external void _guardar(JSString uid, JSString token);
@JS('lavanderonPush.esquecer') external void _esquecer(JSString uid);
@JS('lavanderonPush.obter') external JSPromise<JSString> _obter(JSString vapid, JSString projeto, JSString appId, JSString remetente, JSString apiKey);
@JS('lavanderonPush.excluir') external JSPromise<JSAny?> _excluir(JSString projeto, JSString appId, JSString remetente, JSString apiKey);

class PushLocal extends ChangeNotifier {
  PushLocal(this.cliente);
  final FirebaseLocal cliente;
  bool _ativoAtual = false;
  bool _sessaoAutorizada = false;
  bool _descartado = false;
  final _mensagens = StreamController<String>.broadcast();
  Stream<String> get mensagens => _mensagens.stream;
  JSFunction? _ouvinte;
  void _notificar() { if (!_descartado) notifyListeners(); }
  @override
  void dispose() {
    _descartado = true;
    if (_ouvinte != null) web.window.removeEventListener('lavanderon-push-foreground', _ouvinte);
    _mensagens.close();
    super.dispose();
  }
  bool get ativo => _ativoAtual;
  bool get disponivel => ambienteNuvem && Uri.base.scheme == 'https' && firebaseVapidKey.isNotEmpty && cliente.auth.currentUser != null;
  static Future<void>? _carregando;

  Future<void> _carregar() => _carregando ??= () async {
    final script = web.HTMLScriptElement()..src = Uri.base.resolve('push-bridge.js').toString();
    final carregou = script.onLoad.first;
    final falhou = script.onError.first.then<void>((_) => throw StateError('Não foi possível carregar notificações.'));
    web.document.head!.append(script);
    await Future.any([carregou.then<void>((_) {}), falhou]);
  }().catchError((Object e) { _carregando = null; throw e; });

  Future<String> _uidMorador() async {
    if (!disponivel) throw UnsupportedError('Push disponível apenas na web segura em nuvem.');
    final user = cliente.auth.currentUser!;
    final claims = (await user.getIdTokenResult()).claims ?? {};
    if (claims['role'] != 'morador' || claims['condoId'] != 'vision' || claims['tabletId'] != null || claims['tabletSessaoId'] != null) {
      throw StateError('Push disponível apenas para morador fora do tablet.');
    }
    _sessaoAutorizada = true;
    return user.uid;
  }

  Future<void> _registrar(String uid) async {
    final op = cliente.auth.app.options;
    final token = (await _obter(firebaseVapidKey.toJS, op.projectId.toJS, op.appId.toJS, op.messagingSenderId.toJS, op.apiKey.toJS).toDart).toDart;
    if (token.isEmpty) throw StateError('Não foi possível obter o token.');
    if (cliente.auth.currentUser?.uid != uid) throw StateError('A sessão mudou.');
    await cliente.functions.httpsCallable('registrarTokenPush').call({'token': token});
    final anterior = _tokenSalvo(uid.toJS).toDart;
    if (anterior.isNotEmpty && anterior != token) {
      await cliente.functions.httpsCallable('removerTokenPush').call({'token': anterior});
    }
    _guardar(uid.toJS, token.toJS);
    _ativoAtual = true;
    _notificar();
  }

  Future<void> ativar() async {
    // Solicitação ocorre diretamente no gesto, inclusive no Safari.
    if (!_sessaoAutorizada || !disponivel) throw StateError('Aguarde a verificação da sessão.');
    final permissao = await web.Notification.requestPermission().toDart;
    if (permissao.toDart != 'granted') throw StateError('Permissão de notificações não concedida.');
    final uid = await _uidMorador();
    await _carregar();
    await _registrar(uid);
  }

  Future<void> sincronizar() async {
    if (!disponivel) return;
    final uid = await _uidMorador();
    await _carregar();
    if (!_descartado && _ouvinte == null) {
      _ouvinte = ((web.Event _) {
        if (!_descartado) _mensagens.add('Você tem um novo aviso. Abra a caixa de avisos para conferir.');
      }).toJS;
      web.window.addEventListener('lavanderon-push-foreground', _ouvinte);
    }
    if (_ativo(uid.toJS).toDart) {
      _ativoAtual = true;
      _notificar();
      await _registrar(uid);
    }
  }

  Future<void> desativar() async {
    final uid = await _uidMorador();
    // A saída não deve depender da rede quando nunca houve inscrição.
    if (web.window.localStorage.getItem('lavanderon.push.$uid') == null) return;
    await _carregar();
    final token = _tokenSalvo(uid.toJS).toDart;
    if (token.isEmpty) return;
    await cliente.functions.httpsCallable('removerTokenPush').call({'token': token});
    _esquecer(uid.toJS);
    _ativoAtual = false;
    _notificar();
    final op = cliente.auth.app.options;
    try {
      await _excluir(op.projectId.toJS, op.appId.toJS, op.messagingSenderId.toJS, op.apiKey.toJS).toDart;
    } catch (_) {
      // O servidor já deixou de enviar; a limpeza local é oportunista.
    }
  }
}
