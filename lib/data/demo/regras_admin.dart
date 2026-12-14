import 'package:collection/collection.dart';

import '../../core/formatos.dart';
import '../../core/texto.dart';
import '../../domain/app_erro.dart';
import '../../domain/models/models.dart';
import 'estado_demo.dart';
import 'regras_problemas.dart';

/// Ações do síndico: máquinas, ocorrências, apartamentos, comunicados e
/// fechamento da lavanderia (RN-16, RN-18, RN-19, RN-29).
class RegrasAdmin {
  RegrasAdmin(this.e, this.problemas);
  final EstadoDemo e;
  final RegrasProblemas problemas;

  // ---------------------------------------------------------------- Máquinas

  void bloquearMaquina(String maquinaId, String motivo) {
    final m = e.maquinaBase(maquinaId);
    _exigirAtivada(m);
    if (m.status == StatusMaquina.manutencao && e.valeNaAcao(3)) {
      throw AppErro('NAO_PERMITIDO',
          'A ${m.nome} já está em manutenção. Mude a previsão ou coloque de volta em uso.');
    }
    problemas.bloquear(maquinaId, motivo, problemas.bloqueioAte(e.agora));
  }

  /// Máquina desativada só volta por [reativarMaquina] (outra permissão).
  void _exigirAtivada(Maquina m) {
    if (m.status == StatusMaquina.desativada) {
      throw AppErro('NAO_PERMITIDO',
          'A ${m.nome} está desativada. Reative a máquina antes.');
    }
  }

  void liberarMaquina(String maquinaId) {
    final m = e.maquinaBase(maquinaId);
    _exigirAtivada(m);
    e.maquinas[maquinaId] = m.copyWith(
      status: StatusMaquina.disponivel,
      motivoIndisponivel: null,
      indisponivelAte: null,
    );
  }

  /// [previsao] escolhida por quem registrou (`null` = sem previsão). Chamar
  /// de novo numa máquina em manutenção muda o motivo e a previsão.
  void colocarManutencao(String maquinaId, String motivo, DateTime? previsao) {
    final m = e.maquinaBase(maquinaId);
    _exigirAtivada(m);
    if (previsao != null && !previsao.isAfter(e.agora) && e.valeNaAcao(3)) {
      throw const AppErro(
          'NAO_PERMITIDO', 'A previsão de volta precisa ser depois de agora.');
    }
    e.maquinas[maquinaId] = m.copyWith(
      status: StatusMaquina.manutencao,
      motivoIndisponivel: motivo,
      indisponivelAte: previsao,
    );
    problemas.tratarReservasAfetadas(maquinaId, previsao,
        causa: 'entrou em manutenção');
  }

  void voltarCirculacao(String maquinaId) => liberarMaquina(maquinaId);

  // ------------------------------------------------- Cadastro de máquinas

  /// Nome limpo e sem repetição (as estatísticas e os avisos usam o nome).
  String _nomeMaquina(String nome, {String? exceto}) {
    final n = nome.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (n.isEmpty) {
      throw const AppErro('NAO_PERMITIDO', 'Escreva o nome da máquina.');
    }
    if (n.length > 30) {
      throw const AppErro(
          'NAO_PERMITIDO', 'O nome da máquina pode ter até 30 letras.');
    }
    final alvo = normalizarTexto(n);
    if (e.maquinas.values
        .any((m) => m.id != exceto && normalizarTexto(m.nome) == alvo)) {
      throw AppErro('DUPLICADO', 'Já existe uma máquina chamada "$n".');
    }
    return n;
  }

  /// "Lavadora 7" → "Lav 7". O que o síndico digitou vem primeiro.
  String _nomeCurto(String nome, String? digitado) {
    final c = digitado?.trim() ?? '';
    final curto = c.isNotEmpty
        ? c
        : nome
            .replaceFirst(RegExp('^lavadora', caseSensitive: false), 'Lav')
            .replaceFirst(RegExp('^secadora', caseSensitive: false), 'Sec');
    return curto.length > 10 ? curto.substring(0, 10).trimRight() : curto;
  }

  Maquina adicionarMaquina({
    required String nome,
    required TipoMaquina tipo,
    String? nomeCurto,
    int? cicloMin,
  }) {
    final n = _nomeMaquina(nome);
    final doTipo = e.baseDoTipo(tipo);
    final ciclo = cicloMin ??
        doTipo.firstOrNull?.cicloMin ??
        (tipo == TipoMaquina.lavadora ? 45 : 60);
    if (ciclo < 1 || ciclo > e.config.duracaoMaxMin) {
      throw AppErro('NAO_PERMITIDO',
          'O ciclo deve ficar entre 1 minuto e ${minutosLegivel(e.config.duracaoMaxMin)}.');
    }
    final m = Maquina(
      id: e.novoId('maq'),
      nome: n,
      nomeCurto: _nomeCurto(n, nomeCurto),
      tipo: tipo,
      ordem: doTipo.isEmpty ? 1 : doTipo.last.ordem + 1,
      cicloMin: ciclo,
    );
    e.maquinas[m.id] = m;
    return m;
  }

  void renomearMaquina(String maquinaId, String nome, {String? nomeCurto}) {
    final m = e.maquinaBase(maquinaId);
    final n = _nomeMaquina(nome, exceto: maquinaId);
    e.maquinas[maquinaId] =
        m.copyWith(nome: n, nomeCurto: _nomeCurto(n, nomeCurto));
    if (n == m.nome) return;
    // As reservas em aberto passam a mostrar o nome novo; as antigas contam
    // o que aconteceu e ficam como estavam.
    for (final r in e.reservas.values.toList()) {
      if (r.maquinaId == maquinaId && r.ativa) {
        e.salvarReserva(r.copyWith(maquinaNome: n));
      }
    }
  }

  /// Quem está usando a máquina agora termina o ciclo; as reservas futuras
  /// são movidas para outra ou pedem ação.
  int desativarMaquina(String maquinaId) {
    final m = e.maquinaBase(maquinaId);
    if (m.status == StatusMaquina.desativada) {
      throw AppErro('NAO_PERMITIDO', 'A ${m.nome} já está desativada.');
    }
    e.maquinas[maquinaId] = m.copyWith(
      status: StatusMaquina.desativada,
      motivoIndisponivel: 'Desativada',
      indisponivelAte: null,
    );
    return problemas.tratarReservasAfetadas(maquinaId, null,
        causa: 'foi desativada');
  }

  void reativarMaquina(String maquinaId) {
    final m = e.maquinaBase(maquinaId);
    if (m.status != StatusMaquina.desativada) {
      throw AppErro('NAO_PERMITIDO', 'A ${m.nome} não está desativada.');
    }
    e.maquinas[maquinaId] = m.copyWith(
      status: StatusMaquina.disponivel,
      motivoIndisponivel: null,
      indisponivelAte: null,
    );
  }

  // -------------------------------------------------------------- Ocorrências

  void atualizarOcorrencia(String id, StatusOcorrencia status,
      {String? resposta}) {
    final o = e.ocorrencia(id);
    e.salvarOcorrencia(o.copyWith(
      status: status,
      resposta: resposta ?? o.resposta,
    ));
    if (status == StatusOcorrencia.resolvida &&
        o.bloqueouMaquina &&
        o.maquinaId != null) {
      final m = e.maquinas[o.maquinaId!];
      if (m != null && m.status == StatusMaquina.bloqueadaHoje) {
        liberarMaquina(m.id);
      }
    }
    if (o.relatorApto != null) {
      final rotulo = switch (status) {
        StatusOcorrencia.aberta => 'aberta',
        StatusOcorrencia.emAndamento => 'em andamento',
        StatusOcorrencia.resolvida => 'resolvida',
        StatusOcorrencia.descartada => 'encerrada',
      };
      e.avisar(
        o.relatorApto!,
        'Sua ocorrência está $rotulo',
        '"${o.categoria}"${o.maquinaNome != null ? ' (${o.maquinaNome})' : ''}.${resposta != null && resposta.trim().isNotEmpty ? ' Resposta do síndico: $resposta' : ''}',
        CategoriaAviso.ocorrencia,
      );
    }
  }

  void enviarAvisoConduta(String ocorrenciaId) {
    final o = e.ocorrencia(ocorrenciaId);
    final apto = o.aptoProvavel;
    if (apto == null) {
      throw const AppErro('NAO_PERMITIDO',
          'Essa ocorrência não tem um apartamento identificado.');
    }
    final onde = o.maquinaNome != null ? ' (${o.maquinaNome})' : '';
    e.avisar(
      apto,
      'Aviso de conduta',
      switch (o.tipo) {
        TipoOcorrencia.roupaRetirada =>
          'Uma roupa de outro morador foi retirada antes do prazo$onde. O síndico foi informado e pede mais atenção às regras da lavanderia.',
        _ =>
          'Houve um problema de uso em horário reservado$onde ligado ao seu apartamento. O síndico foi informado e pede mais atenção aos horários.',
      },
      CategoriaAviso.conduta,
    );
    e.salvarOcorrencia(o.copyWith(avisoCondutaEnviado: true));
  }

  void responderAvisoConduta(String ocorrenciaId, String texto,
      {Morador? quem}) {
    final o = e.ocorrencia(ocorrenciaId);
    if (texto.trim().isEmpty && e.valeNaAcao(3)) {
      throw const AppErro('NAO_PERMITIDO', 'Escreva a sua resposta.');
    }
    if (quem != null && quem.aptoId != o.aptoProvavel) {
      throw const AppErro(
          'NAO_PERMITIDO', 'Esse aviso é de outro apartamento.');
    }
    e.salvarOcorrencia(o.copyWith(respostaApto: texto.trim()));
    e.avisar(
      'sindico',
      'Resposta a um aviso de conduta',
      'O Ap ${o.aptoProvavel ?? '?'} respondeu sobre "${o.categoria}": ${texto.trim()}',
      CategoriaAviso.conduta,
    );
  }

  // ------------------------------------------------------------ Apartamentos

  void definirAptoAtivo(String aptoId, bool ativo) {
    final i = e.apartamentos.indexWhere((a) => a.id == aptoId);
    if (i < 0) {
      throw const AppErro('APTO_INEXISTENTE', 'Apartamento não encontrado.');
    }
    e.apartamentos[i] = e.apartamentos[i].copyWith(ativo: ativo);
    e.avisar(
      aptoId,
      ativo ? 'Acesso liberado' : 'Acesso suspenso',
      ativo
          ? 'O acesso do seu apartamento à lavanderia foi reativado.'
          : 'O acesso do seu apartamento à lavanderia foi suspenso. Fale com o síndico.',
      CategoriaAviso.sindico,
    );
  }

  // --------------------------------------------------------------- Comunicados

  void publicarNoticia({
    required String titulo,
    required String corpo,
    required PrioridadeNoticia prioridade,
    bool fixada = false,
  }) {
    final primeiro = corpo
        .split('\n')
        .map((l) => l.replaceFirst(RegExp(r'^(##\s+|-\s+)'), '').trim())
        .firstWhere((l) => l.isNotEmpty, orElse: () => titulo);
    final resumo =
        primeiro.length > 120 ? '${primeiro.substring(0, 117)}...' : primeiro;
    final n = Noticia(
      id: e.novoId('n'),
      titulo: titulo,
      resumo: resumo,
      corpo: corpo,
      prioridade: prioridade,
      publicadaEm: e.agora,
      fixada: fixada,
    );
    e.noticias.add(n);
    if (prioridade != PrioridadeNoticia.informativo) {
      for (final a in e.apartamentos.where((a) => a.existe)) {
        e.avisar(a.id, titulo, resumo, CategoriaAviso.sindico);
      }
    }
  }

  String _resumo(String titulo, String corpo) {
    final primeiro = corpo
        .split('\n')
        .map((l) => l.replaceFirst(RegExp(r'^(##\s+|-\s+)'), '').trim())
        .firstWhere((l) => l.isNotEmpty, orElse: () => titulo);
    return primeiro.length > 120 ? '${primeiro.substring(0, 117)}...' : primeiro;
  }

  Noticia _noticia(String id) {
    final n = e.noticias.where((x) => x.id == id).firstOrNull;
    if (n == null) {
      throw const AppErro('NAO_ENCONTRADO', 'Comunicado não encontrado.');
    }
    return n;
  }

  /// Edita um comunicado. [avisarDeNovo] manda a notificação outra vez.
  void editarNoticia({
    required String id,
    required String titulo,
    required String corpo,
    required PrioridadeNoticia prioridade,
    required bool fixada,
    bool avisarDeNovo = false,
  }) {
    if (titulo.trim().isEmpty) {
      throw const AppErro('NAO_PERMITIDO', 'O comunicado precisa de um título.');
    }
    final n = _noticia(id);
    final i = e.noticias.indexOf(n);
    final resumo = _resumo(titulo, corpo);
    e.noticias[i] = n.copyWith(
      titulo: titulo,
      corpo: corpo,
      resumo: resumo,
      prioridade: prioridade,
      fixada: fixada,
      editadaEm: e.agora,
    );
    if (avisarDeNovo) {
      for (final a in e.apartamentos.where((a) => a.existe)) {
        e.avisar(a.id, 'Comunicado atualizado: $titulo', resumo,
            CategoriaAviso.sindico);
      }
    }
  }

  void fixarNoticia(String id, bool fixada) {
    final n = _noticia(id);
    e.noticias[e.noticias.indexOf(n)] = n.copyWith(fixada: fixada);
  }

  void apagarNoticia(String id) => e.noticias.remove(_noticia(id));

  // ------------------------------------------------------------ Configuração

  /// Troca as regras. O síndico fica dentro das travas do condomínio
  /// (só nas regras que mudou: um valor antigo fora da faixa não o impede de
  /// mexer em outra); a plataforma ([plataforma]) só esbarra nos limites
  /// técnicos do código.
  void atualizarConfig(ConfigRegras c, {bool plataforma = false}) {
    for (final campo in camposRegras) {
      final v = campo.ler(c);
      if (v < campo.min || v > campo.max) {
        throw AppErro('NAO_PERMITIDO',
            '${campo.rotulo} deve ficar entre ${campo.formatar(campo.min)} e ${campo.formatar(campo.max)}.');
      }
    }
    final mudadas = [
      for (final campo in camposRegras)
        if (campo.ler(c) != campo.ler(e.config)) campo,
    ];
    if (!plataforma) {
      for (final campo in mudadas) {
        final f = e.travas.de(campo.chave);
        if (f == null) continue;
        final v = campo.ler(c);
        if (f.travada) {
          throw AppErro('REGRA_TRAVADA',
              '"${campo.rotulo}" é definida pela CicloCerto. Fale com o suporte para mudar.');
        }
        if (!f.permite(v)) {
          throw AppErro('FORA_DA_FAIXA',
              '${campo.rotulo} deve ficar entre ${campo.formatar(f.min)} e ${campo.formatar(f.max)} neste condomínio.');
        }
      }
    }
    if ((24 * 60) % c.slotMin != 0) {
      throw const AppErro('NAO_PERMITIDO',
          'A duração do horário precisa dividir o dia certinho (15, 30, 60 ou 120 min, por exemplo).');
    }
    for (final t in TipoMaquina.values) {
      final ps = c.programas[t] ?? const <Programa>[];
      if (ps.isEmpty) {
        throw const AppErro(
            'NAO_PERMITIDO', 'Cada tipo de máquina precisa de pelo menos um ciclo.');
      }
      for (final p in ps) {
        if (p.nome.trim().isEmpty) {
          throw const AppErro('NAO_PERMITIDO', 'Todo ciclo precisa de um nome.');
        }
        if (p.minutos < 1 || p.minutos > c.duracaoMaxMin) {
          throw AppErro('NAO_PERMITIDO',
              'O ciclo "${p.nome}" (${p.minutos} min) passa do tempo máximo por reserva (${c.duracaoMaxMin} min).');
        }
      }
    }
    final hhmm = RegExp(r'^([01]\d|2[0-3]):[0-5]\d$');
    if (!hhmm.hasMatch(c.bloqueioNoturnoDe) ||
        !hhmm.hasMatch(c.bloqueioNoturnoAte)) {
      throw const AppErro('NAO_PERMITIDO', 'Use horários no formato 00:00.');
    }
    if (plataforma) {
      // A plataforma pôs o valor padrão de volta: deixa de ser personalizada.
      e.personalizadas.removeAll(mudadas.map((m) => m.chave));
    } else {
      e.personalizadas.addAll(mudadas.map((m) => m.chave));
    }
    e.config = c;
  }

  /// Plataforma: nome do condomínio ("Residencial Aurora" / "Aurora").
  void atualizarDados(String nome, String nomeCurto) {
    if (nome.trim().isEmpty || nomeCurto.trim().isEmpty) {
      throw const AppErro('NAO_PERMITIDO', 'Preencha o nome e o nome curto.');
    }
    e.nome = nome.trim();
    e.nomeCurto = nomeCurto.trim();
  }

  /// Plataforma: troca as faixas que o síndico pode usar.
  void atualizarTravas(TravasRegras t) {
    for (final en in t.faixas.entries) {
      final campo = CampoRegra.porChave(en.key);
      if (campo == null) {
        throw AppErro('NAO_PERMITIDO', 'Regra desconhecida: ${en.key}.');
      }
      final f = en.value;
      if (f.min > f.max || f.min < campo.min || f.max > campo.max) {
        throw AppErro('NAO_PERMITIDO',
            'A faixa de "${campo.rotulo}" deve ficar entre ${campo.formatar(campo.min)} e ${campo.formatar(campo.max)}.');
      }
    }
    e.travas = t;
  }

  /// Plataforma: suspende o condomínio (ex.: sem pagamento). Funciona como
  /// um fechamento sem fim que o síndico não reabre. Devolve quantas
  /// reservas foram canceladas.
  int suspender(String mensagem) {
    if (mensagem.trim().isEmpty) {
      throw const AppErro('NAO_PERMITIDO', 'Escreva a mensagem que os moradores vão ver.');
    }
    return fecharLavanderia(mensagem.trim(), plataforma: true);
  }

  /// Plataforma: tira a suspensão (a lavanderia volta a abrir).
  void reativar() {
    final agora = e.agora;
    for (var i = 0; i < e.fechamentos.length; i++) {
      final f = e.fechamentos[i];
      if (f.ativo && f.plataforma) {
        e.fechamentos[i] = f.copyWith(ativo: false, fim: agora);
      }
    }
  }

  void _conferirSuspensao() {
    if (e.fechamentos.any((f) => f.ativo && f.plataforma)) {
      throw const AppErro('SUSPENSO',
          'A lavanderia está suspensa pela CicloCerto. Fale com o suporte.');
    }
  }

  // --------------------------------------------------------------- Fechamento

  /// Reserva ainda não usada que encosta no período [de, ate).
  bool _afetaFechamento(Reserva r, DateTime de, DateTime? ate) =>
      (r.status == StatusReserva.agendada ||
          r.status == StatusReserva.precisaAcao) &&
      r.fim.isAfter(de) &&
      (ate == null || r.inicio.isBefore(ate));

  int impactoFechamento(DateTime? ate, {DateTime? de}) {
    final agora = e.agora;
    final desde = de == null || de.isBefore(agora) ? agora : de;
    return e.reservas.values.where((r) => _afetaFechamento(r, desde, ate)).length;
  }

  /// O fechamento já começou? Os marcados para depois não são encerrados
  /// quando o síndico fecha ou reabre a lavanderia agora.
  bool _valendo(Fechamento f, DateTime agora) =>
      f.ativo && !f.inicio.isAfter(agora);

  int fecharLavanderia(String motivo, {DateTime? ate, bool plataforma = false}) {
    if (!plataforma) _conferirSuspensao();
    final agora = e.agora;
    for (var i = 0; i < e.fechamentos.length; i++) {
      if (_valendo(e.fechamentos[i], agora)) {
        e.fechamentos[i] = e.fechamentos[i].copyWith(ativo: false, fim: agora);
      }
    }
    e.fechamentos.add(Fechamento(
      id: e.novoId('f'),
      motivo: motivo,
      inicio: agora,
      fim: ate,
      plataforma: plataforma,
    ));
    return _cancelarNoPeriodo(motivo, agora, ate);
  }

  /// RN-16: cancela sem penalidade o que cai no período fechado. Quem já está
  /// usando termina o ciclo.
  int _cancelarNoPeriodo(String motivo, DateTime de, DateTime? ate) {
    final alvo = e.reservas.values
        .where((r) => _afetaFechamento(r, de, ate))
        .toList();
    for (final r in alvo) {
      e.salvarReserva(r.copyWith(
        status: StatusReserva.cancelada,
        motivoCancelamento: _motivoFechada(motivo),
        historico: [
          ...r.historico,
          e.linha('Cancelada: lavanderia fechada ($motivo), sem penalidade'),
        ],
      ));
      e.avisar(
        r.aptoId,
        'Reserva cancelada: lavanderia fechada',
        'Sua reserva das ${hora(r.inicio)} (${dataCurta(r.inicio)}) na ${r.maquinaNome} foi cancelada porque a lavanderia estará fechada: $motivo. Sem penalidade.',
        CategoriaAviso.reserva,
        rota: '/reserva/${r.id}',
      );
    }
    return alvo.length;
  }

  void reabrirLavanderia() {
    _conferirSuspensao();
    final agora = e.agora;
    for (var i = 0; i < e.fechamentos.length; i++) {
      final f = e.fechamentos[i];
      if (_valendo(f, agora)) {
        e.fechamentos[i] = f.copyWith(ativo: false, fim: agora);
      }
    }
  }

  /// Fechamentos marcados que ainda não começaram, em ordem.
  List<Fechamento> fechamentosProgramados() => e.fechamentos
      .where((f) => f.ativo && f.inicio.isAfter(e.agora))
      .sortedBy<DateTime>((f) => f.inicio);

  int programarFechamento({
    required String motivo,
    required DateTime inicio,
    required DateTime fim,
  }) {
    _conferirSuspensao();
    final m = motivo.trim();
    if (m.isEmpty) {
      throw const AppErro('NAO_PERMITIDO', 'Escreva o motivo do fechamento.');
    }
    if (!inicio.isAfter(e.agora)) {
      throw const AppErro('NAO_PERMITIDO',
          'O início precisa ser depois de agora. Para fechar já, use "Fechar a lavanderia".');
    }
    if (!fim.isAfter(inicio)) {
      throw const AppErro(
          'NAO_PERMITIDO', 'O fim precisa ser depois do início.');
    }
    final outro = fechamentosProgramados()
        .firstWhereOrNull((f) => f.cobre(inicio, fim));
    if (outro != null) {
      throw AppErro('DUPLICADO',
          'Já existe um fechamento marcado nesse período: ${outro.motivo}.');
    }
    e.fechamentos.add(Fechamento(
        id: e.novoId('f'), motivo: m, inicio: inicio, fim: fim));
    return _cancelarNoPeriodo(m, inicio, fim);
  }

  void cancelarFechamento(String fechamentoId) {
    final i = e.fechamentos.indexWhere((f) => f.id == fechamentoId);
    if (i < 0) {
      throw const AppErro('NAO_ENCONTRADO', 'Fechamento não encontrado.');
    }
    final f = e.fechamentos[i];
    final agora = e.agora;
    if (f.plataforma) {
      throw const AppErro('SUSPENSO',
          'A lavanderia está suspensa pela CicloCerto. Fale com o suporte.');
    }
    if (!f.ativo || !f.inicio.isAfter(agora)) {
      throw const AppErro('NAO_PERMITIDO',
          'Esse fechamento já começou ou já terminou. Para abrir agora, use "Reabrir".');
    }
    e.fechamentos[i] = f.copyWith(ativo: false);
    // Quem perdeu a reserva por causa dele pode reservar de novo.
    final aptos = <String>{
      for (final r in e.reservas.values)
        if (r.status == StatusReserva.cancelada &&
            r.motivoCancelamento == _motivoFechada(f.motivo) &&
            f.inicio.isBefore(r.fim) &&
            r.inicio.isBefore(f.fim!))
          r.aptoId,
    };
    for (final a in aptos) {
      e.avisar(
        a,
        'A lavanderia não vai mais fechar',
        'O fechamento de ${dataCurta(f.inicio)} (${f.motivo}) foi cancelado. Se ainda quiser usar a lavanderia nesse dia, reserve de novo.',
        CategoriaAviso.reserva,
      );
    }
  }

  static String _motivoFechada(String motivo) => 'Lavanderia fechada: $motivo';

  void cancelarReservaAdmin(String reservaId, String motivo) {
    final r = e.reserva(reservaId);
    if (r.status != StatusReserva.agendada &&
        r.status != StatusReserva.precisaAcao) {
      throw const AppErro(
          'NAO_PERMITIDO', 'Essa reserva não pode mais ser cancelada.');
    }
    e.salvarReserva(r.copyWith(
      status: StatusReserva.cancelada,
      motivoCancelamento: motivo,
      historico: [
        ...r.historico,
        e.linha('Cancelada pelo síndico: $motivo'),
      ],
    ));
    e.avisar(
      r.aptoId,
      'Reserva cancelada pelo síndico',
      'Sua reserva das ${hora(r.inicio)} (${dataCurta(r.inicio)}) na ${r.maquinaNome} foi cancelada: $motivo.',
      CategoriaAviso.reserva,
      rota: '/reserva/${r.id}',
    );
  }

  // ------------------------------------------------------------ Sugestões etc.

  void criarSugestao({
    required Morador quem,
    required String titulo,
    required String descricao,
    required String categoria,
  }) {
    if (titulo.trim().isEmpty && e.valeNaAcao(3)) {
      throw const AppErro('NAO_PERMITIDO', 'Escreva um título para a sugestão.');
    }
    e.sugestoes.add(Sugestao(
      id: e.novoId('s'),
      titulo: titulo.trim(),
      descricao: descricao,
      categoria: categoria,
      aptoAutor: quem.aptoId,
      criadaEm: e.agora,
    ));
  }

  void votarSugestao(String id, Morador quem) {
    final i = e.sugestoes.indexWhere((s) => s.id == id);
    if (i < 0) {
      throw const AppErro('NAO_ENCONTRADO', 'Sugestão não encontrada.');
    }
    final votantes = e.votos.putIfAbsent(id, () => <String>{});
    final s = e.sugestoes[i];
    if (votantes.remove(quem.id)) {
      e.sugestoes[i] = s.copyWith(votos: (s.votos - 1).clamp(0, 1 << 30));
    } else {
      votantes.add(quem.id);
      e.sugestoes[i] = s.copyWith(votos: s.votos + 1);
    }
  }

  /// O síndico muda o andamento e responde. Avisa o apartamento que sugeriu.
  void responderSugestao(String id, StatusSugestao status, {String? resposta}) {
    final i = e.sugestoes.indexWhere((s) => s.id == id);
    if (i < 0) {
      throw const AppErro('NAO_ENCONTRADO', 'Sugestão não encontrada.');
    }
    final s = e.sugestoes[i];
    final texto = resposta?.trim() ?? '';
    final nova = texto.isEmpty ? null : texto;
    if (s.status == status && s.resposta == nova) return;
    e.sugestoes[i] = s.copyWith(status: status, resposta: nova);
    e.avisar(
      s.aptoAutor,
      'Resposta à sua sugestão',
      '"${s.titulo}": ${status.rotulo.toLowerCase()}.${nova != null ? ' Resposta do síndico: $nova' : ''}',
      CategoriaAviso.sindico,
      rota: '/sugestoes',
    );
  }

  void marcarAvisoLido(String avisoId) => marcarAvisosLidos([avisoId]);

  void marcarAvisosLidos(Iterable<String> avisoIds) {
    final ids = avisoIds.toSet();
    for (var i = 0; i < e.avisos.length; i++) {
      final a = e.avisos[i];
      if (!a.lido && ids.contains(a.id)) e.avisos[i] = a.copyWith(lido: true);
    }
  }

  /// Guarda quem leu: cada morador conta uma vez. Ação antiga da nuvem não
  /// dizia quem era ([moradorId] `null`): conta uma leitura sem dono.
  void marcarNoticiaLida(String id, String? moradorId) {
    final i = e.noticias.indexWhere((n) => n.id == id);
    if (i < 0) return;
    final n = e.noticias[i];
    if (moradorId == null) {
      if (n.lidaPorTodos) return;
      e.noticias[i] = n.copyWith(
          leiturasAnonimas: n.leiturasAnonimas + 1, lidaPorTodos: !e.vale(3));
    } else if (!n.leitores.contains(moradorId)) {
      e.noticias[i] = n.copyWith(leitores: {...n.leitores, moradorId});
    }
  }

  /// Ordem de exibição das notícias: fixadas primeiro, depois mais novas.
  List<Noticia> noticiasOrdenadas() => e.noticias.toList()
    ..sort((a, b) {
      if (a.fixada != b.fixada) return a.fixada ? -1 : 1;
      return b.publicadaEm.compareTo(a.publicadaEm);
    });

  Maquina? maquinaPorNome(String nome) =>
      e.maquinas.values.firstWhereOrNull((m) => m.nome == nome);
}
