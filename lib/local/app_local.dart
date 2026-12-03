import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../ui/tema/tema.dart';
import 'conteudo_local.dart';
import 'firebase_local.dart';
import 'operacao_local.dart';
import 'push_local.dart';
import 'relatos_local.dart';
import 'tablet_local.dart';

class AppLocal extends StatelessWidget {
  const AppLocal({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Lavanderon',
    debugShowCheckedModeBanner: false,
    theme: temaLavanderon(),
    locale: const Locale('pt', 'BR'),
    supportedLocales: const [Locale('pt', 'BR')],
    localizationsDelegates: const [
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    home: const PainelLocal(),
  );
}

const _falhasDoServico = {
  'deadline-exceeded',
  'internal',
  'not-found',
  'unavailable',
};

String _mensagem(Object erro) {
  if (erro is FirebaseFunctionsException) {
    final detalhes = erro.details;
    final codigo = detalhes is Map ? detalhes['codigo'] : null;
    final mensagens = {
      'APTO_INEXISTENTE': ambienteNuvem
          ? 'Confira apartamento, nome e código.'
          : 'Esse número não existe no prédio.',
      'LOGIN_INVALIDO': ambienteNuvem
          ? 'Confira apartamento, nome e código.'
          : 'Apartamento ou nome não encontrado.',
      'CREDENCIAIS_INVALIDAS': ambienteNuvem
          ? 'Confira apartamento, nome e código.'
          : 'Apartamento ou nome não encontrado.',
      'APTO_SUSPENSO': 'Seu apartamento está suspenso para novas reservas.',
      'SLOT_OCUPADO': 'Este horário acabou de ser ocupado. Escolha outro.',
      'MAQUINA_INDISPONIVEL': 'Não há máquina livre neste horário.',
      'HORARIO_INVALIDO':
          'Escolha um horário futuro dentro do período permitido.',
      'LIMITE': 'O limite de reservas foi atingido.',
      'MUITAS_TENTATIVAS': 'Muitas tentativas. Aguarde e tente novamente.',
    };
    if (mensagens.containsKey(codigo)) return mensagens[codigo]!;
    if (_falhasDoServico.contains(erro.code)) {
      return 'O serviço da lavanderia está indisponível. Tente novamente.';
    }
    return (erro.message?.isNotEmpty == true
        ? erro.message!
        : 'Não foi possível concluir a operação. Tente novamente.');
  }
  if (erro is FirebaseAuthException) {
    return 'Não foi possível entrar. Confira seus dados e tente novamente.';
  }
  return ambienteNuvem
      ? 'Não foi possível conectar. Verifique a configuração e tente novamente.'
      : 'Não foi possível conectar ao ambiente local. Verifique os emuladores e tente novamente.';
}

class PainelLocal extends StatefulWidget {
  const PainelLocal({super.key});
  @override
  State<PainelLocal> createState() => _PainelLocalState();
}

class _PainelLocalState extends State<PainelLocal> {
  late Future<FirebaseLocal> conexao = FirebaseLocal.conectar();
  Stream<User?>? authStream;
  String? perfilUid;
  Future<IdTokenResult>? perfil;
  @override
  Widget build(BuildContext context) => FutureBuilder<FirebaseLocal>(
    future: conexao,
    builder: (context, snap) {
      if (snap.hasError) {
        return Scaffold(
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(_mensagem(snap.error!)),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: () =>
                      setState(() => conexao = FirebaseLocal.conectar()),
                  child: const Text('Tentar novamente'),
                ),
              ],
            ),
          ),
        );
      }
      if (!snap.hasData) {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
      final cliente = snap.data!;
      return StreamBuilder<User?>(
        stream: authStream ??= cliente.auth.authStateChanges(),
        builder: (context, auth) {
          if (auth.connectionState == ConnectionState.waiting) {
            return const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            );
          }
          final usuario = auth.data;
          if (usuario == null) {
            perfilUid = null;
            perfil = null;
            return _Login(cliente: cliente);
          }
          if (perfilUid != usuario.uid) {
            perfilUid = usuario.uid;
            perfil = usuario.getIdTokenResult();
          }
          return FutureBuilder<IdTokenResult>(
            key: ValueKey(usuario.uid),
            future: perfil,
            builder: (context, token) {
              if (token.hasError) {
                return Scaffold(
                  body: Center(
                    child: OutlinedButton(
                      onPressed: () =>
                          setState(() => perfil = usuario.getIdTokenResult()),
                      child: const Text('Tentar abrir a sessão novamente'),
                    ),
                  ),
                );
              }
              if (!token.hasData) {
                return const Scaffold(
                  body: Center(child: CircularProgressIndicator()),
                );
              }
              final claims = token.data!.claims;
              if (claims?['role'] == 'tablet') {
                return TabletLocal(
                  cliente: cliente,
                  agendaBuilder: (context, clienteSessao, sair, concluir) =>
                      _Agenda(
                        cliente: clienteSessao,
                        sair: sair,
                        concluirTablet: concluir,
                      ),
                );
              }
              return _Agenda(
                cliente: cliente,
                key: ValueKey(usuario.uid),
                acessoAdministrativo:
                    claims?['role'] == 'sindico' &&
                    claims?['condoId'] == 'vision',
              );
            },
          );
        },
      );
    },
  );
}

class _Login extends StatefulWidget {
  const _Login({required this.cliente});
  final FirebaseLocal cliente;
  @override
  State<_Login> createState() => _LoginState();
}

class _LoginState extends State<_Login> {
  final primeiro = TextEditingController();
  final segundo = TextEditingController();
  final codigo = TextEditingController();
  bool admin = false, carregando = false;
  String? erro;
  @override
  void dispose() {
    primeiro.dispose();
    segundo.dispose();
    codigo.dispose();
    super.dispose();
  }

  Future<void> entrar() async {
    setState(() {
      carregando = true;
      erro = null;
    });
    try {
      if (!admin &&
          ambienteNuvem &&
          !RegExp(r'^\d{6}$').hasMatch(codigo.text)) {
        if (mounted) setState(() => erro = 'Informe o código de 6 dígitos.');
        return;
      }
      if (admin) {
        await widget.cliente.auth.signInWithEmailAndPassword(
          email: primeiro.text.trim(),
          password: segundo.text,
        );
      } else {
        final result = await widget.cliente.functions
            .httpsCallable('loginMorador')
            .call<Map<String, dynamic>>({
              'apto': primeiro.text.trim(),
              'nome': segundo.text.trim(),
              if (ambienteNuvem) 'codigo': codigo.text,
            });
        final token = result.data['token'];
        if (token is! String || token.isEmpty) {
          throw const FormatException('Token inválido');
        }
        await widget.cliente.auth.signInWithCustomToken(token);
      }
    } catch (e) {
      if (mounted) setState(() => erro = _mensagem(e));
    } finally {
      if (mounted) {
        codigo.clear();
        setState(() => carregando = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Lavanderon · Vision')),
    body: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Bem-vindo ao Vision',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 8),
                  const Text('Entre para consultar a agenda da lavanderia.'),
                  const SizedBox(height: 20),
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, label: Text('Morador')),
                      ButtonSegment(value: true, label: Text('Administração')),
                    ],
                    selected: {admin},
                    onSelectionChanged: carregando
                        ? null
                        : (s) => setState(() {
                            admin = s.first;
                            primeiro.clear();
                            segundo.clear();
                            codigo.clear();
                            erro = null;
                          }),
                  ),
                  const SizedBox(height: 20),
                  TextField(
                    controller: primeiro,
                    enabled: !carregando,
                    decoration: InputDecoration(
                      labelText: admin ? 'E-mail' : 'Apartamento',
                    ),
                    keyboardType: admin
                        ? TextInputType.emailAddress
                        : TextInputType.text,
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: segundo,
                    enabled: !carregando,
                    obscureText: admin,
                    decoration: InputDecoration(
                      labelText: admin ? 'Senha' : 'Primeiro nome',
                    ),
                    onSubmitted: (_) {
                      if (!carregando) entrar();
                    },
                  ),
                  if (!admin && ambienteNuvem) ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: codigo,
                      enabled: !carregando,
                      obscureText: true,
                      autocorrect: false,
                      enableSuggestions: false,
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      decoration: const InputDecoration(
                        labelText: 'Código do apartamento (6 dígitos)',
                      ),
                    ),
                  ],
                  if (erro != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(
                        erro!,
                        style: const TextStyle(color: Cores.problema),
                      ),
                    ),
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: carregando ? null : entrar,
                    child: Text(carregando ? 'Entrando…' : 'Entrar'),
                  ),
                  if (!admin)
                    TextButton(
                      onPressed: carregando
                          ? null
                          : () => solicitarAcessoLocal(
                              context,
                              widget.cliente,
                              primeiro.text,
                              segundo.text,
                            ),
                      child: const Text('Pedir acesso'),
                    ),
                  if (!ambienteNuvem ||
                      const bool.fromEnvironment('EXIBIR_TABLET'))
                    TextButton(
                      onPressed: carregando
                          ? null
                          : () => Navigator.of(context).push<void>(
                              MaterialPageRoute(
                                builder: (_) =>
                                    ParearTabletLocal(cliente: widget.cliente),
                              ),
                            ),
                      child: const Text('Parear tablet da lavanderia'),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _ConsultaMaquinas extends StatefulWidget {
  const _ConsultaMaquinas({
    required this.cliente,
    required this.tentarNovamente,
  });

  final FirebaseLocal cliente;
  final VoidCallback tentarNovamente;

  @override
  State<_ConsultaMaquinas> createState() => _ConsultaMaquinasState();
}

class _ConsultaMaquinasState extends State<_ConsultaMaquinas> {
  late final maquinas = widget.cliente.consultarMaquinas();

  @override
  Widget build(BuildContext context) => FutureBuilder<List<MaquinaLocal>>(
    future: maquinas,
    builder: (context, snap) {
      final dados = snap.data;
      final falha = snap.error;
      return operacaoLista([
        const OperacaoTitulo('Administração'),
        const Text(
          'As operações da lavanderia estão indisponíveis. '
          'A consulta das máquinas funciona em modo somente leitura.',
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: widget.tentarNovamente,
            icon: const Icon(Icons.refresh),
            label: const Text('Tentar abrir o painel'),
          ),
        ),
        const SizedBox(height: 20),
        const OperacaoTitulo('Máquinas cadastradas'),
        if (falha != null)
          Text(
            falha is FirebaseException && falha.code == 'permission-denied'
                ? 'Esta conta não tem mais acesso à consulta das máquinas.'
                : 'Não foi possível consultar as máquinas. Tente novamente.',
          )
        else if (dados == null)
          const Center(child: CircularProgressIndicator())
        else if (dados.isEmpty)
          const Text('Nenhuma máquina cadastrada.')
        else
          for (final maquina in dados)
            ListTile(
              title: Text(maquina.nome),
              subtitle: Text(
                'Último estado registrado: ${situacaoMaquina(maquina.status, maquina.situacao)}'
                ' · Ciclo de ${maquina.cicloMin} min',
              ),
            ),
      ]);
    },
  );
}

class _Agenda extends StatefulWidget {
  const _Agenda({
    super.key,
    required this.cliente,
    this.acessoAdministrativo = false,
    this.sair,
    this.concluirTablet,
  });
  final FirebaseLocal cliente;
  final bool acessoAdministrativo;
  final VoidCallback? sair;
  final void Function(String mensagem)? concluirTablet;
  @override
  State<_Agenda> createState() => _AgendaState();
}

class _AgendaState extends State<_Agenda> {
  Map<String, dynamic>? sessao;
  PushLocal? push;
  StreamSubscription<String>? avisosPush;
  bool alterandoPush = false, sincronizandoPush = false;
  Future<void>? sincronizacaoPush;
  String? erro, data, maquinaId, intencao, ultimaChave;
  String tipo = 'lavadora';
  String? secadoraComboId;
  int? hora;
  bool carregando = true, enviando = false;
  bool consultaSemOperacao = false;
  Timer? relogio, segundos;
  final Stopwatch tempoDecorrido = Stopwatch();
  int? agoraOficialMs;
  bool combo = false;
  final Map<String, String> chavesAcoes = {};
  int versaoAtualizacao = 0;
  late final Stream<List<MaquinaLocal>> maquinasStream = cliente.maquinas();
  late final fechamentosStream = cliente.firestore
      .collection('condominios/vision/fechamentos')
      .where('status', isEqualTo: 'ativo')
      .snapshots();
  String? agendaDia;
  Stream<QuerySnapshot<Map<String, dynamic>>>? agendaStream;
  Stream<QuerySnapshot<Map<String, dynamic>>>? reservasStream;
  FirebaseLocal get cliente => widget.cliente;
  @override
  void initState() {
    super.initState();
    if (ambienteNuvem && widget.sair == null) {
      push = PushLocal(cliente);
      sincronizandoPush = true;
      sincronizacaoPush = push!
          .sincronizar()
          .catchError((Object _) {})
          .whenComplete(() {
            if (mounted) setState(() => sincronizandoPush = false);
          });
    }
    atualizar();
    relogio = Timer.periodic(const Duration(minutes: 1), (_) => atualizar());
    segundos = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && agoraOficialMs != null) setState(() {});
    });
  }

  @override
  void dispose() {
    relogio?.cancel();
    segundos?.cancel();
    unawaited(avisosPush?.cancel());
    push?.dispose();
    super.dispose();
  }

  Future<void> atualizar() async {
    final versao = ++versaoAtualizacao;
    try {
      final result = await cliente.functions
          .httpsCallable('sessaoAtual')
          .call<Map<String, dynamic>>();
      if (!mounted || versao != versaoAtualizacao) return;
      setState(() {
        if (sessao == null) erro = null;
        consultaSemOperacao = false;
        sessao = result.data;
        final agora = result.data['agoraMs'];
        if (agora is num) {
          agoraOficialMs = agora.toInt();
          tempoDecorrido
            ..reset()
            ..start();
        }
        data ??= sessao!['dataHoje'] as String;
        if (data!.compareTo(sessao!['dataHoje'] as String) < 0 ||
            data!.compareTo(sessao!['dataLimite'] as String) > 0) {
          data = sessao!['dataHoje'] as String;
          mudou();
        }
        carregando = false;
      });
      if (result.data['papel'] == 'morador' &&
          ambienteNuvem &&
          widget.sair == null &&
          push != null) {
        final uid = cliente.auth.currentUser?.uid;
        avisosPush ??= push!.mensagens.listen((_) {
          if (!mounted ||
              sessao?['papel'] != 'morador' ||
              uid == null ||
              cliente.auth.currentUser?.uid != uid) {
            return;
          }
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Você tem um novo aviso. Abra a caixa de avisos para conferir.',
              ),
            ),
          );
        });
      } else if (avisosPush != null) {
        unawaited(avisosPush!.cancel());
        avisosPush = null;
      }
    } catch (e) {
      if (mounted && versao == versaoAtualizacao) {
        setState(() {
          erro = _mensagem(e);
          consultaSemOperacao =
              sessao == null &&
              ambienteNuvem &&
              widget.acessoAdministrativo &&
              e is FirebaseFunctionsException &&
              _falhasDoServico.contains(e.code);
          carregando = false;
        });
      }
    }
  }

  void tentarCarregarSessao() {
    setState(() => carregando = true);
    unawaited(atualizar());
  }

  Widget corpoSemSessao() {
    if (consultaSemOperacao) {
      return _ConsultaMaquinas(
        cliente: cliente,
        tentarNovamente: tentarCarregarSessao,
      );
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              erro ?? 'Não foi possível carregar a sessão.',
              textAlign: TextAlign.center,
            ),
            OutlinedButton(
              onPressed: tentarCarregarSessao,
              child: const Text('Tentar novamente'),
            ),
          ],
        ),
      ),
    );
  }

  void mudou() {
    hora = null;
    intencao = null;
    ultimaChave = null;
  }

  Future<void> selecionarData() async {
    final hoje = DateTime.parse(sessao!['dataHoje'] as String);
    final limite = DateTime.parse(sessao!['dataLimite'] as String);
    final escolha = await showDatePicker(
      context: context,
      useRootNavigator: false,
      initialDate: DateTime.parse(data!).isBefore(hoje)
          ? hoje
          : DateTime.parse(data!),
      firstDate: hoje,
      lastDate: limite,
      locale: const Locale('pt', 'BR'),
    );
    if (escolha != null && mounted) {
      setState(() {
        data = DateFormat('yyyy-MM-dd').format(escolha);
        mudou();
      });
    }
  }

  bool futuro(int h) {
    final s = sessao!;
    final hoje = s['dataHoje'] as String, limite = s['dataLimite'] as String;
    if (data!.compareTo(hoje) < 0 || data!.compareTo(limite) > 0) return false;
    if (data == hoje && h <= (s['horaAtual'] as num).toInt()) return false;
    if (data == limite && h > (s['horaLimite'] as num).toInt()) return false;
    return true;
  }

  Future<void> reservar() async {
    if (hora == null) return;
    final assinatura = '$data|$tipo|$maquinaId|$secadoraComboId|$hora|$combo';
    if (intencao != assinatura) {
      intencao = assinatura;
      ultimaChave = const Uuid().v4();
    }
    setState(() {
      enviando = true;
      erro = null;
    });
    try {
      final resultado = await cliente.functions
          .httpsCallable(combo ? 'criarReservaCombo' : 'criarReserva')
          .call<Map<String, dynamic>>({
            'data': data,
            'hora': hora,
            if (!combo) 'tipo': tipo,
            if (!combo && maquinaId != null) 'maquinaId': maquinaId,
            if (combo && maquinaId != null && tipo == 'lavadora')
              'lavadoraId': maquinaId,
            if (combo && secadoraComboId != null) 'secadoraId': secadoraComboId,
            'chaveIdempotencia': ultimaChave,
          });
      if (!mounted) return;
      final nome = combo ? 'Lavar + Secar' : resultado.data['maquinaNome'];
      notificar('Reserva confirmada: $nome.');
      setState(() => mudou());
    } catch (e) {
      if (mounted) setState(() => erro = _mensagem(e));
      // Uma resposta de domínio encerra a intenção; falhas de transporte podem ser reenviadas com a mesma chave.
      if (e is FirebaseFunctionsException &&
          e.details is Map &&
          (e.details as Map)['codigo'] != null) {
        intencao = null;
        ultimaChave = null;
      }
    } finally {
      if (mounted) {
        setState(() => enviando = false);
        await atualizar();
      }
    }
  }

  int? get agoraMs => agoraOficialMs == null
      ? null
      : agoraOficialMs! + tempoDecorrido.elapsedMilliseconds;

  Future<void> acao(
    String nome,
    Map<String, dynamic> dados,
    String sucesso,
  ) async {
    final assinatura =
        '$nome|${dados.entries.map((e) => '${e.key}=${e.value}').join('|')}';
    final chave = chavesAcoes.putIfAbsent(assinatura, () => const Uuid().v4());
    setState(() {
      enviando = true;
      erro = null;
    });
    try {
      await cliente.functions.httpsCallable(nome).call<Map<String, dynamic>>({
        ...dados,
        'chaveIdempotencia': chave,
      });
      chavesAcoes.remove(assinatura);
      if (mounted) notificar(sucesso);
    } catch (e) {
      if (e is FirebaseFunctionsException &&
          e.details is Map &&
          (e.details as Map)['codigo'] != null) {
        chavesAcoes.remove(assinatura);
      }
      if (mounted) setState(() => erro = _mensagem(e));
    } finally {
      if (mounted) {
        setState(() => enviando = false);
        await atualizar();
      }
    }
  }

  void notificar(String mensagem) {
    final concluir = widget.concluirTablet;
    if (concluir != null) {
      concluir(mensagem);
    } else {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(mensagem)));
    }
  }

  void abrir(Widget tela) {
    Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => tela));
  }

  Future<int?> escolherDuracao(String tipo) => showDialog<int>(
    context: context,
    useRootNavigator: false,
    builder: (context) => _DialogoPrograma(tipo: tipo),
  );

  Future<void> iniciar(
    String tipo, {
    String? reservaId,
    String? maquinaId,
  }) async {
    final duracao = await escolherDuracao(tipo);
    if (duracao == null || !mounted) return;
    await acao(reservaId == null ? 'usarAgora' : 'confirmarUso', {
      if (reservaId != null) 'reservaId': reservaId else 'tipo': tipo,
      if (reservaId == null && maquinaId != null) 'maquinaId': maquinaId,
      'duracaoMin': duracao,
    }, 'Uso iniciado.');
  }

  Future<void> corrigirTempo(String id) async {
    final valor = await showDialog<int>(
      context: context,
      useRootNavigator: false,
      builder: (context) => const _DialogoTempo(),
    );
    if (valor != null && mounted) {
      await acao('ajustarCronometro', {
        'reservaId': id,
        'restanteMin': valor,
      }, 'Cronômetro ajustado.');
    }
  }

  Future<void> cancelar(String id, bool temCombo) async {
    bool cancelarCombo = false;
    final escolha = await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      builder: (context) => StatefulBuilder(
        builder: (context, atualizarDialogo) => AlertDialog(
          title: const Text('Cancelar reserva?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('O horário ficará disponível para outros moradores.'),
              if (temCombo)
                CheckboxListTile(
                  value: cancelarCombo,
                  onChanged: (v) =>
                      atualizarDialogo(() => cancelarCombo = v ?? false),
                  title: const Text('Cancelar também a outra reserva do combo'),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Voltar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Cancelar reserva'),
            ),
          ],
        ),
      ),
    );
    if (escolha == true && mounted) {
      await acao('cancelarReserva', {
        'reservaId': id,
        'cancelarCombo': cancelarCombo,
      }, 'Reserva cancelada.');
    }
  }

  Future<void> trocar(
    String id,
    Map<String, dynamic> reserva,
    List<MaquinaLocal> maquinas,
  ) async {
    var dia =
        DateTime.tryParse('${reserva['data']}') ??
        DateTime.parse(sessao!['dataHoje'] as String);
    final hoje = DateTime.parse(sessao!['dataHoje'] as String);
    final limite = DateTime.parse(sessao!['dataLimite'] as String);
    if (dia.isBefore(hoje) || dia.isAfter(limite)) dia = hoje;
    int h = (reserva['hora'] as num?)?.toInt() ?? 0;
    String maquina = maquinas.any((m) => m.id == reserva['maquinaId'])
        ? reserva['maquinaId'] as String
        : '';
    final aceitou = await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      builder: (context) => StatefulBuilder(
        builder: (context, atualizarDialogo) => AlertDialog(
          title: const Text('Trocar máquina ou horário'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                OutlinedButton.icon(
                  icon: const Icon(Icons.calendar_today),
                  label: Text(DateFormat('dd/MM/yyyy').format(dia)),
                  onPressed: () async {
                    final d = await showDatePicker(
                      context: context,
                      useRootNavigator: false,
                      initialDate: dia,
                      firstDate: hoje,
                      lastDate: limite,
                      locale: const Locale('pt', 'BR'),
                    );
                    if (d != null) atualizarDialogo(() => dia = d);
                  },
                ),
                DropdownButtonFormField<int>(
                  initialValue: h,
                  decoration: const InputDecoration(labelText: 'Horário'),
                  items: [
                    for (var i = 0; i < 24; i++)
                      DropdownMenuItem(
                        value: i,
                        child: Text('${i.toString().padLeft(2, '0')}:00'),
                      ),
                  ],
                  onChanged: (v) => atualizarDialogo(() => h = v ?? h),
                ),
                DropdownButtonFormField<String>(
                  initialValue: maquina,
                  decoration: const InputDecoration(labelText: 'Máquina'),
                  items: [
                    const DropdownMenuItem(
                      value: '',
                      child: Text('Qualquer máquina livre'),
                    ),
                    for (final m in maquinas)
                      DropdownMenuItem(value: m.id, child: Text(m.nome)),
                  ],
                  onChanged: (v) => atualizarDialogo(() => maquina = v ?? ''),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Voltar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Confirmar troca'),
            ),
          ],
        ),
      ),
    );
    if (aceitou == true && mounted) {
      await acao('trocarReserva', {
        'reservaId': id,
        'data': DateFormat('yyyy-MM-dd').format(dia),
        'hora': h,
        if (maquina.isNotEmpty) 'maquinaId': maquina,
      }, 'Reserva alterada.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = sessao;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Lavanderon · Vision'),
        actions: [
          TextButton.icon(
            onPressed:
                widget.sair ??
                () async {
                  if (alterandoPush) return;
                  setState(() => alterandoPush = true);
                  try {
                    await sincronizacaoPush;
                    if (sessao?['papel'] == 'morador' &&
                        push?.disponivel == true) {
                      await push!.desativar();
                    }
                    await cliente.auth.signOut();
                  } catch (_) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Não foi possível desvincular as notificações. Verifique a conexão e tente sair novamente.',
                          ),
                        ),
                      );
                    }
                  } finally {
                    if (mounted) setState(() => alterandoPush = false);
                  }
                },
            icon: const Icon(Icons.logout),
            label: const Text('Sair'),
          ),
        ],
      ),
      body: carregando
          ? const Center(child: CircularProgressIndicator())
          : s == null
          ? corpoSemSessao()
          : StreamBuilder<List<MaquinaLocal>>(
              stream: maquinasStream,
              builder: (context, maquinasSnap) {
                if (maquinasSnap.hasError) {
                  return Center(child: Text(_mensagem(maquinasSnap.error!)));
                }
                if (!maquinasSnap.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final maquinas = maquinasSnap.data!
                    .where((m) => m.tipo == tipo)
                    .toList();
                final diaSelecionado = data!;
                final proximoDia = DateFormat('yyyy-MM-dd').format(
                  DateTime.parse(diaSelecionado).add(const Duration(days: 1)),
                );
                if (agendaDia != diaSelecionado) {
                  agendaDia = diaSelecionado;
                  agendaStream = cliente.firestore
                      .collection('condominios/vision/agendas')
                      .where(
                        FieldPath.documentId,
                        whereIn: [diaSelecionado, proximoDia],
                      )
                      .snapshots();
                }
                return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                  key: ValueKey(diaSelecionado),
                  stream: agendaStream,
                  builder: (context, agendaSnap) {
                    if (agendaSnap.hasError) {
                      return Center(child: Text(_mensagem(agendaSnap.error!)));
                    }
                    if (!agendaSnap.hasData) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    final documentos = {
                      for (final doc in agendaSnap.data!.docs)
                        doc.id: doc.data(),
                    };
                    final slots =
                        (documentos[diaSelecionado]?['slots'] as Map?) ?? {};
                    final proximosSlots =
                        (documentos[proximoDia]?['slots'] as Map?) ?? {};
                    bool comboDisponivel(int h) {
                      final diaSecagem = h == 23 ? proximoDia : data!;
                      final horaSecagem = (h + 1) % 24;
                      if (diaSecagem.compareTo(s['dataLimite'] as String) > 0 ||
                          (diaSecagem == s['dataLimite'] &&
                              horaSecagem > (s['horaLimite'] as num).toInt())) {
                        return false;
                      }
                      final secadoras = maquinasSnap.data!.where(
                        (m) =>
                            m.tipo == 'secadora' &&
                            m.status == 'disponivel' &&
                            (secadoraComboId == null ||
                                m.id == secadoraComboId),
                      );
                      final mapa = h == 23 ? proximosSlots : slots;
                      final proximaHora = (h + 1) % 24;
                      return secadoras.any(
                        (m) =>
                            mapa['${m.id}_${proximaHora.toString().padLeft(2, '0')}00'] ==
                            null,
                      );
                    }

                    bool ocupada(MaquinaLocal m, int h) =>
                        slots['${m.id}_${h.toString().padLeft(2, '0')}00'] !=
                        null;
                    final selecionadaValida =
                        hora != null &&
                        futuro(hora!) &&
                        (!combo || comboDisponivel(hora!)) &&
                        maquinas.any(
                          (m) =>
                              (maquinaId == null || m.id == maquinaId) &&
                              m.status == 'disponivel' &&
                              !ocupada(m, hora!),
                        );
                    final admin =
                        s['papel'] == 'admin' || s['papel'] == 'sindico';
                    final ativa = s['aptoAtivo'] != false;
                    return StreamBuilder<QuerySnapshot<RegistroLocal>>(
                      stream: fechamentosStream,
                      builder: (context, fechamentos) {
                        final periodos =
                            fechamentos.data?.docs
                                .map((doc) => doc.data())
                                .toList() ??
                            [];
                        RegistroLocal? fechamentoEm(int inicio, int fim) =>
                            periodos
                                .where(
                                  (p) =>
                                      p['inicioMs'] is num &&
                                      (p['inicioMs'] as num) < fim &&
                                      (p['fimMs'] is! num ||
                                          (p['fimMs'] as num) > inicio),
                                )
                                .firstOrNull;
                        final agora =
                            agoraMs ?? DateTime.now().millisecondsSinceEpoch;
                        final fechamentoAtual = fechamentoEm(agora, agora + 1);
                        bool horarioAberto(String dia, int h) {
                          final inicio = DateTime.parse(
                            '${dia}T00:00:00-03:00',
                          ).add(Duration(hours: h)).millisecondsSinceEpoch;
                          return fechamentoEm(inicio, inicio + 3600000) == null;
                        }

                        bool reservaAberta(int h) =>
                            horarioAberto(diaSelecionado, h) &&
                            (!combo ||
                                horarioAberto(
                                  h == 23 ? proximoDia : diaSelecionado,
                                  (h + 1) % 24,
                                ));
                        return Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(
                              maxWidth: Medidas.larguraMaxConteudo,
                            ),
                            child: ListView(
                              padding: const EdgeInsets.all(24),
                              children: [
                                Text(
                                  'Olá, ${s['nome']}',
                                  style: Theme.of(
                                    context,
                                  ).textTheme.headlineSmall,
                                ),
                                Text(
                                  admin
                                      ? 'Administração · Condomínio Vision'
                                      : 'Apartamento ${s['aptoId']} · Condomínio Vision',
                                ),
                                const SizedBox(height: 12),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    if (admin) ...[
                                      FilledButton.tonalIcon(
                                        onPressed: () => abrir(
                                          OperacaoLocal(cliente: cliente),
                                        ),
                                        icon: const Icon(Icons.build_outlined),
                                        label: const Text('Operação'),
                                      ),
                                      OutlinedButton.icon(
                                        onPressed: () => abrir(
                                          GerenciarTabletsLocal(
                                            cliente: cliente,
                                          ),
                                        ),
                                        icon: const Icon(Icons.tablet),
                                        label: const Text('Gerenciar tablets'),
                                      ),
                                    ] else
                                      OutlinedButton.icon(
                                        onPressed: () => abrir(
                                          RelatosLocal(
                                            cliente: cliente,
                                            ativo: ativa,
                                            concluirTablet:
                                                widget.concluirTablet,
                                          ),
                                        ),
                                        icon: const Icon(Icons.flag_outlined),
                                        label: const Text(
                                          'Relatos e roupas retiradas',
                                        ),
                                      ),
                                    OutlinedButton.icon(
                                      onPressed: () => abrir(
                                        ConteudoLocal(
                                          cliente: cliente,
                                          sessao: s,
                                          modoTablet: widget.sair != null,
                                        ),
                                      ),
                                      icon: const Icon(Icons.article_outlined),
                                      label: Text(
                                        admin
                                            ? 'Comunicados e conteúdo'
                                            : 'Avisos e conteúdo',
                                      ),
                                    ),
                                  ],
                                ),
                                if (fechamentoAtual != null)
                                  Card(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.errorContainer,
                                    child: ListTile(
                                      leading: const Icon(Icons.lock_outline),
                                      title: const Text('Lavanderia fechada'),
                                      subtitle: Text(
                                        '${fechamentoAtual['motivo']}',
                                      ),
                                    ),
                                  ),
                                if (!ativa && !admin)
                                  const Padding(
                                    padding: EdgeInsets.only(top: 12),
                                    child: Text(
                                      'Apartamento suspenso: a consulta continua disponível, mas novas reservas estão bloqueadas.',
                                      style: TextStyle(color: Cores.problema),
                                    ),
                                  ),
                                const SizedBox(height: 24),
                                Text(
                                  'Agenda compartilhada',
                                  style: Theme.of(context).textTheme.titleLarge,
                                ),
                                const SizedBox(height: 12),
                                Wrap(
                                  spacing: 12,
                                  runSpacing: 12,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    for (final item in ['Hoje', 'Amanhã'])
                                      OutlinedButton(
                                        onPressed: enviando
                                            ? null
                                            : () {
                                                final dia =
                                                    DateTime.parse(
                                                      s['dataHoje'] as String,
                                                    ).add(
                                                      Duration(
                                                        days: item == 'Hoje'
                                                            ? 0
                                                            : 1,
                                                      ),
                                                    );
                                                final escolhida = DateFormat(
                                                  'yyyy-MM-dd',
                                                ).format(dia);
                                                if (escolhida.compareTo(
                                                      s['dataLimite'] as String,
                                                    ) <=
                                                    0) {
                                                  setState(() {
                                                    data = escolhida;
                                                    mudou();
                                                  });
                                                }
                                              },
                                        child: Text(item),
                                      ),
                                    OutlinedButton.icon(
                                      onPressed: enviando
                                          ? null
                                          : selecionarData,
                                      icon: const Icon(Icons.calendar_today),
                                      label: Text(
                                        DateFormat(
                                          'dd/MM/yyyy',
                                        ).format(DateTime.parse(data!)),
                                      ),
                                    ),
                                    SegmentedButton<String>(
                                      segments: const [
                                        ButtonSegment(
                                          value: 'lavadora',
                                          label: Text('Lavadoras'),
                                        ),
                                        ButtonSegment(
                                          value: 'secadora',
                                          label: Text('Secadoras'),
                                        ),
                                      ],
                                      selected: {tipo},
                                      onSelectionChanged: enviando || combo
                                          ? null
                                          : (v) => setState(() {
                                              tipo = v.first;
                                              maquinaId = null;
                                              mudou();
                                            }),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 16),
                                if (maquinas.isEmpty)
                                  const Text(
                                    'Nenhuma máquina disponível para este tipo.',
                                  )
                                else ...[
                                  Text(
                                    'Disponibilidade por máquina',
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleMedium,
                                  ),
                                  const SizedBox(height: 8),
                                  for (final m in maquinas)
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 8),
                                      child: Card(
                                        child: Padding(
                                          padding: const EdgeInsets.all(14),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                '${m.nome} · ${situacaoMaquina(m.status, m.situacao)}',
                                                style: Theme.of(
                                                  context,
                                                ).textTheme.titleMedium,
                                              ),
                                              if (m.situacao == 'em_uso' &&
                                                  m.terminoCiclo != null &&
                                                  agoraMs != null)
                                                Text(
                                                  _tempoMaquina(
                                                    m
                                                            .terminoCiclo!
                                                            .millisecondsSinceEpoch -
                                                        agoraMs!,
                                                  ),
                                                ),
                                              if (!admin &&
                                                  ativa &&
                                                  fechamentoAtual == null &&
                                                  m.status == 'disponivel' &&
                                                  m.situacao == 'livre' &&
                                                  (data != s['dataHoje'] ||
                                                      !ocupada(
                                                        m,
                                                        (s['horaAtual'] as num)
                                                            .toInt(),
                                                      )))
                                                TextButton(
                                                  onPressed: enviando
                                                      ? null
                                                      : () => iniciar(
                                                          m.tipo,
                                                          maquinaId: m.id,
                                                        ),
                                                  child: const Text(
                                                    'Usar agora',
                                                  ),
                                                ),
                                              const SizedBox(height: 6),
                                              Wrap(
                                                spacing: 6,
                                                runSpacing: 4,
                                                children: [
                                                  for (var h = 0; h < 24; h++)
                                                    if (ocupada(m, h))
                                                      Chip(
                                                        label: Text(
                                                          '${h.toString().padLeft(2, '0')}:00 ocupado · apto ${((slots['${m.id}_${h.toString().padLeft(2, '0')}00'] as Map?)?['aptoId'] ?? '')}',
                                                        ),
                                                      ),
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  if (!admin && ativa) ...[
                                    const SizedBox(height: 20),
                                    Text(
                                      'Fazer reserva',
                                      style: Theme.of(
                                        context,
                                      ).textTheme.titleLarge,
                                    ),
                                    const SizedBox(height: 12),
                                    SwitchListTile(
                                      contentPadding: EdgeInsets.zero,
                                      title: const Text('Lavar + Secar'),
                                      subtitle: const Text(
                                        'Reserva uma lavadora e uma secadora no horário seguinte.',
                                      ),
                                      value: combo,
                                      onChanged: enviando
                                          ? null
                                          : (v) => setState(() {
                                              combo = v;
                                              if (v) {
                                                tipo = 'lavadora';
                                                maquinaId = null;
                                              }
                                              mudou();
                                            }),
                                    ),
                                    DropdownButtonFormField<String>(
                                      key: ValueKey('maquina-$tipo-$combo'),
                                      initialValue: maquinaId ?? '',
                                      decoration: const InputDecoration(
                                        labelText: 'Máquina',
                                      ),
                                      items: [
                                        const DropdownMenuItem(
                                          value: '',
                                          child: Text('Qualquer máquina livre'),
                                        ),
                                        for (final m in maquinas)
                                          DropdownMenuItem(
                                            value: m.id,
                                            child: Text(m.nome),
                                          ),
                                      ],
                                      onChanged: enviando
                                          ? null
                                          : (v) => setState(() {
                                              maquinaId = v == '' ? null : v;
                                              mudou();
                                            }),
                                    ),
                                    if (combo) ...[
                                      const SizedBox(height: 12),
                                      DropdownButtonFormField<String>(
                                        initialValue: secadoraComboId ?? '',
                                        decoration: const InputDecoration(
                                          labelText: 'Secadora',
                                        ),
                                        items: [
                                          const DropdownMenuItem(
                                            value: '',
                                            child: Text(
                                              'Qualquer secadora livre',
                                            ),
                                          ),
                                          for (final m
                                              in maquinasSnap.data!.where(
                                                (m) => m.tipo == 'secadora',
                                              ))
                                            DropdownMenuItem(
                                              value: m.id,
                                              child: Text(m.nome),
                                            ),
                                        ],
                                        onChanged: enviando
                                            ? null
                                            : (v) => setState(() {
                                                secadoraComboId = v == ''
                                                    ? null
                                                    : v;
                                                mudou();
                                              }),
                                      ),
                                    ],
                                    const SizedBox(height: 12),
                                    const Text('Escolha um horário disponível'),
                                    const SizedBox(height: 6),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 8,
                                      children: [
                                        for (var h = 0; h < 24; h++)
                                          if (futuro(h))
                                            ChoiceChip(
                                              label: Text(
                                                '${h.toString().padLeft(2, '0')}:00',
                                              ),
                                              selected:
                                                  hora == h &&
                                                  selecionadaValida &&
                                                  reservaAberta(h),
                                              onSelected:
                                                  !enviando &&
                                                      futuro(h) &&
                                                      reservaAberta(h) &&
                                                      (!combo ||
                                                          comboDisponivel(h)) &&
                                                      maquinas.any(
                                                        (m) =>
                                                            (maquinaId ==
                                                                    null ||
                                                                m.id ==
                                                                    maquinaId) &&
                                                            m.status ==
                                                                'disponivel' &&
                                                            !ocupada(m, h),
                                                      )
                                                  ? (_) => setState(() {
                                                      hora = h;
                                                      intencao = null;
                                                      ultimaChave = null;
                                                    })
                                                  : null,
                                            ),
                                      ],
                                    ),
                                    const SizedBox(height: 16),
                                    if (combo && hora != null)
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          bottom: 8,
                                        ),
                                        child: Text(
                                          'Lavagem: $data às ${hora!.toString().padLeft(2, '0')}:00 · Secagem: ${hora == 23 ? proximoDia : data} às ${((hora! + 1) % 24).toString().padLeft(2, '0')}:00',
                                        ),
                                      ),
                                    FilledButton(
                                      onPressed:
                                          !selecionadaValida ||
                                              enviando ||
                                              !reservaAberta(hora!)
                                          ? null
                                          : reservar,
                                      child: Text(
                                        enviando
                                            ? 'Reservando…'
                                            : 'Confirmar reserva',
                                      ),
                                    ),
                                  ],
                                ],
                                if (erro != null)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 12),
                                    child: Text(
                                      erro!,
                                      style: const TextStyle(
                                        color: Cores.problema,
                                      ),
                                    ),
                                  ),
                                if (s['papel'] == 'morador' &&
                                    widget.sair == null &&
                                    push?.disponivel == true)
                                  ListenableBuilder(
                                    listenable: push!,
                                    builder: (context, _) => SwitchListTile(
                                      title: const Text(
                                        'Notificações neste aparelho',
                                      ),
                                      value: push!.ativo,
                                      onChanged:
                                          alterandoPush || sincronizandoPush
                                          ? null
                                          : (ativar) async {
                                              setState(
                                                () => alterandoPush = true,
                                              );
                                              try {
                                                if (ativar) {
                                                  await push!.ativar();
                                                } else {
                                                  await push!.desativar();
                                                }
                                              } catch (_) {
                                                if (context.mounted) {
                                                  ScaffoldMessenger.of(
                                                    context,
                                                  ).showSnackBar(
                                                    const SnackBar(
                                                      content: Text(
                                                        'Não foi possível alterar as notificações.',
                                                      ),
                                                    ),
                                                  );
                                                }
                                              } finally {
                                                if (mounted) {
                                                  setState(
                                                    () => alterandoPush = false,
                                                  );
                                                }
                                              }
                                            },
                                    ),
                                  ),
                                if (!admin && s['aptoId'] != null) ...[
                                  const SizedBox(height: 28),
                                  Text(
                                    'Reservas do apartamento',
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleLarge,
                                  ),
                                  const SizedBox(height: 12),
                                  _MinhasReservas(
                                    ativa: ativa,
                                    enviando: enviando,
                                    agoraMs: agoraMs,
                                    maquinas: maquinasSnap.data!,
                                    iniciar: iniciar,
                                    cancelar: cancelar,
                                    trocar: trocar,
                                    acao: acao,
                                    corrigirTempo: corrigirTempo,
                                    problema: (reservaId, reserva) =>
                                        relatarMaquinaOcupadaLocal(
                                          context,
                                          cliente,
                                          reservaId,
                                          reserva,
                                          maquinasSnap.data!,
                                          concluirTablet: widget.concluirTablet,
                                        ),
                                    stream: reservasStream ??= cliente.firestore
                                        .collection(
                                          'condominios/vision/reservas',
                                        )
                                        .where('aptoId', isEqualTo: s['aptoId'])
                                        .snapshots(),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        );
                      },
                    );
                  },
                );
              },
            ),
    );
  }
}

class _MinhasReservas extends StatelessWidget {
  const _MinhasReservas({
    required this.stream,
    required this.ativa,
    required this.enviando,
    required this.agoraMs,
    required this.maquinas,
    required this.iniciar,
    required this.cancelar,
    required this.trocar,
    required this.acao,
    required this.corrigirTempo,
    required this.problema,
  });
  final Stream<QuerySnapshot<Map<String, dynamic>>> stream;
  final bool ativa, enviando;
  final int? agoraMs;
  final List<MaquinaLocal> maquinas;
  final Future<void> Function(
    String tipo, {
    String? reservaId,
    String? maquinaId,
  })
  iniciar;
  final Future<void> Function(String, bool) cancelar;
  final Future<void> Function(String) corrigirTempo;
  final Future<void> Function(String, RegistroLocal) problema;
  final Future<void> Function(String, Map<String, dynamic>, List<MaquinaLocal>)
  trocar;
  final Future<void> Function(String, Map<String, dynamic>, String) acao;

  @override
  Widget build(
    BuildContext context,
  ) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
    stream: stream,
    builder: (context, snap) {
      if (snap.hasError) return Text(_mensagem(snap.error!));
      if (!snap.hasData) {
        return const Center(child: CircularProgressIndicator());
      }
      final docs = snap.data!.docs.toList()
        ..sort(
          (a, b) => '${b.data()['data']}'.compareTo('${a.data()['data']}'),
        );
      if (docs.isEmpty) return const Text('Nenhuma reserva encontrada.');
      return Column(
        children: [
          for (final doc in docs)
            Builder(
              builder: (context) {
                final r = doc.data();
                final h = r['hora'];
                final status = r['status'];
                final fim = r['terminoCiclo'];
                final maquina = maquinas
                    .where((m) => m.id == r['maquinaId'])
                    .firstOrNull;
                final aguardando =
                    maquina?.situacao == 'aguardando_retirada' &&
                    maquina?.reservaId == doc.id;
                final restante = fim is Timestamp && agoraMs != null
                    ? fim.millisecondsSinceEpoch - agoraMs!
                    : null;
                final segundos = restante == null
                    ? null
                    : (restante > 0 ? (restante / 1000).ceil() : 0);
                final estado =
                    aguardando || (status == 'em_uso' && segundos == 0)
                    ? 'Roupa pronta · aguardando retirada'
                    : switch (status) {
                        'agendada' => 'Agendada',
                        'em_uso' => 'Em uso',
                        'concluida' => 'Concluída',
                        'cancelada' => 'Cancelada',
                        'nao_compareceu' => 'Não compareceu',
                        'precisa_acao' => 'Precisa de ação',
                        'interrompida' => 'Interrompida',
                        _ => '$status',
                      };
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${r['maquinaNome'] ?? r['tipo']} · $estado',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          Text(
                            '${r['data'] ?? ''}${h is num ? ' · ${h.toInt().toString().padLeft(2, '0')}:00' : ''}${r['comboId'] != null ? ' · Lavar + Secar' : ''}',
                          ),
                          if (status == 'em_uso' &&
                              segundos != null &&
                              segundos > 0)
                            Text(
                              'Tempo restante: ${(segundos ~/ 60).toString().padLeft(2, '0')}:${(segundos % 60).toString().padLeft(2, '0')}',
                            ),
                          if (ativa)
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              children: [
                                if (status == 'agendada') ...[
                                  FilledButton.tonal(
                                    onPressed: enviando
                                        ? null
                                        : () => iniciar(
                                            '${r['tipo']}',
                                            reservaId: doc.id,
                                          ),
                                    child: const Text(
                                      'Confirmar uso / Começar agora',
                                    ),
                                  ),
                                ],
                                if (status == 'agendada' ||
                                    status == 'precisa_acao') ...[
                                  OutlinedButton(
                                    onPressed: enviando
                                        ? null
                                        : () => trocar(
                                            doc.id,
                                            r,
                                            maquinas
                                                .where(
                                                  (m) => m.tipo == r['tipo'],
                                                )
                                                .toList(),
                                          ),
                                    child: const Text(
                                      'Trocar máquina ou horário',
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: enviando
                                        ? null
                                        : () => cancelar(
                                            doc.id,
                                            r['comboId'] != null,
                                          ),
                                    child: const Text('Cancelar'),
                                  ),
                                ],
                                if (status == 'agendada')
                                  TextButton(
                                    onPressed: enviando
                                        ? null
                                        : () => problema(doc.id, r),
                                    child: const Text('A máquina está ocupada'),
                                  ),
                                if (status == 'em_uso') ...[
                                  OutlinedButton(
                                    onPressed: enviando
                                        ? null
                                        : () => acao('ajustarCronometro', {
                                            'reservaId': doc.id,
                                            'deltaMin': -5,
                                          }, 'Cronômetro ajustado.'),
                                    child: const Text('−5 min'),
                                  ),
                                  OutlinedButton(
                                    onPressed: enviando
                                        ? null
                                        : () => acao('ajustarCronometro', {
                                            'reservaId': doc.id,
                                            'deltaMin': 5,
                                          }, 'Cronômetro ajustado.'),
                                    child: const Text('+5 min'),
                                  ),
                                  OutlinedButton(
                                    onPressed: enviando
                                        ? null
                                        : () => corrigirTempo(doc.id),
                                    child: const Text('Corrigir tempo'),
                                  ),
                                ],
                                if (status == 'em_uso' || aguardando)
                                  FilledButton.tonal(
                                    onPressed: enviando
                                        ? null
                                        : () => acao('finalizarUso', {
                                            'reservaId': doc.id,
                                          }, 'Retirada confirmada.'),
                                    child: const Text('Já retirei'),
                                  ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
        ],
      );
    },
  );
}

class _DialogoTempo extends StatefulWidget {
  const _DialogoTempo();
  @override
  State<_DialogoTempo> createState() => _DialogoTempoState();
}

class _DialogoTempoState extends State<_DialogoTempo> {
  final controle = TextEditingController();
  String? erro;
  @override
  void dispose() {
    controle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Corrigir tempo restante'),
    content: TextField(
      controller: controle,
      keyboardType: TextInputType.number,
      decoration: InputDecoration(
        labelText: 'Minutos restantes',
        errorText: erro,
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Voltar'),
      ),
      FilledButton(
        onPressed: () {
          final n = int.tryParse(controle.text);
          if (n != null && n >= 1 && n <= 120) {
            Navigator.pop(context, n);
          } else {
            setState(() => erro = 'Informe entre 1 e 120 minutos.');
          }
        },
        child: const Text('Salvar'),
      ),
    ],
  );
}

String _tempoMaquina(int ms) {
  if (ms <= 0) return 'Roupa pronta · aguardando retirada';
  final segundos = (ms / 1000).ceil();
  return 'Tempo restante: ${(segundos ~/ 60).toString().padLeft(2, '0')}:${(segundos % 60).toString().padLeft(2, '0')}';
}

class _DialogoPrograma extends StatefulWidget {
  const _DialogoPrograma({required this.tipo});
  final String tipo;
  @override
  State<_DialogoPrograma> createState() => _DialogoProgramaState();
}

class _DialogoProgramaState extends State<_DialogoPrograma> {
  late final Map<String, int> programas = widget.tipo == 'secadora'
      ? {'Delicada': 40, 'Normal': 60, 'Pesada': 80}
      : {'Rápido': 30, 'Normal': 45, 'Pesado': 70};
  late final controle = TextEditingController(text: '${programas['Normal']}');
  String? erro;
  @override
  void dispose() {
    controle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Escolha o programa'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Selecione um programa ou informe o tempo da máquina.'),
          Wrap(
            spacing: 8,
            children: [
              for (final p in programas.entries)
                ActionChip(
                  label: Text('${p.key} · ${p.value} min'),
                  onPressed: () => controle.text = '${p.value}',
                ),
            ],
          ),
          TextField(
            controller: controle,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: 'Duração em minutos',
              errorText: erro,
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Voltar'),
      ),
      FilledButton(
        onPressed: () {
          final n = int.tryParse(controle.text);
          if (n != null && n >= 1 && n <= 240) {
            Navigator.pop(context, n);
          } else {
            setState(() => erro = 'Informe entre 1 e 240 minutos.');
          }
        },
        child: const Text('Começar'),
      ),
    ],
  );
}
