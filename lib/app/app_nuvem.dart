import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/armazenamento.dart';
import '../data/nuvem/firestore_plataforma_repository.dart';
import '../data/nuvem/nuvem_lavanderon_repository.dart';
import '../domain/app_erro.dart';
import '../local/preparar_auth_stub.dart'
    if (dart.library.js_interop) '../local/preparar_auth_web.dart';
import '../domain/models/models.dart';
import '../ui/tema/tema.dart';
import '../ui/widgets/logo.dart';
import 'app.dart';
import 'providers.dart';
import 'router.dart';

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

/// Abertura descartada porque outra mais nova a substituiu.
class _Substituida implements Exception {
  const _Substituida();
}

class _Conexao {
  _Conexao(this.repo, this.membro, this.plataforma);
  final NuvemLavanderonRepository repo;
  final MembroEquipe? membro;

  /// Área da Plataforma (dono/suporte) ou só a equipe do condomínio
  /// (síndico). `null` em aparelho de morador.
  final FirestorePlataformaRepository? plataforma;

  /// Tela pedida no endereço (só na primeira abertura).
  String? rota;

  /// Quem já estava neste aparelho (morador ou tablet da lavanderia).
  late final InicioSessao inicio = _lembrar();

  InicioSessao _lembrar() {
    // Entrar como equipe libera o tablet e esquece o morador anterior.
    if (membro != null) {
      MemoriaSessao.apagar();
      return const InicioSessao();
    }
    final r = restaurarSessao(MemoriaSessao.ler(),
        condoId: repo.condoId, epoca: repo.epoca, morador: repo.moradorPorId);
    if (!r.entrou) MemoriaSessao.apagar();
    return r;
  }

  void fechar() {
    plataforma?.dispose();
    repo.dispose();
  }
}

/// Cadastro de quem entrou com e-mail: o membro e, para o suporte, a lista
/// de condomínios que ele atende (vazia = todos).
class _Cadastro {
  const _Cadastro(this.membro, [this.limitados = const []]);
  final MembroEquipe membro;
  final List<String> limitados;
}

/// Link de convite: `/c/{codigo}/#/convite/{token}`.
class _LinkConvite {
  const _LinkConvite(this.codigo, this.token);
  final String codigo;
  final String token;
}

_LinkConvite? _conviteDoLink() {
  final seg = Uri.base.pathSegments.where((s) => s.isNotEmpty).toList();
  final m = RegExp(r'^/?convite/([A-Za-z0-9]{20,})').firstMatch(Uri.base.fragment);
  if (m == null || seg.length < 2 || seg[0] != 'c') return null;
  final codigo = normalizarCodigo(seg[1]);
  return codigo.isEmpty ? null : _LinkConvite(codigo, m.group(1)!);
}

/// `--dart-define=EMULADOR=true`: usa os emuladores locais do Firebase
/// (Auth 9099, Firestore 8080), para testar sem tocar no projeto real.
/// Ver config/firebase.emulador.json. Porta 8080 ocupada neste computador:
/// `--dart-define=EMULADOR_FIRESTORE=8085` (e a mesma no emulador).
const _emulador = bool.fromEnvironment('EMULADOR');
const _portaEmulador = int.fromEnvironment('EMULADOR_FIRESTORE', defaultValue: 8080);

Future<FirebaseApp> _iniciar([String? nome]) async {
  if (_emulador) {
    // O Auth precisa apontar para o emulador ANTES de restaurar o login
    // guardado (senão vai ao servidor real com a chave falsa).
    final n = 'ciclocerto-${nome ?? 'principal'}';
    await prepararAuthLocal(_opcoes, nome: n);
    final app = Firebase.app(n);
    FirebaseFirestore.instanceFor(app: app).useFirestoreEmulator('127.0.0.1', _portaEmulador);
    return app;
  }
  return nome == null
      ? Firebase.initializeApp(options: _opcoes)
      : Firebase.initializeApp(name: nome, options: _opcoes);
}

Future<FirebaseApp>? _app;
Future<FirebaseApp> _firebase() => _app ??= _iniciar();

/// App separado, só para conferir se um e-mail é da equipe antes de trocar
/// o login principal (assim a fila aberta não fica sem permissão no meio).
Future<FirebaseApp>? _appVerificacao;
Future<FirebaseApp> _firebaseVerificacao() =>
    _appVerificacao ??= _iniciar('verificacao');

/// Lê o cadastro da pessoa: dono/suporte da plataforma ou membro da equipe
/// do condomínio. `null` = não é da equipe.
Future<_Cadastro?> _lerMembro(
    FirebaseFirestore db, String condoId, User user) async {
  try {
    final adm = await db.doc('plataforma/geral/admins/${user.uid}').get();
    final a = adm.data();
    if (a != null && a['ativo'] == true) {
      final limitados = (a['condominios'] as List?)?.cast<String>() ?? const [];
      if (limitados.isEmpty || limitados.contains(condoId)) {
        return _Cadastro(
            MembroEquipe(
              uid: user.uid,
              nome: a['nome'] as String? ?? user.email ?? 'CicloCerto',
              email: user.email ?? '',
              papel: a['papel'] as String? ?? 'suporte',
              permissoes: Permissoes.todas,
              plataforma: true,
            ),
            a['papel'] == 'dono' ? const [] : limitados);
      }
    }
  } on FirebaseException catch (_) {}
  try {
    final mem = await db.doc('condominios/$condoId/membros/${user.uid}').get();
    final m = mem.data();
    if (m != null && m['ativo'] == true) {
      return _Cadastro(MembroEquipe(
        uid: user.uid,
        nome: m['nome'] as String? ?? user.email ?? 'Equipe',
        email: user.email ?? '',
        papel: m['papel'] as String? ?? 'zelador',
        permissoes: {...((m['permissoes'] as List?)?.cast<String>() ?? const [])},
      ));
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

/// [aoReiniciar]: a fila de outro condomínio aberto pela plataforma foi
/// reiniciada (o app reabre tudo).
Future<_Conexao> _conectar(_Endereco e, {required void Function() aoReiniciar}) async {
  final app = await _firebase();
  final auth = FirebaseAuth.instanceFor(app: app);
  final db = FirebaseFirestore.instanceFor(app: app);
  await auth.authStateChanges().first; // espera o login guardado voltar
  if (auth.currentUser == null) await auth.signInAnonymously();
  final user = auth.currentUser!;
  final cadastro = user.isAnonymous ? null : await _lerMembro(db, e.condoId, user);
  final membro = cadastro?.membro;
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
  String autor() => auth.currentUser?.uid ?? '';
  final plataforma = membro == null
      ? null
      : FirestorePlataformaRepository(
          db: db,
          uid: user.uid,
          nomeAutor: membro.nome,
          atual: repo,
          abrirMotor: (id) =>
              NuvemLavanderonRepository.abrir(db, id, autor: autor, podeGravarFoto: true),
          aoReiniciar: aoReiniciar,
          plataforma: membro.plataforma,
          limitados: cadastro!.limitados,
        );
  return _Conexao(repo, membro, plataforma);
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
      _ => AppErro('LOGIN_INVALIDO', 'Não deu para entrar agora. Tente de novo em alguns minutos.'),
    };

class AppNuvem extends StatefulWidget {
  const AppNuvem({super.key});
  @override
  State<AppNuvem> createState() => _AppNuvemState();
}

class _AppNuvemState extends State<AppNuvem> {
  _Endereco? _endereco = _descobrir();
  _LinkConvite? _convite = _conviteDoLink();

  /// Tela do endereço (o QR de uma máquina, a página recarregada). Lida já,
  /// antes que a tela "carregando" troque o endereço.
  String? _rota = rotaDoLink(Uri.base);
  Future<_Conexao>? _futuro;
  _Conexao? _atual;
  StreamSubscription<void>? _subReinicio;
  int _geracao = 0;

  /// Número da última abertura pedida (só a mais nova vale).
  int _tentativa = 0;

  @override
  void initState() {
    super.initState();
    // O token já foi lido: tira o "#/convite/..." do endereço (não fica no
    // histórico e o app não tenta abrir essa rota depois).
    if (_convite != null) trocarEndereco('/c/${_convite!.codigo}/');
    if (_endereco != null && _convite == null) _futuro = _vigiado(_abrir(_endereco!));
  }

  @override
  void dispose() {
    _subReinicio?.cancel();
    _atual?.fechar();
    super.dispose();
  }

  Future<_Conexao> _abrir(_Endereco e) async {
    final minha = ++_tentativa;
    final c = await _conectar(e, aoReiniciar: _reconectar);
    if (minha != _tentativa || !mounted) {
      // Uma tentativa mais nova já tomou o lugar desta (ou o app saiu do
      // condomínio): fecha esta, sem mexer na que está na tela.
      c.fechar();
      throw const _Substituida();
    }
    _subReinicio?.cancel();
    _subReinicio = c.repo.reiniciado.listen((_) => _reconectar());
    c.rota = _rota;
    _rota = null;
    final velho = _atual;
    _atual = c;
    if (velho != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => velho.fechar());
    }
    return c;
  }

  /// O erro vai para a tela (FutureBuilder); se uma tentativa nova
  /// substituir esta antes, o erro dela não vira "Uncaught" no console.
  Future<_Conexao> _vigiado(Future<_Conexao> f) => f..ignore();

  /// Reabre o condomínio (depois de entrar ou sair da conta da equipe).
  void _reconectar() {
    if (!mounted) return;
    setState(() {
      _geracao++;
      _futuro = _endereco == null ? null : _vigiado(_abrir(_endereco!));
    });
  }

  void _usarCodigo(String codigo, String? chave) {
    setState(() {
      _endereco = _Endereco(normalizarCodigo(codigo), chave);
      _geracao++;
      _futuro = _vigiado(_abrir(_endereco!));
    });
  }

  Future<void> _esquecerCondominio() async {
    apagarLocal(_chaveGuardada);
    MemoriaSessao.apagar();
    final auth = FirebaseAuth.instanceFor(app: await _firebase());
    if (auth.currentUser?.isAnonymous == false) await auth.signOut();
    if (!mounted) return;
    _tentativa++; // uma abertura em andamento não volta para a tela
    setState(() {
      _endereco = null;
      _futuro = null;
      _geracao++;
    });
    final velho = _atual;
    _atual = null;
    WidgetsBinding.instance.addPostFrameCallback((_) => velho?.fechar());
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

  /// Saiu da tela do convite (aceitou ou não): tira o `#/convite/...` do
  /// endereço e abre o condomínio (como equipe, se aceitou).
  void _depoisDoConvite() {
    final c = _convite;
    if (c == null) return;
    trocarEndereco('/c/${c.codigo}/');
    setState(() => _convite = null);
    _usarCodigo(c.codigo, _endereco?.condoId == c.codigo ? _endereco?.chave : null);
  }

  @override
  Widget build(BuildContext context) {
    final convite = _convite;
    if (convite != null) {
      return _TelaConvite(
        codigo: convite.codigo,
        token: convite.token,
        onPronto: _depoisDoConvite,
      );
    }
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
              // O condomínio aberto: o deste aparelho ou, no modo suporte
              // da plataforma, o escolhido.
              lavanderonRepositoryProvider.overrideWith((ref) {
                final p = c.plataforma;
                return p == null ? c.repo : p.motor(ref.watch(condoAbertoProvider));
              }),
              plataformaRepositoryProvider.overrideWithValue(c.plataforma),
              contaEquipeProvider.overrideWithValue(_ContaNuvem(this, c)),
              membroInicialProvider.overrideWithValue(c.membro),
              memoriaSessaoProvider.overrideWithValue(
                  MemoriaSessao(c.repo.condoId, epoca: c.repo.epoca)),
              inicioSessaoProvider.overrideWithValue(c.inicio),
              if (c.rota != null) rotaInicialProvider.overrideWithValue(c.rota!),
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
          erro: switch (erro) {
            null => null,
            AppErro() => erro.mensagem,
            _ => 'Não deu para abrir a lavanderia. Confira a internet e tente de novo.',
          },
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
        // Telas fora do app: outro endereço (ex.: "#/convite/..." colado
        // numa aba já aberta) é ignorado e a tela atual continua.
        onUnknownRoute: (s) => PageRouteBuilder<void>(
          settings: s,
          pageBuilder: (c, _, _) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (c.mounted && Navigator.of(c).canPop()) Navigator.of(c).pop();
            });
            return const SizedBox.shrink();
          },
        ),
      );
}

class _TelaCarregando extends StatefulWidget {
  const _TelaCarregando({this.erro, required this.onTentar, required this.onTrocar});
  final String? erro;
  final VoidCallback onTentar;
  final VoidCallback onTrocar;
  @override
  State<_TelaCarregando> createState() => _TelaCarregandoState();
}

class _TelaCarregandoState extends State<_TelaCarregando> {
  /// Tenta sozinho de tempos em tempos: o tablet da parede pode ligar antes
  /// da internet do prédio voltar e não tem ninguém para tocar no botão.
  Timer? _denovo;

  /// No tablet da lavanderia ninguém troca de condomínio por aqui.
  final _tablet = MemoriaSessao.ler()?.tablet ?? false;

  void _agendar() {
    _denovo?.cancel();
    _denovo = widget.erro == null
        ? null
        : Timer(const Duration(seconds: 30), widget.onTentar);
  }

  @override
  void initState() {
    super.initState();
    _agendar();
  }

  @override
  void didUpdateWidget(_TelaCarregando velho) {
    super.didUpdateWidget(velho);
    if (velho.erro != widget.erro) _agendar();
  }

  @override
  void dispose() {
    _denovo?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _Moldura(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const LogoCicloCerto(altura: 40),
          const SizedBox(height: 28),
          if (widget.erro != null) ...[
            const Text('Não foi possível abrir a lavanderia.',
                textAlign: TextAlign.center,
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
            const SizedBox(height: 8),
            Text(widget.erro!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Cores.textoSuave)),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: widget.onTentar,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Tentar de novo'),
            ),
            if (!_tablet) ...[
              const SizedBox(height: 6),
              TextButton(onPressed: widget.onTrocar, child: const Text('Trocar de condomínio')),
            ],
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
    } catch (e) {
      debugPrint('CicloCerto: login da equipe: $e');
      if (mounted) setState(() => _erro = 'Não foi possível entrar. Verifique a internet e tente de novo.');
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

/// "Aceitar convite" (link `/c/{codigo}/#/convite/{token}`): a pessoa cria a
/// senha (ou entra, se já tem conta) com o e-mail do convite e vira parte
/// da equipe. Não precisa da chave de acesso do condomínio.
class _TelaConvite extends StatefulWidget {
  const _TelaConvite({required this.codigo, required this.token, required this.onPronto});
  final String codigo;
  final String token;
  final VoidCallback onPronto;

  @override
  State<_TelaConvite> createState() => _TelaConviteState();
}

class _TelaConviteState extends State<_TelaConvite> {
  final _senha = TextEditingController();
  final _senha2 = TextEditingController();
  Convite? _convite;
  String? _condominio;
  String? _erro;
  String? _aviso;
  bool _carregando = true;
  bool _ocupado = false;
  bool _jaTenhoConta = false;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  @override
  void dispose() {
    _senha.dispose();
    _senha2.dispose();
    super.dispose();
  }

  Future<void> _carregar() async {
    try {
      final app = await _firebase();
      final auth = FirebaseAuth.instanceFor(app: app);
      final db = FirebaseFirestore.instanceFor(app: app);
      await auth.authStateChanges().first;
      if (auth.currentUser == null) await auth.signInAnonymously();
      final v = await FirestorePlataformaRepository.lerConviteNa(db, widget.codigo, widget.token);
      final nome = await FirestorePlataformaRepository.nomeNoConvite(db, widget.codigo, widget.token);
      if (!mounted) return;
      setState(() {
        _convite = v;
        _condominio = nome;
        _carregando = false;
      });
    } on AppErro catch (e) {
      if (mounted) {
        setState(() {
          _erro = e.mensagem;
          _carregando = false;
        });
      }
    } catch (e) {
      debugPrint('CicloCerto: convite não aberto: $e');
      if (mounted) {
        setState(() {
          _erro = 'Não foi possível abrir o convite. Verifique a internet e tente de novo.';
          _carregando = false;
        });
      }
    }
  }

  Future<void> _aceitar() async {
    final v = _convite!;
    final senha = _senha.text;
    if (senha.length < 6) {
      setState(() => _erro = 'A senha precisa de pelo menos 6 caracteres.');
      return;
    }
    if (!_jaTenhoConta && senha != _senha2.text) {
      setState(() => _erro = 'As duas senhas não são iguais.');
      return;
    }
    setState(() {
      _ocupado = true;
      _erro = null;
      _aviso = null;
    });
    try {
      final app = await _firebase();
      final auth = FirebaseAuth.instanceFor(app: app);
      final db = FirebaseFirestore.instanceFor(app: app);
      // Já entrou com este e-mail (tentativa anterior que falhou depois do
      // login): só falta aceitar.
      final jaLogado = auth.currentUser?.email?.toLowerCase() == v.email;
      try {
        if (jaLogado) {
          // nada a fazer
        } else if (_jaTenhoConta) {
          await auth.signInWithEmailAndPassword(email: v.email, password: senha);
        } else {
          await auth.createUserWithEmailAndPassword(email: v.email, password: senha);
        }
      } on FirebaseAuthException catch (e) {
        if (e.code == 'email-already-in-use') {
          setState(() {
            _jaTenhoConta = true;
            _erro = 'Este e-mail já tem conta no CicloCerto. Digite a senha dela.';
          });
          return;
        }
        if (e.code == 'weak-password') {
          setState(() => _erro = 'Senha fraca. Use pelo menos 6 caracteres, misturando letras e números.');
          return;
        }
        throw _erroAuth(e);
      }
      final user = auth.currentUser!;
      await FirestorePlataformaRepository.aceitarNa(db,
          uid: user.uid, email: user.email ?? v.email, condoId: widget.codigo, token: widget.token);
      widget.onPronto();
    } on AppErro catch (e) {
      if (mounted) setState(() => _erro = e.mensagem);
    } catch (e) {
      debugPrint('CicloCerto: convite não aceito: $e');
      if (mounted) {
        setState(() => _erro = 'Não foi possível aceitar o convite. Verifique a internet e tente de novo.');
      }
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<void> _esqueci() async {
    final auth = FirebaseAuth.instanceFor(app: await _firebase());
    try {
      await auth.sendPasswordResetEmail(email: _convite!.email);
      if (mounted) {
        setState(() {
          _erro = null;
          _aviso = 'Enviamos um e-mail para ${_convite!.email} com o link para criar uma senha nova.';
        });
      }
    } on FirebaseAuthException catch (e) {
      if (mounted) setState(() => _erro = _erroAuth(e).mensagem);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final v = _convite;
    final agora = DateTime.now();
    return _Moldura(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        const LogoCicloCerto(altura: 36),
        const SizedBox(height: 26),
        if (_carregando) ...[
          const Center(child: SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 3))),
          const SizedBox(height: 14),
          const Text('Abrindo o convite…', textAlign: TextAlign.center, style: TextStyle(color: Cores.textoSuave)),
        ] else if (v == null) ...[
          Text('Convite não encontrado', style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w900)),
          const SizedBox(height: 8),
          Text(_erro ?? 'Peça um link novo para quem convidou você.', style: const TextStyle(color: Cores.textoSuave)),
          const SizedBox(height: 18),
          OutlinedButton(onPressed: widget.onPronto, child: const Text('Abrir o app')),
        ] else if (!v.pendente(agora)) ...[
          Text('Este convite está ${v.situacao(agora).toLowerCase()}', style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w900)),
          const SizedBox(height: 8),
          Text(
              v.usadoEm != null
                  ? 'Ele já foi usado. Se foi você, entre com o seu e-mail e senha.'
                  : 'Peça um link novo para quem convidou você.',
              style: const TextStyle(color: Cores.textoSuave)),
          const SizedBox(height: 18),
          OutlinedButton(onPressed: widget.onPronto, child: const Text('Abrir o app')),
        ] else ...[
          Text('Olá, ${v.nome}!', style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w900)),
          const SizedBox(height: 8),
          Text(
              'Você foi convidado(a) para a equipe ${_condominio == null ? 'do condomínio' : 'do $_condominio'} '
              'como ${rotuloPapel(v.papel)}.',
              style: const TextStyle(color: Cores.textoSuave)),
          const SizedBox(height: 20),
          InputDecorator(
            decoration: const InputDecoration(labelText: 'Seu e-mail', prefixIcon: Icon(Icons.alternate_email_rounded)),
            child: Text(v.email, style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _senha,
            obscureText: true,
            onSubmitted: (_) => _jaTenhoConta ? _aceitar() : null,
            decoration: InputDecoration(
                labelText: _jaTenhoConta ? 'Sua senha' : 'Crie uma senha',
                helperText: _jaTenhoConta ? null : 'Pelo menos 6 caracteres',
                prefixIcon: const Icon(Icons.lock_rounded)),
          ),
          if (!_jaTenhoConta) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _senha2,
              obscureText: true,
              onSubmitted: (_) => _aceitar(),
              decoration: const InputDecoration(labelText: 'Repita a senha', prefixIcon: Icon(Icons.lock_outline_rounded)),
            ),
          ],
          if (_erro != null) ...[
            const SizedBox(height: 12),
            Text(_erro!, style: const TextStyle(color: Cores.problema, fontWeight: FontWeight.w700)),
          ],
          if (_aviso != null) ...[
            const SizedBox(height: 12),
            Text(_aviso!, style: const TextStyle(fontWeight: FontWeight.w700)),
          ],
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: _ocupado ? null : _aceitar,
            icon: _ocupado
                ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                : const Icon(Icons.how_to_reg_rounded),
            label: const Text('Aceitar o convite'),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: _ocupado
                ? null
                : () => setState(() {
                      _jaTenhoConta = !_jaTenhoConta;
                      _erro = null;
                    }),
            child: Text(_jaTenhoConta ? 'Ainda não tenho conta: criar senha' : 'Já tenho conta no CicloCerto'),
          ),
          if (_jaTenhoConta) TextButton(onPressed: _ocupado ? null : _esqueci, child: const Text('Esqueci a senha')),
        ],
      ]),
    );
  }
}
