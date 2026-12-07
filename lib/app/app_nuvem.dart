import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/armazenamento.dart';
import '../data/nuvem/nuvem_lavanderon_repository.dart';
import '../domain/app_erro.dart';
import '../domain/models/models.dart';
import '../ui/tema/tema.dart';
import '../ui/widgets/logo.dart';
import 'app.dart';
import 'providers.dart';

/// `--dart-define=AMBIENTE=nuvem`: a interface completa do CicloCerto,
/// compartilhada entre aparelhos pelo Firestore (plano gratuito).
const modoNuvem = String.fromEnvironment('AMBIENTE') == 'nuvem';

/// Condomínio aberto quando o endereço não diz qual (os sites atuais do
/// Vision). A chave de acesso fica no arquivo de configuração local, fora
/// do Git.
const _condoPadrao = String.fromEnvironment('CONDO_PADRAO');
const _chavePadrao = String.fromEnvironment('CONDO_PADRAO_CHAVE');

const _opcoes = FirebaseOptions(
  apiKey: String.fromEnvironment('FIREBASE_API_KEY'),
  appId: String.fromEnvironment('FIREBASE_APP_ID'),
  messagingSenderId: String.fromEnvironment('FIREBASE_MESSAGING_SENDER_ID'),
  projectId: String.fromEnvironment('FIREBASE_PROJECT_ID'),
  authDomain: String.fromEnvironment('FIREBASE_AUTH_DOMAIN'),
);

const _chaveGuardada = 'ciclocerto.condominio';

/// "Aurora " → "aurora"
String normalizarCodigo(String s) =>
    s.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9-]'), '');

/// Qual condomínio abrir e com que chave de acesso.
class _Endereco {
  const _Endereco(this.condoId, this.chave);
  final String condoId;
  final String? chave;
}

/// Ordem: o link (`/c/{codigo}?k={chave}`), o que o aparelho guardou e o
/// condomínio padrão do site.
_Endereco? _descobrir() {
  _Endereco? guardado;
  final bruto = lerLocal(_chaveGuardada);
  if (bruto != null) {
    try {
      final m = jsonDecode(bruto) as Map<String, dynamic>;
      guardado = _Endereco(m['c'] as String, m['k'] as String?);
    } catch (_) {}
  }
  final seg = Uri.base.pathSegments.where((s) => s.isNotEmpty).toList();
  if (seg.length >= 2 && seg[0] == 'c') {
    final codigo = normalizarCodigo(seg[1]);
    final k = Uri.base.queryParameters['k']?.trim();
    if (codigo.isNotEmpty) {
      final chave = (k != null && k.isNotEmpty)
          ? k
          : (guardado?.condoId == codigo ? guardado?.chave : null);
      return _Endereco(codigo, chave);
    }
  }
  if (guardado != null) return guardado;
  if (_condoPadrao.isNotEmpty) {
    return _Endereco(_condoPadrao, _chavePadrao.isEmpty ? null : _chavePadrao);
  }
  return null;
}

void _guardar(_Endereco e) => gravarLocal(
    _chaveGuardada, jsonEncode({'c': e.condoId, if (e.chave != null) 'k': e.chave}));

/// O aparelho precisa do código e da chave do condomínio.
class _PrecisaCodigo implements Exception {
  const _PrecisaCodigo(this.codigo, [this.erro]);
  final String? codigo;
  final String? erro;
}

class _Conexao {
  _Conexao(this.repo, this.membro);
  final NuvemLavanderonRepository repo;
  final MembroEquipe? membro;
}

Future<FirebaseApp>? _app;
Future<FirebaseApp> _firebase() =>
    _app ??= Firebase.initializeApp(options: _opcoes);

/// App separado, só para conferir se um e-mail é da equipe antes de trocar
/// o login principal (assim a fila aberta não fica sem permissão no meio).
Future<FirebaseApp>? _appVerificacao;
Future<FirebaseApp> _firebaseVerificacao() => _appVerificacao ??=
    Firebase.initializeApp(name: 'verificacao', options: _opcoes);

/// Lê o cadastro da pessoa: dono/suporte da plataforma ou membro da equipe
/// do condomínio. `null` = não é da equipe.
Future<MembroEquipe?> _lerMembro(
    FirebaseFirestore db, String condoId, User user) async {
  try {
    final adm = await db.doc('plataforma/geral/admins/${user.uid}').get();
    final a = adm.data();
    if (a != null && a['ativo'] == true) {
      final limitados = (a['condominios'] as List?)?.cast<String>() ?? const [];
      if (limitados.isEmpty || limitados.contains(condoId)) {
        return MembroEquipe(
          uid: user.uid,
          nome: a['nome'] as String? ?? user.email ?? 'CicloCerto',
          email: user.email ?? '',
          papel: a['papel'] as String? ?? 'suporte',
          permissoes: Permissoes.todas,
          plataforma: true,
        );
      }
    }
  } on FirebaseException catch (_) {}
  try {
    final mem = await db.doc('condominios/$condoId/membros/${user.uid}').get();
    final m = mem.data();
    if (m != null && m['ativo'] == true) {
      return MembroEquipe(
        uid: user.uid,
        nome: m['nome'] as String? ?? user.email ?? 'Equipe',
        email: user.email ?? '',
        papel: m['papel'] as String? ?? 'zelador',
        permissoes: {...((m['permissoes'] as List?)?.cast<String>() ?? const [])},
      );
    }
  } on FirebaseException catch (_) {}
  return null;
}

/// Aparelho de morador ou tablet: registra a sessão com a chave de acesso
/// (`condominios/{c}/sessoes/{uid}`). As regras conferem a chave.
Future<void> _garantirSessao(
    FirebaseFirestore db, String condoId, String uid, String? chave) async {
  final ref = db.doc('condominios/$condoId/sessoes/$uid');
  try {
    final s = await ref.get();
    final atual = s.data()?['chave'];
    if (s.exists && (chave == null || atual == chave)) return;
  } on FirebaseException catch (_) {}
  if (chave == null || chave.isEmpty) throw _PrecisaCodigo(condoId);
  try {
    await ref.set({
      'tipo': 'aparelho',
      'chave': chave,
      'criadaEm': FieldValue.serverTimestamp(),
    });
  } on FirebaseException catch (e) {
    if (e.code == 'permission-denied') {
      throw _PrecisaCodigo(condoId, 'Código ou chave de acesso incorretos.');
    }
    rethrow;
  }
}

Future<_Conexao> _conectar(_Endereco e) async {
  final app = await _firebase();
  final auth = FirebaseAuth.instanceFor(app: app);
  final db = FirebaseFirestore.instanceFor(app: app);
  await auth.authStateChanges().first; // espera o login guardado voltar
  if (auth.currentUser == null) await auth.signInAnonymously();
  final user = auth.currentUser!;
  final membro = user.isAnonymous ? null : await _lerMembro(db, e.condoId, user);
  if (membro == null) await _garantirSessao(db, e.condoId, user.uid, e.chave);
  final NuvemLavanderonRepository repo;
  try {
    repo = await NuvemLavanderonRepository.abrir(
      db,
      e.condoId,
      autor: () => auth.currentUser?.uid ?? '',
      podeGravarFoto: membro != null,
    );
  } on AppErro catch (x) {
    if (x.codigo == 'SEM_PERMISSAO' && membro == null) {
      throw _PrecisaCodigo(e.condoId,
          'A chave de acesso deste aparelho não vale mais. Digite a chave nova (peça ao síndico).');
    }
    if (x.codigo == 'CONDOMINIO_INEXISTENTE') {
      throw _PrecisaCodigo(e.condoId, x.mensagem);
    }
    rethrow;
  }
  _guardar(e);
  return _Conexao(repo, membro);
}

AppErro _erroAuth(FirebaseAuthException e) => switch (e.code) {
      'invalid-credential' ||
      'wrong-password' ||
      'user-not-found' ||
      'invalid-email' =>
        const AppErro('LOGIN_INVALIDO', 'E-mail ou senha incorretos.'),
      'too-many-requests' => const AppErro('MUITAS_TENTATIVAS',
          'Muitas tentativas. Espere alguns minutos ou use "Esqueci a senha".'),
      'user-disabled' =>
        const AppErro('DESATIVADO', 'Esta conta foi desativada.'),
      'network-request-failed' => const AppErro(
          'SEM_CONEXAO', 'Sem internet. Verifique a conexão e tente de novo.'),
      _ => AppErro('LOGIN_INVALIDO', 'Não foi possível entrar (${e.code}).'),
    };

class AppNuvem extends StatefulWidget {
  const AppNuvem({super.key});
  @override
  State<AppNuvem> createState() => _AppNuvemState();
}

class _AppNuvemState extends State<AppNuvem> {
  _Endereco? _endereco = _descobrir();
  Future<_Conexao>? _futuro;
  _Conexao? _atual;
  StreamSubscription<void>? _subReinicio;
  int _geracao = 0;

  @override
  void initState() {
    super.initState();
    if (_endereco != null) _futuro = _abrir(_endereco!);
  }

  @override
  void dispose() {
    _subReinicio?.cancel();
    _atual?.repo.dispose();
    super.dispose();
  }

  Future<_Conexao> _abrir(_Endereco e) async {
    final c = await _conectar(e);
    _subReinicio?.cancel();
    _subReinicio = c.repo.reiniciado.listen((_) => _reconectar());
    final velho = _atual;
    _atual = c;
    if (velho != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => velho.repo.dispose());
    }
    return c;
  }

  /// Reabre o condomínio (depois de entrar ou sair da conta da equipe).
  void _reconectar() {
    if (!mounted) return;
    setState(() {
      _geracao++;
      _futuro = _endereco == null ? null : _abrir(_endereco!);
    });
  }

  void _usarCodigo(String codigo, String? chave) {
    setState(() {
      _endereco = _Endereco(normalizarCodigo(codigo), chave);
      _geracao++;
      _futuro = _abrir(_endereco!);
    });
  }

  Future<void> _esquecerCondominio() async {
    apagarLocal(_chaveGuardada);
    final auth = FirebaseAuth.instanceFor(app: await _firebase());
    if (auth.currentUser?.isAnonymous == false) await auth.signOut();
    if (!mounted) return;
    setState(() {
      _endereco = null;
      _futuro = null;
      _geracao++;
    });
    final velho = _atual;
    _atual = null;
    WidgetsBinding.instance.addPostFrameCallback((_) => velho?.repo.dispose());
  }

  /// Entra com e-mail e senha sem estar com um condomínio aberto (tela do
  /// código): troca o login e abre o condomínio digitado.
  Future<void> _entrarEquipeSemCondominio(String codigo, String email, String senha) async {
    final auth = FirebaseAuth.instanceFor(app: await _firebase());
    try {
      await auth.signInWithEmailAndPassword(email: email.trim(), password: senha);
    } on FirebaseAuthException catch (e) {
      throw _erroAuth(e);
    }
    _usarCodigo(codigo, null);
  }

  @override
  Widget build(BuildContext context) {
    if (_endereco == null || _futuro == null) {
      return _TelaCodigo(
        onEntrar: _usarCodigo,
        onEquipe: _entrarEquipeSemCondominio,
      );
    }
    return FutureBuilder<_Conexao>(
      key: ValueKey(_geracao),
      future: _futuro,
      builder: (context, snap) {
        final c = snap.data;
        if (c != null) {
          return ProviderScope(
            key: ValueKey(c),
            overrides: [
              lavanderonRepositoryProvider.overrideWithValue(c.repo),
              contaEquipeProvider.overrideWithValue(_ContaNuvem(this, c)),
              membroInicialProvider.overrideWithValue(c.membro),
            ],
            child: const LavanderonApp(),
          );
        }
        final erro = snap.error;
        if (erro is _PrecisaCodigo) {
          return _TelaCodigo(
            codigoInicial: erro.codigo,
            erro: erro.erro,
            onEntrar: _usarCodigo,
            onEquipe: _entrarEquipeSemCondominio,
          );
        }
        return _TelaCarregando(
          erro: snap.hasError
              ? (erro is AppErro ? erro.mensagem : '$erro')
              : null,
          onTentar: _reconectar,
          onTrocar: _esquecerCondominio,
        );
      },
    );
  }
}

/// Conta da equipe na versão nuvem (Firebase Auth com e-mail e senha).
class _ContaNuvem implements ContaEquipe {
  _ContaNuvem(this._app, this._c);
  final _AppNuvemState _app;
  final _Conexao _c;

  @override
  String get condoId => _c.repo.condoId;

  @override
  Future<void> entrar(String email, String senha) async {
    // 1) Confere num app separado se a pessoa é da equipe deste condomínio.
    final verif = await _firebaseVerificacao();
    final authV = FirebaseAuth.instanceFor(app: verif);
    try {
      final cred = await authV.signInWithEmailAndPassword(
          email: email.trim(), password: senha);
      final membro = await _lerMembro(
          FirebaseFirestore.instanceFor(app: verif), condoId, cred.user!);
      if (membro == null) {
        throw AppErro('NAO_MEMBRO',
            'Este e-mail não faz parte da equipe do ${_c.repo.info.nomeCurto}.');
      }
    } on FirebaseAuthException catch (e) {
      throw _erroAuth(e);
    } finally {
      await authV.signOut();
    }
    // 2) Troca o login principal e reabre o condomínio como equipe.
    final auth = FirebaseAuth.instanceFor(app: await _firebase());
    try {
      await auth.signInWithEmailAndPassword(email: email.trim(), password: senha);
    } on FirebaseAuthException catch (e) {
      throw _erroAuth(e);
    }
    _app._reconectar();
  }

  @override
  Future<void> esqueciSenha(String email) async {
    final auth = FirebaseAuth.instanceFor(app: await _firebase());
    try {
      await auth.sendPasswordResetEmail(email: email.trim());
    } on FirebaseAuthException catch (e) {
      throw _erroAuth(e);
    }
  }

  @override
  Future<void> sair() async {
    final auth = FirebaseAuth.instanceFor(app: await _firebase());
    await auth.signOut();
    _app._reconectar();
  }

  @override
  Future<void> trocarCondominio() => _app._esquecerCondominio();
}

// ------------------------------------------------------------------ Telas

class _Moldura extends StatelessWidget {
  const _Moldura({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'CicloCerto',
        debugShowCheckedModeBanner: false,
        theme: temaLavanderon(),
        home: Scaffold(
          body: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(28),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: child,
                ),
              ),
            ),
          ),
        ),
      );
}

class _TelaCarregando extends StatelessWidget {
  const _TelaCarregando({this.erro, required this.onTentar, required this.onTrocar});
  final String? erro;
  final VoidCallback onTentar;
  final VoidCallback onTrocar;
  @override
  Widget build(BuildContext context) => _Moldura(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const LogoCicloCerto(altura: 40),
          const SizedBox(height: 28),
          if (erro != null) ...[
            const Text('Não foi possível abrir a lavanderia.',
                textAlign: TextAlign.center,
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
            const SizedBox(height: 8),
            Text(erro!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Cores.textoSuave)),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: onTentar,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Tentar de novo'),
            ),
            const SizedBox(height: 6),
            TextButton(onPressed: onTrocar, child: const Text('Trocar de condomínio')),
          ] else ...[
            const SizedBox(
                width: 28,
                height: 28,
                child: CircularProgressIndicator(strokeWidth: 3)),
            const SizedBox(height: 14),
            const Text('Carregando a lavanderia…',
                style: TextStyle(color: Cores.textoSuave)),
          ],
        ]),
      );
}

/// "Qual é o código do seu condomínio?" (seção 6.1). Não existe lista
/// pública de condomínios.
class _TelaCodigo extends StatefulWidget {
  const _TelaCodigo({
    this.codigoInicial,
    this.erro,
    required this.onEntrar,
    required this.onEquipe,
  });
  final String? codigoInicial;
  final String? erro;
  final void Function(String codigo, String? chave) onEntrar;
  final Future<void> Function(String codigo, String email, String senha) onEquipe;

  @override
  State<_TelaCodigo> createState() => _TelaCodigoState();
}

class _TelaCodigoState extends State<_TelaCodigo> {
  late final _codigo = TextEditingController(text: widget.codigoInicial ?? '');
  final _chave = TextEditingController();
  final _email = TextEditingController();
  final _senha = TextEditingController();
  bool _equipe = false;
  bool _ocupado = false;
  String? _erro;

  @override
  void initState() {
    super.initState();
    _erro = widget.erro;
  }

  @override
  void dispose() {
    _codigo.dispose();
    _chave.dispose();
    _email.dispose();
    _senha.dispose();
    super.dispose();
  }

  Future<void> _ok() async {
    final codigo = normalizarCodigo(_codigo.text);
    if (codigo.isEmpty) {
      setState(() => _erro = 'Digite o código do condomínio.');
      return;
    }
    if (!_equipe) {
      final chave = _chave.text.trim();
      if (chave.isEmpty) {
        setState(() => _erro = 'Digite a chave de acesso.');
        return;
      }
      widget.onEntrar(codigo, chave);
      return;
    }
    setState(() {
      _ocupado = true;
      _erro = null;
    });
    try {
      await widget.onEquipe(codigo, _email.text, _senha.text);
    } on AppErro catch (e) {
      if (mounted) setState(() => _erro = e.mensagem);
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return _Moldura(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        const LogoCicloCerto(altura: 36),
        const SizedBox(height: 26),
        Text('Qual é o código do seu condomínio?', style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w900)),
        const SizedBox(height: 8),
        const Text('O código e a chave de acesso estão no cartaz da lavanderia (QR) ou com o síndico.',
            style: TextStyle(color: Cores.textoSuave)),
        const SizedBox(height: 22),
        TextField(
          controller: _codigo,
          autocorrect: false,
          decoration: const InputDecoration(labelText: 'Código do condomínio', hintText: 'Ex.: aurora', prefixIcon: Icon(Icons.apartment_rounded)),
        ),
        const SizedBox(height: 12),
        if (!_equipe)
          TextField(
            controller: _chave,
            autocorrect: false,
            onSubmitted: (_) => _ok(),
            decoration: const InputDecoration(labelText: 'Chave de acesso', prefixIcon: Icon(Icons.key_rounded)),
          )
        else ...[
          TextField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            autocorrect: false,
            decoration: const InputDecoration(labelText: 'E-mail', prefixIcon: Icon(Icons.alternate_email_rounded)),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _senha,
            obscureText: true,
            onSubmitted: (_) => _ok(),
            decoration: const InputDecoration(labelText: 'Senha', prefixIcon: Icon(Icons.lock_rounded)),
          ),
        ],
        if (_erro != null) ...[
          const SizedBox(height: 12),
          Text(_erro!, style: const TextStyle(color: Cores.problema, fontWeight: FontWeight.w700)),
        ],
        const SizedBox(height: 18),
        FilledButton.icon(
          onPressed: _ocupado ? null : _ok,
          icon: _ocupado
              ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
              : const Icon(Icons.login_rounded),
          label: const Text('Entrar'),
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: () => setState(() {
            _equipe = !_equipe;
            _erro = null;
          }),
          child: Text(_equipe ? 'Sou morador: usar a chave de acesso' : 'Sou da equipe do condomínio: entrar com e-mail'),
        ),
      ]),
    );
  }
}
