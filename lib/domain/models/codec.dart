// Conversão dos modelos para mapas simples (JSON / Firestore) e de volta.
//
// Usada pela definição do condomínio (ação `inicializar`) e pelas fotos da
// fila (estado completo de um condomínio). Datas viram milissegundos e voltam
// como `DateTime` UTC: na versão nuvem o motor trabalha na "hora de parede"
// do condomínio guardada em objetos UTC (veja `RelogioNuvem`).

import 'aviso.dart';
import 'config.dart';
import 'conteudo.dart';
import 'maquina.dart';
import 'ocorrencia.dart';
import 'pessoas.dart';
import 'reserva.dart';

typedef Mapa = Map<String, dynamic>;

int? dtMs(DateTime? d) => d?.millisecondsSinceEpoch;
DateTime? dtLer(Object? v) => v is num
    ? DateTime.fromMillisecondsSinceEpoch(v.toInt(), isUtc: true)
    : null;
DateTime dtLerObrig(Object? v) => dtLer(v)!;

T _enum<T extends Enum>(List<T> valores, Object? nome, T padrao) {
  for (final v in valores) {
    if (v.name == nome) return v;
  }
  return padrao;
}

T? _enumOuNulo<T extends Enum>(List<T> valores, Object? nome) {
  for (final v in valores) {
    if (v.name == nome) return v;
  }
  return null;
}

Mapa _m(Object? v) => Map<String, dynamic>.from(v as Map);
List<String> _strs(Object? v) =>
    v is List ? [for (final x in v) x as String] : const [];
int? _int(Object? v) => (v as num?)?.toInt();

/// Remove as chaves com valor nulo (mapas menores nas fotos).
Mapa _sem(Mapa m) => m..removeWhere((_, v) => v == null);

// ------------------------------------------------------------------ Pessoas

Mapa apartamentoParaMapa(Apartamento a) => _sem({
      'id': a.id,
      'andar': a.andar,
      if (!a.existe) 'existe': false,
      if (!a.ativo) 'ativo': false,
      if (a.moradoresNomes.isNotEmpty) 'nomes': a.moradoresNomes,
      'bloco': a.bloco,
      if (a.rotulo != a.id) 'rotulo': a.rotulo,
      if (a.ordem != 0) 'ordem': a.ordem,
    });

Apartamento apartamentoDeMapa(Mapa m) => Apartamento(
      id: m['id'] as String,
      andar: _int(m['andar']) ?? 0,
      existe: m['existe'] as bool? ?? true,
      ativo: m['ativo'] as bool? ?? true,
      moradoresNomes: _strs(m['nomes']),
      bloco: m['bloco'] as String?,
      rotulo: m['rotulo'] as String?,
      ordem: _int(m['ordem']) ?? 0,
    );

Mapa moradorParaMapa(Morador x) => {
      'id': x.id,
      'apto': x.aptoId,
      'nome': x.nome,
      if (!x.ativo) 'ativo': false,
    };

Morador moradorDeMapa(Mapa m) => Morador(
      id: m['id'] as String,
      aptoId: m['apto'] as String,
      nome: m['nome'] as String,
      ativo: m['ativo'] as bool? ?? true,
    );

Mapa pedidoParaMapa(PedidoAcesso p) => _sem({
      'id': p.id,
      'apto': p.aptoId,
      'nome': p.nome,
      'obs': p.obs,
      'em': dtMs(p.em),
    });

PedidoAcesso pedidoDeMapa(Mapa m) => PedidoAcesso(
      id: m['id'] as String,
      aptoId: m['apto'] as String,
      nome: m['nome'] as String,
      obs: m['obs'] as String?,
      em: dtLerObrig(m['em']),
    );

// ----------------------------------------------------------------- Máquinas

/// Só os campos guardados (os "derivados", como situação, são recalculados).
Mapa maquinaParaMapa(Maquina x) => _sem({
      'id': x.id,
      'nome': x.nome,
      'curto': x.nomeCurto,
      'tipo': x.tipo.name,
      'ordem': x.ordem,
      'ciclo': x.cicloMin,
      if (x.status != StatusMaquina.disponivel) 'status': x.status.name,
      'motivo': x.motivoIndisponivel,
      'ate': dtMs(x.indisponivelAte),
      'alerta': x.alerta,
    });

Maquina maquinaDeMapa(Mapa m) => Maquina(
      id: m['id'] as String,
      nome: m['nome'] as String,
      nomeCurto: m['curto'] as String? ?? m['nome'] as String,
      tipo: _enum(TipoMaquina.values, m['tipo'], TipoMaquina.lavadora),
      ordem: _int(m['ordem']) ?? 0,
      cicloMin: _int(m['ciclo']) ?? 60,
      status: _enum(StatusMaquina.values, m['status'], StatusMaquina.disponivel),
      motivoIndisponivel: m['motivo'] as String?,
      indisponivelAte: dtLer(m['ate']),
      alerta: m['alerta'] as String?,
    );

// ----------------------------------------------------------------- Reservas

Mapa _cronParaMapa(Cronometro c) => _sem({
      'prog': c.programa,
      'dur': c.duracaoMin,
      'ini': dtMs(c.iniciadoEm),
      'fim': dtMs(c.terminaEm),
    });

Cronometro _cronDeMapa(Mapa m) => Cronometro(
      programa: m['prog'] as String?,
      duracaoMin: _int(m['dur'])!,
      iniciadoEm: dtLerObrig(m['ini']),
      terminaEm: dtLerObrig(m['fim']),
    );

Mapa reservaParaMapa(Reserva r) => _sem({
      'id': r.id,
      'maq': r.maquinaId,
      'maqNome': r.maquinaNome,
      'tipo': r.tipo.name,
      'apto': r.aptoId,
      'por': r.criadaPorNome,
      'ini': dtMs(r.inicio),
      'fim': dtMs(r.fim),
      'st': r.status.name,
      if (r.origem != OrigemAcao.app) 'orig': r.origem.name,
      if (r.usoImediato) 'imediato': true,
      'checkin': dtMs(r.checkinEm),
      'cron': r.cronometro == null ? null : _cronParaMapa(r.cronometro!),
      'finalizada': dtMs(r.finalizadaEm),
      'motivo': r.motivoCancelamento,
      'msg': r.mensagemAcao,
      'combo': r.comboId,
      'durPrev': r.duracaoPrevistaMin,
      'progPrev': r.programaPrevisto,
      if (r.historico.isNotEmpty) 'hist': r.historico,
    });

Reserva reservaDeMapa(Mapa m) => Reserva(
      id: m['id'] as String,
      maquinaId: m['maq'] as String,
      maquinaNome: m['maqNome'] as String,
      tipo: _enum(TipoMaquina.values, m['tipo'], TipoMaquina.lavadora),
      aptoId: m['apto'] as String,
      criadaPorNome: m['por'] as String,
      inicio: dtLerObrig(m['ini']),
      fim: dtLerObrig(m['fim']),
      status: _enum(StatusReserva.values, m['st'], StatusReserva.agendada),
      origem: _enum(OrigemAcao.values, m['orig'], OrigemAcao.app),
      usoImediato: m['imediato'] as bool? ?? false,
      checkinEm: dtLer(m['checkin']),
      cronometro: m['cron'] == null ? null : _cronDeMapa(_m(m['cron'])),
      finalizadaEm: dtLer(m['finalizada']),
      motivoCancelamento: m['motivo'] as String?,
      mensagemAcao: m['msg'] as String?,
      comboId: m['combo'] as String?,
      duracaoPrevistaMin: _int(m['durPrev']),
      programaPrevisto: m['progPrev'] as String?,
      historico: _strs(m['hist']),
    );

// ------------------------------------------------- Ocorrências e roupas

Mapa ocorrenciaParaMapa(Ocorrencia o) => _sem({
      'id': o.id,
      'tipo': o.tipo.name,
      'cat': o.categoria,
      'maq': o.maquinaId,
      'maqNome': o.maquinaNome,
      'desc': o.descricao,
      'apto': o.relatorApto,
      'nome': o.relatorNome,
      if (o.origem != OrigemAcao.app) 'orig': o.origem.name,
      'em': dtMs(o.criadaEm),
      if (o.status != StatusOcorrencia.aberta) 'st': o.status.name,
      if (o.bloqueouMaquina) 'bloqueou': true,
      if (o.urgente) 'urgente': true,
      if (o.confirmacoes != 1) 'conf': o.confirmacoes,
      'deducao': o.deducao,
      'aptoProvavel': o.aptoProvavel,
      if (o.deducaoConfiavel) 'confiavel': true,
      if (o.avisoCondutaEnviado) 'conduta': true,
      'resposta': o.resposta,
      'respostaApto': o.respostaApto,
    });

Ocorrencia ocorrenciaDeMapa(Mapa m) => Ocorrencia(
      id: m['id'] as String,
      tipo: _enum(TipoOcorrencia.values, m['tipo'], TipoOcorrencia.lavanderia),
      categoria: m['cat'] as String,
      maquinaId: m['maq'] as String?,
      maquinaNome: m['maqNome'] as String?,
      descricao: m['desc'] as String?,
      relatorApto: m['apto'] as String?,
      relatorNome: m['nome'] as String,
      origem: _enum(OrigemAcao.values, m['orig'], OrigemAcao.app),
      criadaEm: dtLerObrig(m['em']),
      status: _enum(StatusOcorrencia.values, m['st'], StatusOcorrencia.aberta),
      bloqueouMaquina: m['bloqueou'] as bool? ?? false,
      urgente: m['urgente'] as bool? ?? false,
      confirmacoes: _int(m['conf']) ?? 1,
      deducao: m['deducao'] as String?,
      aptoProvavel: m['aptoProvavel'] as String?,
      deducaoConfiavel: m['confiavel'] as bool? ?? false,
      avisoCondutaEnviado: m['conduta'] as bool? ?? false,
      resposta: m['resposta'] as String?,
      respostaApto: m['respostaApto'] as String?,
    );

Mapa roupaParaMapa(RoupaRetirada r) => _sem({
      'id': r.id,
      'maq': r.maquinaId,
      'maqNome': r.maquinaNome,
      'local': r.local.name,
      'localTexto': r.localTexto,
      'desde': dtMs(r.desde),
      if (r.donoConhecido) 'donoConhecido': true,
      'dono': r.donoApto,
      'recolhida': dtMs(r.recolhidaEm),
      if (r.antecipada) 'antecipada': true,
      'localMaq': r.localMaquinaId,
    });

RoupaRetirada roupaDeMapa(Mapa m) => RoupaRetirada(
      id: m['id'] as String,
      maquinaId: m['maq'] as String,
      maquinaNome: m['maqNome'] as String,
      local: _enum(LocalRoupa.values, m['local'], LocalRoupa.outro),
      localTexto: m['localTexto'] as String,
      desde: dtLerObrig(m['desde']),
      donoConhecido: m['donoConhecido'] as bool? ?? false,
      donoApto: m['dono'] as String?,
      recolhidaEm: dtLer(m['recolhida']),
      antecipada: m['antecipada'] as bool? ?? false,
      localMaquinaId: m['localMaq'] as String?,
    );

// ----------------------------------------------------------------- Conteúdo

Mapa noticiaParaMapa(Noticia n) => _sem({
      'id': n.id,
      'titulo': n.titulo,
      'resumo': n.resumo,
      'corpo': n.corpo,
      if (n.prioridade != PrioridadeNoticia.informativo)
        'prio': n.prioridade.name,
      'em': dtMs(n.publicadaEm),
      if (n.fixada) 'fixada': true,
      'autor': n.autor,
      if (n.leiturasAnonimas != 0) 'leituras': n.leiturasAnonimas,
      if (n.lidaPorTodos) 'lida': true,
      if (n.leitores.isNotEmpty) 'leitores': n.leitores.toList(),
      'editada': dtMs(n.editadaEm),
    });

Noticia noticiaDeMapa(Mapa m) => Noticia(
      id: m['id'] as String,
      titulo: m['titulo'] as String,
      resumo: m['resumo'] as String? ?? '',
      corpo: m['corpo'] as String? ?? '',
      prioridade: _enum(
          PrioridadeNoticia.values, m['prio'], PrioridadeNoticia.informativo),
      publicadaEm: dtLerObrig(m['em']),
      fixada: m['fixada'] as bool? ?? false,
      autor: m['autor'] as String? ?? 'Síndico',
      leiturasAnonimas: _int(m['leituras']) ?? 0,
      lidaPorTodos: m['lida'] as bool? ?? false,
      leitores: {..._strs(m['leitores'])},
      editadaEm: dtLer(m['editada']),
    );

Mapa tutorialParaMapa(Tutorial t) => _sem({
      'id': t.id,
      'titulo': t.titulo,
      'resumo': t.resumo,
      'cat': t.categoria,
      'tipo': t.tipoMaquina?.name,
      'min': t.minutos,
      'passos': [
        for (final p in t.passos)
          _sem({'titulo': p.titulo, 'texto': p.texto, 'dica': p.dica}),
      ],
    });

Tutorial tutorialDeMapa(Mapa m) => Tutorial(
      id: m['id'] as String,
      titulo: m['titulo'] as String,
      resumo: m['resumo'] as String? ?? '',
      categoria: m['cat'] as String? ?? '',
      tipoMaquina: _enumOuNulo(TipoMaquina.values, m['tipo']),
      minutos: _int(m['min']) ?? 1,
      passos: [
        for (final p in (m['passos'] as List? ?? const []))
          PassoTutorial(
            titulo: (p as Map)['titulo'] as String,
            texto: p['texto'] as String,
            dica: p['dica'] as String?,
          ),
      ],
    );

Mapa sugestaoParaMapa(Sugestao s) => _sem({
      'id': s.id,
      'titulo': s.titulo,
      'desc': s.descricao,
      'cat': s.categoria,
      if (s.status != StatusSugestao.recebida) 'st': s.status.name,
      if (s.votos != 0) 'votos': s.votos,
      'resposta': s.resposta,
      'apto': s.aptoAutor,
      'em': dtMs(s.criadaEm),
    });

Sugestao sugestaoDeMapa(Mapa m) => Sugestao(
      id: m['id'] as String,
      titulo: m['titulo'] as String,
      descricao: m['desc'] as String? ?? '',
      categoria: m['cat'] as String? ?? '',
      status: _enum(StatusSugestao.values, m['st'], StatusSugestao.recebida),
      votos: _int(m['votos']) ?? 0,
      resposta: m['resposta'] as String?,
      aptoAutor: m['apto'] as String,
      criadaEm: dtLerObrig(m['em']),
    );

// ---------------------------------------------------------- Avisos e regras

Mapa avisoParaMapa(Aviso a) => _sem({
      'id': a.id,
      'apto': a.aptoId,
      'titulo': a.titulo,
      'corpo': a.corpo,
      'cat': a.categoria.name,
      'em': dtMs(a.criadoEm),
      if (a.lido) 'lido': true,
      'rota': a.rota,
    });

Aviso avisoDeMapa(Mapa m) => Aviso(
      id: m['id'] as String,
      aptoId: m['apto'] as String,
      titulo: m['titulo'] as String,
      corpo: m['corpo'] as String,
      categoria:
          _enum(CategoriaAviso.values, m['cat'], CategoriaAviso.sistema),
      criadoEm: dtLerObrig(m['em']),
      lido: m['lido'] as bool? ?? false,
      rota: m['rota'] as String?,
    );

Mapa fechamentoParaMapa(Fechamento f) => _sem({
      'id': f.id,
      'motivo': f.motivo,
      'ini': dtMs(f.inicio),
      'fim': dtMs(f.fim),
      if (!f.ativo) 'ativo': false,
      if (f.plataforma) 'plataforma': true,
    });

Fechamento fechamentoDeMapa(Mapa m) => Fechamento(
      id: m['id'] as String,
      motivo: m['motivo'] as String,
      inicio: dtLerObrig(m['ini']),
      fim: dtLer(m['fim']),
      ativo: m['ativo'] as bool? ?? true,
      plataforma: m['plataforma'] as bool? ?? false,
    );

Mapa configParaMapa(ConfigRegras c) => c.toMap();
ConfigRegras configDeMapa(Object? m) =>
    m is Map ? ConfigRegras.fromMap(_m(m)) : const ConfigRegras();
