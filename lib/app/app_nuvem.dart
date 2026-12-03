import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/nuvem/nuvem_lavanderon_repository.dart';
import '../ui/tema/tema.dart';
import '../ui/widgets/logo.dart';
import 'app.dart';
import 'providers.dart';

/// `--dart-define=AMBIENTE=nuvem`: a interface completa do Lavanderon,
/// compartilhada entre aparelhos pelo Firestore (plano gratuito).
const modoNuvem = String.fromEnvironment('AMBIENTE') == 'nuvem';

const _opcoes = FirebaseOptions(
  apiKey: String.fromEnvironment('FIREBASE_API_KEY'),
  appId: String.fromEnvironment('FIREBASE_APP_ID'),
  messagingSenderId: String.fromEnvironment('FIREBASE_MESSAGING_SENDER_ID'),
  projectId: String.fromEnvironment('FIREBASE_PROJECT_ID'),
  authDomain: String.fromEnvironment('FIREBASE_AUTH_DOMAIN'),
);

Future<NuvemLavanderonRepository> _conectar() async {
  final app = await Firebase.initializeApp(options: _opcoes);
  final auth = FirebaseAuth.instanceFor(app: app);
  if (auth.currentUser == null) await auth.signInAnonymously();
  return NuvemLavanderonRepository.abrir(FirebaseFirestore.instanceFor(app: app));
}

class AppNuvem extends StatefulWidget {
  const AppNuvem({super.key});
  @override
  State<AppNuvem> createState() => _AppNuvemState();
}

class _AppNuvemState extends State<AppNuvem> {
  late Future<NuvemLavanderonRepository> _repo = _conectar();

  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: _repo,
        builder: (context, snap) {
          final repo = snap.data;
          if (repo != null) {
            return ProviderScope(
              overrides: [lavanderonRepositoryProvider.overrideWithValue(repo)],
              child: const LavanderonApp(),
            );
          }
          return MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: temaLavanderon(),
            home: Scaffold(
              body: Center(
                child: Padding(
                  padding: const EdgeInsets.all(28),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const LogoLavanderon(altura: 40, comAssinatura: true),
                    const SizedBox(height: 28),
                    if (snap.hasError) ...[
                      const Text('Não foi possível conectar.',
                          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
                      const SizedBox(height: 8),
                      Text('Verifique a internet e tente de novo.\n(${snap.error})',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Cores.textoSuave)),
                      const SizedBox(height: 18),
                      FilledButton.icon(
                        onPressed: () => setState(() => _repo = _conectar()),
                        icon: const Icon(Icons.refresh_rounded),
                        label: const Text('Tentar de novo'),
                      ),
                    ] else ...[
                      const SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 3)),
                      const SizedBox(height: 14),
                      const Text('Carregando a lavanderia…', style: TextStyle(color: Cores.textoSuave)),
                    ],
                  ]),
                ),
              ),
            ),
          );
        },
      );
}
