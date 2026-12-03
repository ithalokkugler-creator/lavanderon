import 'package:flutter/foundation.dart';
import 'dart:async';
import 'firebase_local.dart';

class PushLocal extends ChangeNotifier {
  PushLocal(FirebaseLocal cliente);
  bool get disponivel => false;
  bool get ativo => false;
  Stream<String> get mensagens => const Stream.empty();
  Future<void> ativar() async => throw UnsupportedError('Push indisponível.');
  Future<void> desativar() async {}
  Future<void> sincronizar() async {}
}
