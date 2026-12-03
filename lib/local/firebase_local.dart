import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import 'preparar_auth_stub.dart'
    if (dart.library.js_interop) 'preparar_auth_web.dart';

const ambienteFirebase = String.fromEnvironment(
  'AMBIENTE',
  defaultValue: 'demo',
);
const ambienteNuvem =
    ambienteFirebase == 'piloto' || ambienteFirebase == 'producao';
const firebaseVapidKey = String.fromEnvironment('FIREBASE_VAPID_KEY');

/// Conexão isolada para emuladores ou para o projeto de nuvem configurado.
class FirebaseLocal {
  FirebaseLocal._(this.auth, this.firestore, this.functions);

  final FirebaseAuth auth;
  final FirebaseFirestore firestore;
  final FirebaseFunctions functions;
  static Future<FirebaseLocal>? _instancia;

  static FirebaseOptions get _options {
    if (ambienteFirebase == 'local') {
      if (!kIsWeb ||
          !{'localhost', '127.0.0.1', '::1', '[::1]'}.contains(Uri.base.host)) {
        throw UnsupportedError(
          'O ambiente local exige Flutter web servido em localhost ou loopback.',
        );
      }
      return const FirebaseOptions(
        apiKey: 'demo-local',
        appId: '1:1234567890:web:lavanderonlocal',
        messagingSenderId: '1234567890',
        projectId: 'demo-lavanderon',
      );
    }
    const project = String.fromEnvironment('FIREBASE_PROJECT_ID');
    const app = String.fromEnvironment('FIREBASE_APP_ID');
    const key = String.fromEnvironment('FIREBASE_API_KEY');
    const domain = String.fromEnvironment('FIREBASE_AUTH_DOMAIN');
    const sender = String.fromEnvironment('FIREBASE_MESSAGING_SENDER_ID');
    if (!ambienteNuvem ||
        !kIsWeb ||
        Uri.base.scheme != 'https' ||
        !RegExp(r'^[a-z][a-z0-9-]{4,28}[a-z0-9]$').hasMatch(project) ||
        project.startsWith('demo-') ||
        !RegExp(r'^[0-9]+$').hasMatch(sender) ||
        !RegExp('^1:$sender:web:[a-fA-F0-9]+\$').hasMatch(app) ||
        !RegExp(r'^AIza[0-9A-Za-z_-]{35}$').hasMatch(key) ||
        domain != '$project.firebaseapp.com') {
      throw StateError(
        'Configuração Firebase de nuvem inválida ou conexão sem HTTPS.',
      );
    }
    return const FirebaseOptions(
      apiKey: key,
      appId: app,
      messagingSenderId: sender,
      projectId: project,
      authDomain: domain,
    );
  }

  static Future<FirebaseLocal> conectar() async {
    if (ambienteFirebase == 'local' &&
        (!kIsWeb ||
            !{
              'localhost',
              '127.0.0.1',
              '::1',
              '[::1]',
            }.contains(Uri.base.host))) {
      throw UnsupportedError(
        'O ambiente local exige Flutter web servido em localhost ou loopback.',
      );
    }
    try {
      return await (_instancia ??= _configurar('lavanderon-$ambienteFirebase'));
    } catch (_) {
      _instancia = null;
      rethrow;
    }
  }

  static Future<FirebaseLocal> _configurar(
    String nome, {
    bool tablet = false,
  }) async {
    final options = _options;
    if (!Firebase.apps.any((app) => app.name == nome)) {
      if (ambienteFirebase == 'local') {
        await prepararAuthLocal(options, nome: nome);
      } else {
        await Firebase.initializeApp(name: nome, options: options);
      }
    }
    final app = Firebase.app(nome);
    if (app.options.projectId != options.projectId ||
        app.options.appId != options.appId) {
      throw StateError('O projeto Firebase não corresponde à configuração.');
    }
    final auth = FirebaseAuth.instanceFor(app: app);
    await auth.setPersistence(tablet ? Persistence.NONE : Persistence.LOCAL);
    final firestore = FirebaseFirestore.instanceFor(app: app);
    firestore.settings = const Settings(persistenceEnabled: false);
    final functions = FirebaseFunctions.instanceFor(
      app: app,
      region: 'southamerica-east1',
    );
    if (ambienteFirebase == 'local') {
      firestore.useFirestoreEmulator('127.0.0.1', 8080);
      functions.useFunctionsEmulator('127.0.0.1', 5001);
    }
    return FirebaseLocal._(auth, firestore, functions);
  }

  /// Sessão volátil isolada: a identidade do dispositivo continua separada.
  static Future<FirebaseLocal> criarSessaoTablet() => _configurar(
    'tablet-sessao-${DateTime.now().microsecondsSinceEpoch}',
    tablet: true,
  );

  Future<void> descartarSessaoTablet() async {
    await auth.signOut();
    await auth.app.delete();
  }

  Stream<List<MaquinaLocal>> maquinas() => firestore
      .collection('condominios/vision/maquinas')
      .snapshots()
      .map(_lerMaquinas);

  Future<List<MaquinaLocal>> consultarMaquinas() async => _lerMaquinas(
    await firestore
        .collection('condominios/vision/maquinas')
        .get(const GetOptions(source: Source.server)),
  );

  List<MaquinaLocal> _lerMaquinas(
    QuerySnapshot<Map<String, dynamic>> snapshot,
  ) =>
      snapshot.docs
          .map((doc) => MaquinaLocal.fromMap(doc.id, doc.data()))
          .toList()
        ..sort((a, b) => a.ordem.compareTo(b.ordem));
}

class MaquinaLocal {
  const MaquinaLocal({
    required this.id,
    required this.nome,
    required this.tipo,
    required this.ordem,
    required this.cicloMin,
    required this.status,
    required this.situacao,
    required this.usoMes,
    this.reservaId,
    this.terminoCiclo,
  });

  final String id;
  final String nome;
  final String tipo;
  final int ordem;
  final int cicloMin;
  final String status;
  final String situacao;
  final int usoMes;
  final String? reservaId;
  final Timestamp? terminoCiclo;

  factory MaquinaLocal.fromMap(String id, Map<String, dynamic> dados) {
    final estado = dados['estadoAtual'];
    if (dados['nome'] is! String ||
        dados['tipo'] is! String ||
        dados['ordem'] is! int ||
        dados['cicloMin'] is! int ||
        dados['status'] is! String ||
        estado is! Map ||
        estado['situacao'] is! String ||
        dados['usoMes'] is! int) {
      throw FormatException('Dados inválidos para a máquina $id.');
    }
    return MaquinaLocal(
      id: id,
      nome: dados['nome'] as String,
      tipo: dados['tipo'] as String,
      ordem: dados['ordem'] as int,
      cicloMin: dados['cicloMin'] as int,
      status: dados['status'] as String,
      situacao: estado['situacao'] as String,
      reservaId: estado['reservaId'] as String?,
      terminoCiclo: estado['terminoCiclo'] is Timestamp
          ? estado['terminoCiclo'] as Timestamp
          : null,
      usoMes: dados['usoMes'] as int,
    );
  }
}
