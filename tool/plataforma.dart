// Ferramenta da plataforma CicloCerto (Fase 0, antes da Área da Plataforma).
// Cria condomínios, cadastra a equipe e troca a chave de acesso, falando
// direto com o Firebase pela internet, com o login do DONO da plataforma.
// As regras do Firestore conferem tudo: sem ser dono, nada é gravado.
//
//   dart run tool/plataforma.dart ajuda
//
// Usa o mesmo código do app para montar a definição do condomínio, então o
// que vai para a ação nº 1 da fila é exatamente o que o app sabe ler.

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:lavanderon/data/demo/seed_conteudo.dart';
import 'package:lavanderon/data/demo/seed_definicao.dart';
import 'package:lavanderon/domain/models/models.dart';

const _ajuda = r'''
CicloCerto — ferramenta da plataforma

  dart run tool/plataforma.dart <comando> [opções]

Comandos
  definicao   Monta o arquivo da definição de um condomínio (não grava nada).
                --saida config/condominios/aurora.local.json
                --nome "Residencial Aurora" --curto Aurora
                --andares 1-6 --finais 1-4 [--blocos A,B] [--nao-existem "B-302,A-101"]
                  ou --lista apartamentos.txt (um por linha: "Casa 1", "A-302"...)
                --lavadoras 6 --secadoras 6 [--fuso -180]
                [--moradores planilha.txt]  (linhas "apartamento;primeiro nome")
              Use --exemplo vision para os dados fictícios da demonstração.

  vision      Definição do Condomínio Vision de verdade (6 andares × 18 finais,
              6+6 máquinas, sem moradores): --saida arquivo.json

  criar       Cria o condomínio: cadastro, chave de acesso e a fila nova.
                --codigo aurora --definicao arquivo.json [--chave XXXX]
                [--migrar]  (condomínio com fila de antes da plataforma, ex.: vision)

  reiniciar   Começa a fila do zero (nova época) com a definição dada.
              APAGA o uso registrado para todos os aparelhos.
                --codigo aurora --definicao arquivo.json --confirmo

  membro      Cadastra alguém da equipe (cria o login de e-mail e senha).
                --codigo aurora --email pessoa@email --nome "Ana"
                --papel sindico|subsindico|zelador|conselho
                [--uid UID]  (se o e-mail já tiver login)
                [--senha XXXXXX] (senha escolhida; sem ela, uma provisória aleatória)
                [--desligar] (tira o acesso)

  chave       Mostra ou troca a chave de acesso dos aparelhos.
                --codigo aurora [--nova XXXX | --gerar]
              Trocar a chave desliga todos os aparelhos até digitarem a nova.

  ver         Resumo do condomínio: --codigo aurora

Opções gerais
  --config config/firebase.nuvem.local.json   (projeto e chave web)
  --emulador        usa os emuladores locais (projeto demo-ciclocerto)

Login do dono: variáveis CICLOCERTO_EMAIL e CICLOCERTO_SENHA, ou pergunta.
O dono é criado uma vez à mão no console do Firebase (ver docs/PLATAFORMA.md).
''';

Future<void> main(List<String> argv) async {
  if (argv.isEmpty || argv.first == 'ajuda' || argv.contains('--help')) {
    stdout.write(_ajuda);
    return;
  }
  final comando = argv.first;
  final o = _Opcoes(argv.skip(1).toList());
  try {
    switch (comando) {
      case 'definicao':
        await _definicao(o);
      case 'vision':
        _salvar(o.exigir('saida'), definicaoVision(DateTime.now()).toMap());
      case 'criar':
        await _criar(o);
      case 'reiniciar':
        await _reiniciar(o);
      case 'membro':
        await _membro(o);
      case 'chave':
        await _chave(o);
      case 'ver':
        await _ver(o);
      case 'dono-emulador':
        await _donoEmulador(o);
      default:
        throw _Erro('Comando desconhecido: $comando. Use "ajuda".');
    }
  } on _Erro catch (e) {
    stderr.writeln('Erro: ${e.msg}');
    exitCode = 1;
  }
}

// ----------------------------------------------------------------- Comandos

Future<void> _definicao(_Opcoes o) async {
  final saida = o.exigir('saida');
  if (o['exemplo'] == 'vision') {
    _salvar(saida, definicaoExemploVision.toMap());
    return;
  }
  final nome = o.exigir('nome');
  final curto = o['curto'] ?? nome.split(' ').last;
  final List<Apartamento> aptos;
  if (o['lista'] != null) {
    aptos = apartamentosDeLista(File(o['lista']!).readAsStringSync());
  } else {
    final (andarDe, andarAte) = _faixa(o.exigir('andares'));
    final (finalDe, finalAte) = _faixa(o.exigir('finais'));
    aptos = gerarApartamentos(
      blocos: _lista(o['blocos']),
      andarDe: andarDe,
      andarAte: andarAte,
      finalDe: finalDe,
      finalAte: finalAte,
      naoExistem: _lista(o['nao-existem']).toSet(),
    );
  }
  if (aptos.isEmpty) throw _Erro('Nenhum apartamento.');
  final moradores = <Morador>[];
  if (o['moradores'] != null) {
    final porRotulo = {for (final a in aptos) normalizarRotulo(a.rotulo): a.id};
    var n = 0;
    final linhas = File(o['moradores']!).readAsLinesSync();
    for (var i = 0; i < linhas.length; i++) {
      final linha = linhas[i];
      final partes = linha.split(RegExp(r'[;\t,]')).map((s) => s.trim()).toList();
      if (partes.length < 2 || partes[1].isEmpty) continue;
      final apto = porRotulo[normalizarRotulo(partes[0])];
      if (apto == null) {
        // A 1ª linha sem número é o cabeçalho da planilha.
        if (i > 0 || RegExp(r'\d').hasMatch(partes[0])) {
          stderr.writeln('  ignorada (apartamento não existe): $linha');
        }
        continue;
      }
      moradores.add(Morador(id: 'm${++n}', aptoId: apto, nome: partes[1]));
    }
  }
  const config = ConfigRegras();
  final d = DefinicaoCondominio(
    nome: nome,
    nomeCurto: curto,
    fusoMinutos: int.parse(o['fuso'] ?? '-180'),
    apartamentos: aptos,
    moradores: moradores,
    maquinas: gerarMaquinas(
      lavadoras: int.parse(o.exigir('lavadoras')),
      secadoras: int.parse(o.exigir('secadoras')),
    ),
    config: config,
    noticias: [noticiaBoasVindas(condominio: nome, config: config, em: DateTime.now())],
    tutoriais: tutoriaisVision,
  );
  _salvar(saida, d.toMap());
  stdout.writeln('${aptos.length} apartamentos, ${moradores.length} moradores, '
      '${d.maquinas.length} máquinas.');
}

Future<void> _criar(_Opcoes o) async {
  final codigo = _codigo(o);
  final d = _lerDefinicao(o);
  final fb = await _Firebase.abrir(o);
  // --migrar: o condomínio já tem uma fila antiga (anterior à plataforma,
  // como o piloto do Vision). Cria o cadastro e a chave e começa uma época
  // nova; a fila antiga fica guardada, fora de uso.
  final migrar = o.tem('migrar');
  final existe = (await fb.ler('nuvem/$codigo')) != null;
  if (existe && !migrar) {
    throw _Erro('O condomínio "$codigo" já existe. Use "reiniciar" para começar '
        'do zero, ou --migrar se ele veio de antes da plataforma.');
  }
  if (migrar && (await fb.ler('condominios/$codigo/privado/acesso')) != null) {
    throw _Erro('"$codigo" já está na plataforma (tem chave). Use "reiniciar".');
  }
  final chave = o['chave'] ?? _aleatorio(8, numeros: true);
  // Cadastro e chave primeiro; a fila por último (quem abrir antes disso vê
  // "condomínio não encontrado", nunca um condomínio pela metade).
  final cadastro = {
    'nome': d.nome,
    'nomeCurto': d.nomeCurto,
    'ativo': true,
    'criadoEm': DateTime.now().millisecondsSinceEpoch,
    'criadoPor': fb.uid,
  };
  if (migrar) {
    await fb.gravar('condominios/$codigo', cadastro);
    await fb.gravar('condominios/$codigo/privado/acesso', {'chave': chave});
  } else {
    await fb.commit([
      _criarDoc(fb, 'condominios/$codigo', cadastro),
      _criarDoc(fb, 'condominios/$codigo/privado/acesso', {'chave': chave}),
    ]);
  }
  await fb.commit(_novaFila(fb, codigo, d, criar: !existe));
  stdout.writeln('Condomínio "$codigo" criado.');
  stdout.writeln('  Chave de acesso dos aparelhos: $chave');
  stdout.writeln('  Link para os moradores: https://<site>/c/$codigo?k=$chave');
}

Future<void> _reiniciar(_Opcoes o) async {
  final codigo = _codigo(o);
  if (!o.tem('confirmo')) {
    throw _Erro('Reiniciar apaga o uso registrado. Repita com --confirmo.');
  }
  final d = _lerDefinicao(o);
  final fb = await _Firebase.abrir(o);
  if ((await fb.ler('nuvem/$codigo')) == null) {
    throw _Erro('O condomínio "$codigo" não existe. Use "criar".');
  }
  await fb.commit(_novaFila(fb, codigo, d, criar: false));
  stdout.writeln('Fila de "$codigo" reiniciada. Os aparelhos recarregam sozinhos.');
}

Future<void> _membro(_Opcoes o) async {
  final codigo = _codigo(o);
  final papel = o.exigir('papel');
  if (!const ['sindico', 'subsindico', 'zelador', 'conselho'].contains(papel)) {
    throw _Erro('Papel inválido: $papel.');
  }
  final fb = await _Firebase.abrir(o);
  if ((await fb.ler('condominios/$codigo')) == null) {
    throw _Erro('O condomínio "$codigo" não existe.');
  }
  final email = o.exigir('email').trim().toLowerCase();
  var uid = o['uid'];
  String? senha;
  if (uid == null) {
    senha = o['senha'] ?? _aleatorio(12);
    if (senha.length < 6) throw _Erro('A senha precisa de pelo menos 6 caracteres.');
    final r = await fb.auth('accounts:signUp', {
      'email': email,
      'password': senha,
      'returnSecureToken': false,
    });
    if (r['error'] != null) {
      final msg = '${r['error']['message']}';
      throw _Erro(msg.startsWith('EMAIL_EXISTS')
          ? 'Esse e-mail já tem login. Passe o uid dele com --uid (console do Firebase → Authentication).'
          : 'Não consegui criar o login: $msg');
    }
    uid = r['localId'] as String;
  }
  await fb.gravar('condominios/$codigo/membros/$uid', {
    'nome': o['nome'] ?? email.split('@').first,
    'email': email,
    'papel': papel,
    'permissoes': Permissoes.pacote(papel).toList()..sort(),
    'ativo': !o.tem('desligar'),
    'atualizadoEm': DateTime.now().millisecondsSinceEpoch,
    'atualizadoPor': fb.uid,
  });
  stdout.writeln(o.tem('desligar')
      ? 'Acesso de $email desligado em "$codigo".'
      : '$email agora é $papel em "$codigo" (uid $uid).');
  if (senha != null) {
    stdout.writeln('  Senha provisória: $senha');
    stdout.writeln('  Peça para a pessoa entrar e usar "Esqueci a senha" para criar a dela.');
  }
}

Future<void> _chave(_Opcoes o) async {
  final codigo = _codigo(o);
  final fb = await _Firebase.abrir(o);
  final nova = o.tem('gerar') ? _aleatorio(8, numeros: true) : o['nova'];
  if (nova == null) {
    final a = await fb.ler('condominios/$codigo/privado/acesso');
    if (a == null) throw _Erro('O condomínio "$codigo" não existe.');
    stdout.writeln('Chave de "$codigo": ${a['chave']}');
    return;
  }
  if (nova.trim().length < 4) throw _Erro('Use pelo menos 4 caracteres.');
  await fb.gravar('condominios/$codigo/privado/acesso', {'chave': nova.trim()});
  stdout.writeln('Nova chave de "$codigo": ${nova.trim()}');
  stdout.writeln('  Os aparelhos antigos vão pedir a chave nova.');
}

Future<void> _ver(_Opcoes o) async {
  final codigo = _codigo(o);
  final fb = await _Firebase.abrir(o);
  final cad = await fb.ler('condominios/$codigo');
  final meta = await fb.ler('nuvem/$codigo');
  if (cad == null && meta == null) throw _Erro('O condomínio "$codigo" não existe.');
  stdout.writeln('${cad?['nome'] ?? codigo}');
  if (meta != null) {
    stdout.writeln('  fila: época ${meta['epoca']}, ${meta['seq']} ações, '
        'fuso ${meta['fusoMinutos'] ?? -180} min');
  }
  final membros = await fb.listar('condominios/$codigo/membros');
  for (final m in membros) {
    stdout.writeln('  ${m['ativo'] == true ? '•' : '×'} ${m['papel']}: ${m['nome']} <${m['email']}>');
  }
}

/// Só nos emuladores: cria o login do dono e o cadastro dele.
Future<void> _donoEmulador(_Opcoes o) async {
  if (!o.tem('emulador')) throw _Erro('Só com --emulador.');
  final email = o.exigir('email');
  final senha = o.exigir('senha');
  final fb = _Firebase._(o, emulador: true);
  final r = await fb.auth('accounts:signUp', {'email': email, 'password': senha, 'returnSecureToken': true});
  final uid = (r['localId'] ?? (throw _Erro('signUp: ${r['error']}'))) as String;
  fb.token = 'owner';
  await fb.gravar('plataforma/geral/admins/$uid', {'papel': 'dono', 'ativo': true, 'nome': 'Dono'});
  await fb.gravar('plataforma/geral', {'versaoMinima': '0.0.0'});
  stdout.writeln('Dono criado no emulador: $email ($uid)');
}

// ------------------------------------------------------------- Fila nova

List<Map<String, dynamic>> _novaFila(_Firebase fb, String codigo,
    DefinicaoCondominio d, {required bool criar}) {
  final epoca = _aleatorio(10);
  final meta = {
    'epoca': epoca,
    'ancora': DateTime.now().millisecondsSinceEpoch,
    'seq': 1,
    'fusoMinutos': d.fusoMinutos,
  };
  return [
    {
      'update': {'name': fb.nome('nuvem/$codigo'), 'fields': _campos(meta)},
      'currentDocument': {'exists': !criar},
    },
    _criarDoc(fb, 'nuvem/$codigo/epocas/$epoca/acoes/000000001', {
      'seq': 1,
      'tipo': 'inicializar',
      'dados': {'definicao': d.toMap()},
      'cliente': 'plataforma',
      'autor': fb.uid,
    }, agoraEm: 't'),
  ];
}

Map<String, dynamic> _criarDoc(_Firebase fb, String caminho, Map<String, dynamic> dados,
        {String? agoraEm}) =>
    {
      'update': {'name': fb.nome(caminho), 'fields': _campos(dados)},
      'currentDocument': {'exists': false},
      if (agoraEm != null)
        'updateTransforms': [
          {'fieldPath': agoraEm, 'setToServerValue': 'REQUEST_TIME'}
        ],
    };

// ------------------------------------------------------- Firebase (REST)

class _Firebase {
  _Firebase._(_Opcoes o, {required this.emulador}) {
    if (emulador) {
      projeto = 'demo-ciclocerto';
      chaveWeb = 'emulador';
    } else {
      final arq = File(o['config'] ?? 'config/firebase.nuvem.local.json');
      if (!arq.existsSync()) throw _Erro('Não achei ${arq.path}.');
      final c = jsonDecode(arq.readAsStringSync()) as Map<String, dynamic>;
      projeto = c['FIREBASE_PROJECT_ID'] as String;
      chaveWeb = c['FIREBASE_API_KEY'] as String;
    }
  }

  final bool emulador;
  late final String projeto;
  late final String chaveWeb;
  String token = '';
  String uid = '';

  static Future<_Firebase> abrir(_Opcoes o) async {
    final fb = _Firebase._(o, emulador: o.tem('emulador'));
    final email = Platform.environment['CICLOCERTO_EMAIL'] ?? _perguntar('E-mail do dono: ');
    final senha = Platform.environment['CICLOCERTO_SENHA'] ?? _perguntar('Senha: ', esconder: true);
    final r = await fb.auth('accounts:signInWithPassword',
        {'email': email, 'password': senha, 'returnSecureToken': true});
    if (r['idToken'] == null) {
      throw _Erro('Login do dono recusado (${r['error']?['message'] ?? 'sem resposta'}).');
    }
    fb.token = r['idToken'] as String;
    fb.uid = r['localId'] as String;
    stdout.writeln('Projeto ${fb.projeto}, conectado como $email.');
    return fb;
  }

  String get _fs => emulador
      ? 'http://127.0.0.1:8080/v1/projects/$projeto/databases/(default)/documents'
      : 'https://firestore.googleapis.com/v1/projects/$projeto/databases/(default)/documents';
  String get _auth => emulador
      ? 'http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1'
      : 'https://identitytoolkit.googleapis.com/v1';

  String nome(String caminho) => 'projects/$projeto/databases/(default)/documents/$caminho';

  Future<Map<String, dynamic>> auth(String metodo, Map<String, dynamic> corpo) async =>
      (await _http('POST', '$_auth/$metodo?key=$chaveWeb', corpo, false)).$2;

  Future<Map<String, dynamic>?> ler(String caminho) async {
    final (status, r) = await _http('GET', '$_fs/$caminho');
    if (status == 404) return null;
    _conferir(status, r, 'ler $caminho');
    return _deCampos(r['fields'] as Map<String, dynamic>? ?? {});
  }

  Future<List<Map<String, dynamic>>> listar(String caminho) async {
    final (status, r) = await _http('GET', '$_fs/$caminho?pageSize=300');
    _conferir(status, r, 'listar $caminho');
    return [
      for (final d in (r['documents'] as List? ?? const []))
        _deCampos((d as Map)['fields'] as Map<String, dynamic>? ?? {}),
    ];
  }

  Future<void> gravar(String caminho, Map<String, dynamic> dados) async {
    final (status, r) = await _http('PATCH', '$_fs/$caminho', {'fields': _campos(dados)});
    _conferir(status, r, 'gravar $caminho');
  }

  Future<void> commit(List<Map<String, dynamic>> escritas) async {
    final (status, r) = await _http('POST', '$_fs:commit', {'writes': escritas});
    _conferir(status, r, 'gravar');
  }

  void _conferir(int status, Map<String, dynamic> r, String oque) {
    if (status == 200) return;
    final msg = '${r['error']?['message'] ?? ''}'.split('\n').first;
    throw _Erro(status == 403
        ? 'Sem permissão para $oque (confira se este login é o dono da plataforma).'
        : 'Falha ao $oque (HTTP $status) $msg');
  }

  Future<(int, Map<String, dynamic>)> _http(String metodo, String url,
      [Map<String, dynamic>? corpo, bool comToken = true]) async {
    final cliente = HttpClient();
    try {
      final req = await cliente.openUrl(metodo, Uri.parse(url));
      req.headers.contentType = ContentType.json;
      if (comToken && token.isNotEmpty) {
        req.headers.set('Authorization', 'Bearer $token');
      }
      if (corpo != null) req.add(utf8.encode(jsonEncode(corpo)));
      final res = await req.close();
      final texto = await res.transform(utf8.decoder).join();
      final json = texto.isEmpty ? <String, dynamic>{} : jsonDecode(texto);
      return (res.statusCode, json is Map<String, dynamic> ? json : <String, dynamic>{});
    } on SocketException catch (e) {
      throw _Erro('Sem conexão com $url (${e.message}).');
    } finally {
      cliente.close();
    }
  }
}

// ----------------------------------------------- Valores do Firestore REST

Map<String, dynamic> _campos(Map<String, dynamic> m) =>
    {for (final e in m.entries) e.key: _valor(e.value)};

Map<String, dynamic> _valor(Object? v) => switch (v) {
      null => {'nullValue': null},
      bool b => {'booleanValue': b},
      int i => {'integerValue': '$i'},
      double d => {'doubleValue': d},
      String s => {'stringValue': s},
      List l => {
          'arrayValue': {'values': l.map(_valor).toList()}
        },
      Map m => {
          'mapValue': {'fields': _campos(m.cast<String, dynamic>())}
        },
      _ => throw _Erro('Valor sem tradução para o Firestore: $v'),
    };

Map<String, dynamic> _deCampos(Map<String, dynamic> f) =>
    {for (final e in f.entries) e.key: _deValor(e.value as Map<String, dynamic>)};

Object? _deValor(Map<String, dynamic> v) {
  if (v.containsKey('stringValue')) return v['stringValue'];
  if (v.containsKey('integerValue')) return int.parse('${v['integerValue']}');
  if (v.containsKey('doubleValue')) return (v['doubleValue'] as num).toDouble();
  if (v.containsKey('booleanValue')) return v['booleanValue'];
  if (v.containsKey('mapValue')) {
    return _deCampos((v['mapValue']['fields'] as Map<String, dynamic>?) ?? {});
  }
  if (v.containsKey('arrayValue')) {
    return [
      for (final x in (v['arrayValue']['values'] as List? ?? const []))
        _deValor(x as Map<String, dynamic>)
    ];
  }
  if (v.containsKey('timestampValue')) return v['timestampValue'];
  return null;
}

// ------------------------------------------------------------ Utilidades

class _Erro implements Exception {
  _Erro(this.msg);
  final String msg;
}

class _Opcoes {
  _Opcoes(List<String> args) {
    for (var i = 0; i < args.length; i++) {
      final a = args[i];
      if (!a.startsWith('--')) throw _Erro('Opção inesperada: $a');
      final nome = a.substring(2);
      if (i + 1 < args.length && !args[i + 1].startsWith('--')) {
        _v[nome] = args[++i];
      } else {
        _v[nome] = '';
      }
    }
  }
  final _v = <String, String>{};
  String? operator [](String k) => _v[k];
  bool tem(String k) => _v.containsKey(k);
  String exigir(String k) {
    final v = _v[k];
    if (v == null || v.isEmpty) throw _Erro('Falta --$k.');
    return v;
  }
}

String _codigo(_Opcoes o) {
  final c = o.exigir('codigo').trim().toLowerCase();
  if (!RegExp(r'^[a-z0-9][a-z0-9-]{1,39}$').hasMatch(c)) {
    throw _Erro('Código inválido: use letras minúsculas, números e "-" (ex.: aurora).');
  }
  return c;
}

DefinicaoCondominio _lerDefinicao(_Opcoes o) {
  final arq = File(o.exigir('definicao'));
  if (!arq.existsSync()) throw _Erro('Não achei ${arq.path}.');
  final d = DefinicaoCondominio.fromMap(jsonDecode(arq.readAsStringSync()) as Map);
  if (d.exemplo == null && (d.apartamentos.isEmpty || d.maquinas.isEmpty)) {
    throw _Erro('A definição precisa de apartamentos e máquinas.');
  }
  return d;
}

void _salvar(String caminho, Map<String, dynamic> mapa) {
  final arq = File(caminho)..parent.createSync(recursive: true);
  arq.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(mapa));
  stdout.writeln('Definição salva em $caminho');
}

(int, int) _faixa(String s) {
  final p = s.split('-').map((x) => int.parse(x.trim())).toList();
  return (p.first, p.last);
}

List<String> _lista(String? s) => s == null || s.trim().isEmpty
    ? const []
    : s.split(',').map((x) => x.trim()).where((x) => x.isNotEmpty).toList();

String _aleatorio(int n, {bool numeros = false}) {
  final r = Random.secure();
  const letras = 'abcdefghjkmnpqrstuvwxyz23456789';
  const digitos = '0123456789';
  final base = numeros ? digitos : letras;
  return List.generate(n, (_) => base[r.nextInt(base.length)]).join();
}

String _perguntar(String rotulo, {bool esconder = false}) {
  stdout.write(rotulo);
  if (esconder && stdin.hasTerminal) stdin.echoMode = false;
  final v = stdin.readLineSync() ?? '';
  if (esconder && stdin.hasTerminal) {
    stdin.echoMode = true;
    stdout.writeln();
  }
  return v.trim();
}
