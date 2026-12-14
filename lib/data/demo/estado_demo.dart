import 'dart:async';

import 'package:collection/collection.dart';

import '../../core/formatos.dart';
import '../../domain/app_erro.dart';
import '../../domain/models/models.dart';
import 'relogio_demo.dart';
import 'versao_regras.dart';

/// Roupa pronta numa máquina, esperando o dono (ou outro morador) retirar.
class Aguardando {
  const Aguardando({
    required this.reservaId,
    required this.aptoId,
    required this.desde,
  });
  final String reservaId;
  final String aptoId;

  /// Momento em que o ciclo terminou.
  final DateTime desde;
}

/// Cópia do estado num instante (veja [EstadoDemo.guardar]). Os modelos são
/// imutáveis, então basta copiar as listas e os mapas.
class EstadoGuardado {
  EstadoGuardado._(EstadoDemo e)
      : _maquinas = Map.of(e.maquinas),
        _reservas = Map.of(e.reservas),
        _ocorrencias = List.of(e.ocorrencias),
        _roupas = List.of(e.roupas),
        _noticias = List.of(e.noticias),
        _tutoriais = e.tutoriais,
        _sugestoes = List.of(e.sugestoes),
        _avisos = List.of(e.avisos),
        _apartamentos = List.of(e.apartamentos),
        _moradores = List.of(e.moradores),
        _fechamentos = List.of(e.fechamentos),
        _config = e.config,
        _nome = e.nome,
        _nomeCurto = e.nomeCurto,
        _fusoMinutos = e.fusoMinutos,
        _travas = e.travas,
        _recursos = Map.of(e.recursos),
        _personalizadas = Set.of(e.personalizadas),
        _inicializado = e.inicializado,
        _exemplo = e.exemplo,
        _aguardando = Map.of(e.aguardando),
        _ocupadaAte = Map.of(e.ocupadaAte),
        _flags = Set.of(e.flags),
        _votos = {for (final v in e.votos.entries) v.key: Set.of(v.value)},
        _pedidos = List.of(e.pedidos),
        _ultimoTick = e.ultimoTick,
        _contadorIds = e.contadorIds,
        _regras = e.regras;

  final Map<String, Maquina> _maquinas;
  final Map<String, Reserva> _reservas;
  final List<Ocorrencia> _ocorrencias;
  final List<RoupaRetirada> _roupas;
  final List<Noticia> _noticias;
  final List<Tutorial> _tutoriais;
  final List<Sugestao> _sugestoes;
  final List<Aviso> _avisos;
  final List<Apartamento> _apartamentos;
  final List<Morador> _moradores;
  final List<Fechamento> _fechamentos;
  final ConfigRegras _config;
  final String _nome, _nomeCurto;
  final int _fusoMinutos;
  final TravasRegras _travas;
  final Map<String, bool> _recursos;
  final Set<String> _personalizadas;
  final bool _inicializado;
  final String? _exemplo;
  final Map<String, Aguardando> _aguardando;
  final Map<String, DateTime> _ocupadaAte;
  final Set<String> _flags;
  final Map<String, Set<String>> _votos;
  final List<PedidoAcesso> _pedidos;
  final DateTime _ultimoTick;
  final int _contadorIds;
  final int _regras;
}

/// Todo o estado mutável da demo (o "banco de dados" em memória) mais
/// consultas reutilizadas pelas regras. Não contém regra de negócio de ação.
class EstadoDemo {
  EstadoDemo(this.relogio);

  final RelogioDemo relogio;

  /// Durante a rotina por minuto, o "agora" é fixado no minuto processado.
  DateTime? agoraForcado;
  DateTime get agora => agoraForcado ?? relogio.agora();

  // Dados ---------------------------------------------------------------
  final Map<String, Maquina> maquinas = {};
  final Map<String, Reserva> reservas = {};
  final List<Ocorrencia> ocorrencias = [];
  final List<RoupaRetirada> roupas = [];
  final List<Noticia> noticias = [];
  List<Tutorial> tutoriais = [];
  final List<Sugestao> sugestoes = [];
  final List<Aviso> avisos = [];
  final List<Apartamento> apartamentos = [];
  final List<Morador> moradores = [];
  final List<Fechamento> fechamentos = [];
  ConfigRegras config = const ConfigRegras();

  // Cadastro do condomínio (vem da definição; a demo usa o Vision).
  String nome = 'Condomínio Vision';
  String nomeCurto = 'Vision';
  int fusoMinutos = -180;
  TravasRegras travas = const TravasRegras();
  Map<String, bool> recursos = Map.of(Recursos.padrao);

  /// Regras (chaves de `camposRegras`) que o síndico mudou.
  final Set<String> personalizadas = {};

  /// `false` enquanto a fila da nuvem não recebeu a ação `inicializar`.
  bool inicializado = true;

  /// Condomínio de demonstração ("vision"), criado com dados fictícios.
  String? exemplo;

  /// Roupa pronta por máquina (máquina -> quem deve retirar).
  final Map<String, Aguardando> aguardando = {};

  /// "Ocupada (uso não registrado)" até o instante indicado.
  final Map<String, DateTime> ocupadaAte = {};

  /// Marcas de notificações já enviadas ("lembrete:r12"), evitam duplicar.
  final Set<String> flags = {};
  final Map<String, Set<String>> votos = {};
  final Map<String, List<DateTime>> tentativasLogin = {};
  final Map<String, DateTime> bloqueioLogin = {};
  final List<PedidoAcesso> pedidos = [];

  /// Versão das regras em vigor neste condomínio. A fila de um condomínio
  /// antigo começa na [regrasSemVersao] e sobe quando chega a primeira ação
  /// gravada por um app mais novo (veja `aplicarAcao`).
  int regras = versaoRegras;

  /// Regras do app que gravou a ação de agora (`null` fora da nuvem).
  int? regrasDaAcao;

  /// O condomínio já está nas regras [n]? Para o que o motor faz sozinho e
  /// para como uma ação aceita muda o estado.
  bool vale(int n) => regras >= n;

  /// A ação de agora também veio de um app que conhece as regras [n]? Para o
  /// que passou a ser recusado: um aparelho que ainda não recarregou a página
  /// mostrou "pronto" para a pessoa, e os outros têm de concordar com ele.
  bool valeNaAcao(int n) => vale(n) && (regrasDaAcao ?? regras) >= n;

  /// Quanto antes do início dá para confirmar ([novas] = regras 3).
  int confirmarAntesMin(bool novas) =>
      novas ? config.confirmarAntesMin : config.checkinAntesMin;

  /// Último minuto simulado já processado pela rotina de tick.
  late DateTime ultimoTick;

  int _seq = 0;

  /// Contador dos ids fora da nuvem (vai junto na foto).
  // ignore: unnecessary_getters_setters
  int get contadorIds => _seq;
  set contadorIds(int v) => _seq = v;

  /// Versão em nuvem: ids presos a um "escopo" (a ação nº N ou o minuto da
  /// rotina) para que todos os aparelhos gerem os mesmos ids na mesma ordem.
  String? _escopo;
  int _seqEscopo = 0;
  String? get escopoId => _escopo;
  set escopoId(String? v) {
    if (v != _escopo) _seqEscopo = 0;
    _escopo = v;
  }

  String novoId(String prefixo) => _escopo == null
      ? '$prefixo${++_seq}'
      : '$prefixo$_escopo.${++_seqEscopo}';

  /// Versão em nuvem: ao reprocessar o histórico, não dispara alertas nem
  /// recálculos a cada passo.
  bool silenciarAvisos = false;
  bool pausarNotificacoes = false;

  /// Fotografa o estado de agora, para [voltarPara].
  EstadoGuardado guardar() => EstadoGuardado._(this);

  /// Volta ao estado de [g]. As tentativas de login são do aparelho e ficam.
  void voltarPara(EstadoGuardado g) {
    void mapa<K, V>(Map<K, V> m, Map<K, V> de) => m
      ..clear()
      ..addAll(de);
    void lista<T>(List<T> l, List<T> de) => l
      ..clear()
      ..addAll(de);
    void conjunto<T>(Set<T> s, Set<T> de) => s
      ..clear()
      ..addAll(de);
    mapa(maquinas, g._maquinas);
    mapa(reservas, g._reservas);
    lista(ocorrencias, g._ocorrencias);
    lista(roupas, g._roupas);
    lista(noticias, g._noticias);
    tutoriais = g._tutoriais;
    lista(sugestoes, g._sugestoes);
    lista(avisos, g._avisos);
    lista(apartamentos, g._apartamentos);
    lista(moradores, g._moradores);
    lista(fechamentos, g._fechamentos);
    config = g._config;
    nome = g._nome;
    nomeCurto = g._nomeCurto;
    fusoMinutos = g._fusoMinutos;
    travas = g._travas;
    recursos = Map.of(g._recursos);
    conjunto(personalizadas, g._personalizadas);
    inicializado = g._inicializado;
    exemplo = g._exemplo;
    mapa(aguardando, g._aguardando);
    mapa(ocupadaAte, g._ocupadaAte);
    conjunto(flags, g._flags);
    mapa(votos, {for (final v in g._votos.entries) v.key: Set.of(v.value)});
    lista(pedidos, g._pedidos);
    ultimoTick = g._ultimoTick;
    contadorIds = g._contadorIds;
    regras = g._regras;
  }

  // Notificação de mudanças ---------------------------------------------
  final StreamController<void> mudancas = StreamController<void>.broadcast();
  final StreamController<Aviso> novosAvisos = StreamController<Aviso>.broadcast();
  final StreamController<void> segundos = StreamController<void>.broadcast();

  /// Avisos já mostrados: quando a nuvem refaz uns minutos (veja
  /// [voltarPara]), o mesmo aviso não aparece duas vezes.
  final Set<String> _avisosMostrados = {};

  void notificar() {
    if (pausarNotificacoes) return;
    if (!mudancas.isClosed) mudancas.add(null);
  }

  void limpar() {
    maquinas.clear();
    reservas.clear();
    ocorrencias.clear();
    roupas.clear();
    noticias.clear();
    tutoriais = [];
    sugestoes.clear();
    avisos.clear();
    apartamentos.clear();
    moradores.clear();
    fechamentos.clear();
    config = const ConfigRegras();
    nome = 'Condomínio Vision';
    nomeCurto = 'Vision';
    fusoMinutos = -180;
    travas = const TravasRegras();
    recursos = Map.of(Recursos.padrao);
    personalizadas.clear();
    inicializado = true;
    exemplo = null;
    aguardando.clear();
    ocupadaAte.clear();
    flags.clear();
    votos.clear();
    tentativasLogin.clear();
    bloqueioLogin.clear();
    pedidos.clear();
    _avisosMostrados.clear();
    regras = versaoRegras;
    _seq = 0;
    _escopo = null;
    _seqEscopo = 0;
  }

  void fechar() {
    mudancas.close();
    novosAvisos.close();
    segundos.close();
  }

  // Avisos ---------------------------------------------------------------
  Aviso avisar(
    String aptoId,
    String titulo,
    String corpo,
    CategoriaAviso categoria, {
    String? rota,
    DateTime? em,
    bool lido = false,
    bool emitir = true,
  }) {
    final a = Aviso(
      id: novoId('a'),
      aptoId: aptoId,
      titulo: titulo,
      corpo: corpo,
      categoria: categoria,
      criadoEm: em ?? agora,
      lido: lido,
      rota: rota,
    );
    avisos.add(a);
    if (emitir &&
        !silenciarAvisos &&
        !novosAvisos.isClosed &&
        _avisosMostrados.add(a.id)) {
      novosAvisos.add(a);
    }
    return a;
  }

  /// Linha da linha do tempo de uma reserva: "18:07 · Uso confirmado".
  String linha(String texto, [DateTime? t]) {
    final quando = t ?? agora;
    final prefixo = mesmoDia(quando, agora)
        ? hora(quando)
        : '${dataCurta(quando)} ${hora(quando)}';
    return '$prefixo · $texto';
  }

  // Consultas -----------------------------------------------------------
  Maquina maquinaBase(String id) {
    final m = maquinas[id];
    if (m == null) {
      throw const AppErro('NAO_ENCONTRADO', 'Máquina não encontrada.');
    }
    return m;
  }

  List<Maquina> baseDoTipo(TipoMaquina t) =>
      maquinas.values.where((m) => m.tipo == t).sortedBy<num>((m) => m.ordem);

  Reserva reserva(String id) {
    final r = reservas[id];
    if (r == null) {
      throw const AppErro('NAO_ENCONTRADO', 'Reserva não encontrada.');
    }
    return r;
  }

  Apartamento apto(String id) {
    final a = apartamentos.firstWhereOrNull((a) => a.id == id);
    if (a == null) throw aptoInexistente;
    return a;
  }

  static const aptoInexistente = AppErro('APTO_INEXISTENTE',
      'Esse apartamento não existe neste condomínio. Confira o número (e o bloco, se houver).');

  /// Procura o apartamento como o morador digitou: "a101", "A-101" e
  /// "A 101" valem o mesmo; no Vision, "302". Devolve null se não existir.
  Apartamento? aptoPorRotulo(String entrada) {
    final alvo = normalizarRotulo(entrada);
    if (alvo.isEmpty) return null;
    return apartamentos.firstWhereOrNull(
            (a) => a.existe && normalizarRotulo(a.rotulo) == alvo) ??
        apartamentos.firstWhereOrNull(
            (a) => a.existe && normalizarRotulo(a.id) == alvo);
  }

  bool get temBlocos => apartamentos.any((a) => a.bloco != null);

  InfoCondominio get info => InfoCondominio(
        nome: nome,
        nomeCurto: nomeCurto,
        fusoMinutos: fusoMinutos,
        temBlocos: temBlocos,
        recursos: Map.unmodifiable(recursos),
        travas: travas,
        personalizadas: Set.unmodifiable(personalizadas),
        demonstracao: exemplo != null,
        suspensao: fechamentos
            .firstWhereOrNull((f) => f.ativo && f.plataforma)
            ?.motivo,
      );

  bool aptoAtivo(String id) =>
      apartamentos.firstWhereOrNull((a) => a.id == id)?.ativo ?? false;

  Ocorrencia ocorrencia(String id) {
    final o = ocorrencias.firstWhereOrNull((o) => o.id == id);
    if (o == null) {
      throw const AppErro('NAO_ENCONTRADO', 'Ocorrência não encontrada.');
    }
    return o;
  }

  void salvarOcorrencia(Ocorrencia o) {
    final i = ocorrencias.indexWhere((x) => x.id == o.id);
    if (i >= 0) ocorrencias[i] = o;
  }

  /// Início do slot (alinhado à meia-noite local) que contém [t].
  DateTime inicioDoSlot(DateTime t) {
    final dia = inicioDoDia(t);
    final min = t.difference(dia).inMinutes;
    final idx = min ~/ config.slotMin;
    return dia.add(Duration(minutes: idx * config.slotMin));
  }

  Duration get slot => Duration(minutes: config.slotMin);

  /// Reserva que segura a máquina em algum ponto de [ini, fim).
  Reserva? ocupante(String maquinaId, DateTime ini, DateTime fim,
      {String? exceto}) {
    for (final r in reservas.values) {
      if (r.maquinaId != maquinaId || r.id == exceto) continue;
      if (r.status != StatusReserva.agendada &&
          r.status != StatusReserva.emUso) {
        continue;
      }
      if (r.inicio.isBefore(fim) && r.fim.isAfter(ini)) return r;
    }
    return null;
  }

  /// A máquina está bloqueada/em manutenção em algum ponto de [ini, fim)?
  bool indisponivelNoPeriodo(Maquina base, DateTime ini, DateTime fim) {
    if (base.status == StatusMaquina.disponivel) return false;
    final ate = base.indisponivelAte;
    return ate == null || ini.isBefore(ate) || manutencaoVencida(base);
  }

  /// A previsão passou e ninguém devolveu a máquina ao uso: manutenção não
  /// termina sozinha, então vale como "sem previsão".
  bool manutencaoVencida(Maquina m) =>
      vale(3) &&
      m.status == StatusMaquina.manutencao &&
      m.indisponivelAte != null &&
      !agora.isBefore(m.indisponivelAte!);

  Fechamento? fechamentoNoPeriodo(DateTime ini, DateTime fim) =>
      fechamentos.firstWhereOrNull((f) => f.cobre(ini, fim));

  /// Quantas vezes a máquina foi usada nos últimos 30 dias (para balancear).
  int usoRecente(String maquinaId) {
    final desde = agora.subtract(const Duration(days: 30));
    return reservas.values
        .where((r) =>
            r.maquinaId == maquinaId &&
            r.inicio.isAfter(desde) &&
            (r.status == StatusReserva.concluida ||
                r.status == StatusReserva.emUso))
        .length;
  }

  /// Última reserva com uso confirmado nessa máquina (dono provável da roupa).
  Reserva? ultimoUsoConfirmado(String maquinaId, {String? exceto}) =>
      reservas.values
          .where((r) =>
              r.maquinaId == maquinaId &&
              r.id != exceto &&
              r.checkinEm != null &&
              (r.status == StatusReserva.emUso ||
                  r.status == StatusReserva.concluida ||
                  r.status == StatusReserva.interrompida))
          .sortedBy<DateTime>((r) => r.checkinEm!)
          .lastOrNull;

  void salvarReserva(Reserva r) => reservas[r.id] = r;

  String nomeApto(String id) =>
      'Ap ${apartamentos.firstWhereOrNull((a) => a.id == id)?.rotulo ?? id}';
}
