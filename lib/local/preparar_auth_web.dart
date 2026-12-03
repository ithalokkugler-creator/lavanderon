import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_web/firebase_core_web_interop.dart' as web_core;
// Necessário para conectar o emulador antes da restauração do Auth no release.
// ignore: implementation_imports
import 'package:firebase_auth_web/src/interop/auth.dart' as web_auth;

Future<void> prepararAuthLocal(
  FirebaseOptions options, {
  String nome = 'lavanderon-local',
}) async {
  // O app auxiliar não autentica usuários; apenas carrega os SDKs.
  final auxiliar = await Firebase.initializeApp(
    name: '$nome-inicializacao',
    options: options,
  );
  final app = web_core.initializeApp(
    name: nome,
    apiKey: options.apiKey,
    appId: options.appId,
    messagingSenderId: options.messagingSenderId,
    projectId: options.projectId,
  );
  web_auth.getAuthInstance(app).useAuthEmulator('http://127.0.0.1:9099');
  await auxiliar.delete();
}
