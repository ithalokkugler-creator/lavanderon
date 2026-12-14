import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:lavanderon/core/formatos.dart';
import 'package:lavanderon/data/demo/estado_demo.dart';
import 'package:lavanderon/data/demo/foto_estado.dart';
import 'package:lavanderon/data/nuvem/acoes_fila.dart';
import 'package:lavanderon/domain/app_erro.dart';
import 'package:lavanderon/domain/models/models.dart';
import 'package:lavanderon/domain/uso_limites.dart';

import 'util_aparelho.dart';

/// Sorteia centenas de sequências de ações (válidas e inválidas) e confere o
/// que tem de valer sempre. As sementes são fixas: uma falha se repete.

/// O que não pode acontecer em nenhum momento. Devolve a lista de problemas.
List<String> problemas(EstadoDemo e) {
  final p = <String>[];
  String d(Reserva r) =>
      '${r.id} ${r.maquinaId} ${r.status.name} ${dataHoraRelativa(r.inicio, e.agora)}-${hora(r.fim)}'
      '${r.cronometro == null ? '' : ' cron ${r.cronometro!.iniciadoEm}→${r.cronometro!.terminaEm}'}';
  // Quem confirma antes da hora ocupa a máquina desde a confirmação.
  DateTime desde(Reserva r) =>
      r.checkinEm != null && r.checkinEm!.isBefore(r.inicio)
      ? r.checkinEm!
      : r.inicio;
  final vivas = e.reservas.values
      .where(
        (r) =>
            r.status == StatusReserva.agendada ||
            r.status == StatusReserva.emUso,
      )
      .toList();
  for (var i = 0; i < vivas.length; i++) {
    final a = vivas[i];
    if (!a.fim.isAfter(a.inicio)) p.add('fim antes do início: ${d(a)}');
    for (var j = i + 1; j < vivas.length; j++) {
      final b = vivas[j];
      if (a.maquinaId != b.maquinaId) continue;
      if (desde(a).isBefore(b.fim) && desde(b).isBefore(a.fim)) {
        p.add('sobrepostas: ${d(a)} × ${d(b)}');
      }
      if (a.status == StatusReserva.emUso && b.status == StatusReserva.emUso) {
        p.add('dois usos ao mesmo tempo: ${d(a)} × ${d(b)}');
      }
    }
    if (a.status != StatusReserva.agendada) continue;
    final m = e.maquinas[a.maquinaId]!;
    // Quem já passou do início está no prazo de confirmar.
    if (a.inicio.isAfter(e.agora)) {
      if (e.indisponivelNoPeriodo(m, a.inicio, a.fim)) {
        p.add(
          'reserva em máquina ${m.status.name} até ${m.indisponivelAte}: ${d(a)}',
        );
      }
      final f = e.fechamentoNoPeriodo(a.inicio, a.fim);
      if (f != null) p.add('reserva com a lavanderia fechada: ${d(a)}');
    }
  }
  for (final en in e.aguardando.entries) {
    final r = e.reservas[en.value.reservaId];
    if (r == null) {
      p.add('roupa esperando sem reserva: ${en.key}');
    } else if (r.maquinaId != en.key || r.aptoId != en.value.aptoId) {
      p.add('roupa esperando na máquina errada: ${en.key} ← ${d(r)}');
    } else if (r.finalizadaEm != null) {
      p.add('roupa já retirada ainda esperando: ${d(r)}');
    }
  }
  for (final r in e.reservas.values) {
    // O ciclo acabou junto com o horário: o dono tem de ter sido avisado.
    if (r.historico.any((h) => h.contains('Horário encerrado')) &&
        !e.flags.contains('pronta:${r.id}')) {
      p.add('terminou sem avisar "roupa pronta": ${d(r)}');
    }
  }
  for (final s in e.sugestoes) {
    if (s.votos != (e.votos[s.id]?.length ?? 0)) {
      p.add('sugestão ${s.id}: ${s.votos} votos × ${e.votos[s.id]}');
    }
  }
  for (final a in e.apartamentos) {
    final nomes = [
      for (final m in e.moradores)
        if (m.aptoId == a.id && m.ativo) m.nome,
    ];
    if (nomes.join(',') != a.moradoresNomes.join(',')) {
      p.add('nomes do ${a.id}: ${a.moradoresNomes} × $nomes');
    }
  }
  for (final m in e.maquinas.values) {
    if (m.status == StatusMaquina.disponivel && m.indisponivelAte != null) {
      p.add('${m.id} disponível com previsão de volta');
    }
    if (m.status == StatusMaquina.bloqueadaHoje && m.indisponivelAte == null) {
      p.add('${m.id} bloqueada sem hora para voltar');
    }
  }
  final ids = <String>{};
  for (final id in [
    ...e.reservas.keys,
    for (final o in e.ocorrencias) o.id,
    for (final a in e.avisos) a.id,
    for (final r in e.roupas) r.id,
    for (final f in e.fechamentos) f.id,
    for (final m in e.moradores) m.id,
    ...e.maquinas.keys,
  ]) {
    if (!ids.add(id)) p.add('id repetido: $id');
  }
  return p;
}

/// O instante da próxima ação: muitas vezes em cima da hora em que algo muda
/// (início, tolerância, fim do ciclo), um segundo antes ou depois.
DateTime proximoInstante(Random r, EstadoDemo e, DateTime t) {
  final horas = [
    for (final x in e.reservas.values.where((x) => x.ativa)) ...[
      x.inicio.subtract(Duration(minutes: e.config.checkinAntesMin)),
      x.inicio,
      x.inicio.add(Duration(minutes: e.config.toleranciaMin)),
      x.fim,
      if (x.cronometro != null) x.cronometro!.terminaEm,
    ],
    for (final a in e.aguardando.values)
      a.desde.add(Duration(minutes: e.config.prazoRetiradaMin)),
    for (final f in e.fechamentos.where((f) => f.ativo)) ...[f.inicio, ?f.fim],
  ].where((h) => h.isAfter(t)).toList()..sort();
  if (horas.isNotEmpty && r.nextInt(10) < 6) {
    final h = horas[r.nextInt(min(3, horas.length))].add(
      Duration(seconds: [0, -1, 1, 30, 59, 60, -60, 200][r.nextInt(8)]),
    );
    return h.isBefore(t) ? t : h;
  }
  return t.add(switch (r.nextInt(10)) {
    < 5 => Duration(seconds: r.nextInt(50)),
    < 9 => Duration(minutes: r.nextInt(14), seconds: r.nextInt(60)),
    _ => Duration(minutes: r.nextInt(400)),
  });
}

/// Sorteia uma ação a partir do que existe no estado (e às vezes do que não
/// existe).
Acao sortear(Random r, EstadoDemo e, DateTime t) {
  T um<T>(Iterable<T> l) => l.elementAt(r.nextInt(l.length));
  bool chance(double p) => r.nextDouble() < p;
  // Muitas vezes a reserva mais próxima de agora, pedida por alguém do
  // próprio apartamento; às vezes qualquer uma, por qualquer um.
  final perto = e.reservas.values.where((x) => x.ativa).toList()
    ..sort((a, b) {
      int dist(Reserva x) => x.inicio.difference(t).inSeconds.abs();
      return dist(a).compareTo(dist(b));
    });
  final alvo = perto.isNotEmpty && chance(.8)
      ? perto[r.nextInt(min(4, perto.length))]
      : null;
  final vizinhos = e.moradores.where((m) => m.aptoId == alvo?.aptoId);
  final quem = chance(.02)
      ? 'fantasma'
      : vizinhos.isNotEmpty && chance(.9)
      ? um(vizinhos).id
      : um(e.moradores).id;
  final morador = e.moradores.where((m) => m.id == quem).firstOrNull;
  final maq = chance(.02) ? 'sumida' : um(e.maquinas.keys);
  final tipo = um(TipoMaquina.values);
  final dur = chance(.04)
      ? um([0, -5, e.config.duracaoMaxMin + 1])
      : um([
          1,
          15,
          30,
          45,
          60,
          70,
          90,
          e.config.slotMin,
          e.config.duracaoMaxMin,
        ]);
  // Quase sempre hoje e amanhã, para as reservas se encontrarem.
  final quando = t.add(
    Duration(
      minutes:
          r.nextInt(chance(.8) ? 360 : 60 * 24 * 9) - (chance(.1) ? 60 : 0),
    ),
  );
  final prontas = e.aguardando.values.where((a) => a.aptoId == morador?.aptoId);
  final res = prontas.isNotEmpty && chance(.2)
      ? um(prontas).reservaId
      : alvo?.id ?? (e.reservas.isEmpty ? 'r0' : um(e.reservas.keys));
  final origem = um(['app', 'app', 'tablet']);
  int? ms(DateTime? d) => dataParaFila(d);
  final oc = e.ocorrencias.isEmpty ? 'o0' : um(e.ocorrencias).id;
  final futuro = t.add(Duration(minutes: r.nextInt(60 * 30) + 1));

  final (String, Map<String, dynamic>) a = switch (r.nextInt(1036)) {
    < 160 => (
      'reservar',
      {
        'quem': quem,
        'inicio': ms(quando),
        'tipo': tipo.name,
        'maquinaId': chance(.5) ? null : maq,
        'origem': origem,
        'duracaoMin': chance(.2) ? null : dur,
        'programa': null,
      },
    ),
    < 220 => (
      'reservarCombo',
      {
        'quem': quem,
        'inicioLavagem': ms(quando),
        'lavadoraId': chance(.7) ? null : maq,
        'secadoraId': chance(.8) ? null : maq,
        'origem': origem,
        'duracaoLavagemMin': dur,
        'programaLavagem': 'Normal',
        'duracaoSecagemMin': chance(.5) ? null : dur,
        'programaSecagem': null,
      },
    ),
    < 310 => (
      'usarAgora',
      {
        'quem': quem,
        'maquinaId': maq,
        'duracaoMin': dur,
        'programa': null,
        'origem': origem,
      },
    ),
    < 530 => (
      'confirmarUso',
      {
        'reservaId': res,
        'quem': quem,
        'duracaoMin': dur,
        'programa': null,
        'origem': origem,
        'maquinaId': chance(.7) ? null : maq,
      },
    ),
    < 570 => (
      'ajustarCronometro',
      {
        'reservaId': res,
        'deltaMin': um([5, -5, 10, 30, 60, -200]),
      },
    ),
    < 630 => ('finalizar', {'reservaId': res, 'quem': quem}),
    < 650 => ('cancelar', {'reservaId': res, 'quem': quem}),
    < 690 => (
      'trocarMaquina',
      {'reservaId': res, 'novaMaquinaId': maq, 'quem': quem},
    ),
    < 740 => (
      'maquinaOcupada',
      {'reservaId': res, 'quem': quem, 'destinoMaquinaId': maq},
    ),
    < 760 => (
      'relatarProblemaMaquina',
      {
        'quem': chance(.1) ? null : quem,
        'maquinaId': maq,
        'categoria': um(['Não liga', 'Vazando', 'Barulho']),
        'impedeUso': chance(.5),
        'descricao': null,
        'origem': origem,
      },
    ),
    < 765 => (
      'relatarProblemaLavanderia',
      {
        'quem': quem,
        'categoria': 'Luz',
        'urgente': chance(.5),
        'descricao': 'x',
      },
    ),
    < 815 => (
      'roupaNaMaquina',
      {
        'quem': quem,
        'maquinaId': maq,
        'retirei': chance(.7),
        'local': um([null, 'balcao', 'secadora', 'outro']),
        'localTexto': um([null, 'Secadora 1', ' ']),
        'forcarAntecipada': chance(.5),
      },
    ),
    < 825 => (
      'minhaRoupaFoiRetirada',
      {
        'quem': quem,
        'maquinaId': maq,
        'ondeEncontrou': 'cesto',
        'comentario': null,
      },
    ),
    < 835 => (
      'roupaRecolhida',
      {'roupaId': e.roupas.isEmpty ? 'rt' : um(e.roupas).id, 'quem': quem},
    ),
    < 845 => (
      'darBaixaRoupa',
      {'roupaId': e.roupas.isEmpty ? 'rt' : um(e.roupas).id},
    ),
    < 850 => (
      'marcarAvisosLidos',
      {
        'ids': [if (e.avisos.isNotEmpty) um(e.avisos).id, 'a?'],
      },
    ),
    < 858 => (
      'criarSugestao',
      {
        'quem': quem,
        'titulo': um(['Ideia', ' ']),
        'descricao': '',
        'categoria': 'Outros',
      },
    ),
    < 870 => (
      'votarSugestao',
      {'id': e.sugestoes.isEmpty ? 's' : um(e.sugestoes).id, 'quem': quem},
    ),
    < 878 => (
      'responderSugestao',
      {
        'id': e.sugestoes.isEmpty ? 's' : um(e.sugestoes).id,
        'status': 'planejada',
        'resposta': um([null, 'ok']),
      },
    ),
    < 890 => ('bloquearMaquina', {'maquinaId': maq, 'motivo': 'teste'}),
    < 920 => ('liberarMaquina', {'maquinaId': maq}),
    < 932 => (
      'colocarManutencao',
      {
        'maquinaId': maq,
        'motivo': 'peça',
        'previsao': chance(.3) ? null : ms(futuro),
      },
    ),
    < 938 => ('desativarMaquina', {'maquinaId': maq}),
    < 958 => ('reativarMaquina', {'maquinaId': maq}),
    < 964 => (
      'adicionarMaquina',
      {
        'nome': um(['Lavadora 3', 'Secadora 1']),
        'tipo': tipo.name,
        'nomeCurto': null,
        'cicloMin': null,
      },
    ),
    < 976 => (
      'atualizarOcorrencia',
      {'id': oc, 'status': um(StatusOcorrencia.values).name, 'resposta': null},
    ),
    < 988 => (
      'definirAptoAtivo',
      {'aptoId': um(e.apartamentos).id, 'ativo': chance(.8)},
    ),
    < 992 => (
      'fecharLavanderia',
      {'motivo': 'Limpeza', 'ate': chance(.2) ? null : ms(futuro)},
    ),
    < 1006 => ('reabrirLavanderia', <String, dynamic>{}),
    < 1014 => (
      'programarFechamento',
      {
        'motivo': 'Dedetização',
        'inicio': ms(futuro),
        'fim': ms(futuro.add(Duration(minutes: r.nextInt(300)))),
      },
    ),
    < 1022 => (
      'cancelarFechamento',
      {'id': e.fechamentos.isEmpty ? 'f' : um(e.fechamentos).id},
    ),
    < 1030 => (
      'cancelarReservaAdmin',
      {'reservaId': res, 'motivo': 'manutenção do prédio'},
    ),
    _ => (
      'atualizarConfig',
      {
        'config': e.config
            .copyWith(
              slotMin: um([15, 30, 60, 90, 120]),
              toleranciaMin: um([5, 15, 60]),
              checkinAntesMin: um([0, 10, 60]),
              prazoRetiradaMin: um([0, 10, 120]),
            )
            .toMap(),
      },
    ),
  };
  return (t, a.$1, a.$2);
}

void main() {
  setUpAll(() => initializeDateFormatting('pt_BR'));

  const base = ConfigRegras(
    lavagensDia: 4,
    secagensDia: 4,
    lavagensSemana: 9,
    secagensSemana: 9,
  );

  /// Roda uma sequência inteira, conferindo tudo a cada passo. Devolve as
  /// ações gravadas (a fila).
  Future<(List<Acao>, Aparelho)> rodar(int semente, int n) async {
    final r = Random(semente);
    // Metade das sequências atravessa a virada do ano.
    final ancora = semente.isEven
        ? DateTime.utc(2026, 12, 31, 18, 40)
        : DateTime.utc(2026, 12, 11, 6 + r.nextInt(16), r.nextInt(60));
    final config = base.copyWith(
      slotMin: [15, 30, 60, 90, 120][semente % 5],
      antecedenciaDias: 1 + r.nextInt(8),
    );
    final a = Aparelho(ancora);
    final fila = <Acao>[
      (ancora, 'inicializar', {'definicao': condominio(config).toMap()}),
    ];
    expect(await a.aplicar(1, fila.first), isNull);
    var t = ancora;
    for (var i = 2; i <= n; i++) {
      t = proximoInstante(r, a.e, t);
      // O app aberto roda a rotina por minuto com 30 s de atraso.
      if (r.nextBool()) {
        await a.andar(
          t.subtract(const Duration(seconds: 30)).isBefore(fila.last.$1)
              ? fila.last.$1
              : t.subtract(const Duration(seconds: 30)),
        );
        final p = problemas(a.e);
        expect(
          p,
          isEmpty,
          reason: 'semente $semente, rotina antes da ação $i ($t)',
        );
      }
      final acao = sortear(r, a.e, t);
      fila.add(acao);
      final saida = await a.aplicar(i, acao);
      final onde = 'semente $semente, ação $i: $acao → $saida';
      expect(problemas(a.e), isEmpty, reason: onde);
      // Os limites valem para quem acabou de reservar.
      for (final x in [
        if (saida is Reserva && acao.$2 == 'reservar') saida,
        if (saida is (Reserva, Reserva)) ...[saida.$1, saida.$2],
        if (saida is Reserva && acao.$2 == 'usarAgora') saida,
      ]) {
        final todas = a.e.reservas.values;
        final c = a.e.config;
        expect(
          UsoLimites.doDia(todas, x.aptoId, x.tipo, x.inicio).length,
          lessThanOrEqualTo(c.limiteDia(x.tipo)),
          reason: onde,
        );
        expect(
          UsoLimites.daSemana(todas, x.aptoId, x.tipo, x.inicio).length,
          lessThanOrEqualTo(c.limiteSemana(x.tipo)),
          reason: onde,
        );
        if (acao.$2 != 'usarAgora') {
          expect(
            UsoLimites.futuras(todas, x.aptoId, t).length,
            lessThanOrEqualTo(c.futurasMax),
            reason: onde,
          );
        }
        final m = a.e.maquinas[x.maquinaId]!;
        expect(
          a.e.indisponivelNoPeriodo(
            m,
            x.inicio.isBefore(t) ? t : x.inicio,
            x.fim,
          ),
          isFalse,
          reason: onde,
        );
        expect(
          a.e.fechamentoNoPeriodo(x.inicio.isBefore(t) ? t : x.inicio, x.fim),
          isNull,
          reason: onde,
        );
      }
    }
    return (fila, a);
  }

  /// O que a tela mostra como livre tem de funcionar ao tocar.
  Future<void> conferirPromessas(Random r, Aparelho a, String onde) async {
    final foto = jsonDecode(a.foto) as Map;
    final t = a.e.agora;
    Aparelho copia() {
      final c = Aparelho(t);
      estadoDeMapa(c.e, foto);
      c.motor.estadoRestaurado();
      c.e.config = c.e.config.copyWith(
        lavagensDia: 20,
        secagensDia: 20,
        lavagensSemana: 100,
        secagensSemana: 100,
        futurasMax: 50,
      );
      for (var i = 0; i < c.e.apartamentos.length; i++) {
        c.e.apartamentos[i] = c.e.apartamentos[i].copyWith(ativo: true);
      }
      return c;
    }

    final quem = a.e.moradores.first.id;
    for (final tipo in TipoMaquina.values) {
      for (var d = 0; d < 2; d++) {
        final dia = inicioDoDia(t).add(Duration(days: d));
        for (final s in await a.motor.grade(dia, tipo).first) {
          if (!s.inicio.isAfter(t) ||
              s.inicio.difference(t).inDays >= a.e.config.antecedenciaDias ||
              r.nextInt(6) != 0) {
            continue;
          }
          for (final m in s.maquinas) {
            final saida = await copia().aplicar(999, (
              t,
              'reservar',
              {
                'quem': quem,
                'inicio': dataParaFila(s.inicio),
                'tipo': tipo.name,
                'maquinaId': m.maquinaId,
                'origem': 'app',
              },
            ));
            expect(
              saida is Reserva,
              m.livre,
              reason:
                  '$onde: ${m.nome} às ${s.inicio} aparece '
                  '${m.livre ? 'livre' : 'ocupada'} e reservar deu $saida',
            );
          }
        }
      }
    }
    final fechada = a.e.fechamentoNoPeriodo(
      t,
      t.add(const Duration(minutes: 1)),
    );
    for (final m in await a.motor.maquinas().first) {
      final ini = a.e.inicioDoSlot(t);
      final livre =
          fechada == null &&
          m.status == StatusMaquina.disponivel &&
          (m.situacao == SituacaoMaquina.livre ||
              m.situacao == SituacaoMaquina.reservada) &&
          a.e.ocupante(m.id, ini, ini.add(a.e.slot)) == null;
      final saida = await copia().aplicar(999, (
        t,
        'usarAgora',
        {'quem': quem, 'maquinaId': m.id, 'duracaoMin': 1, 'origem': 'app'},
      ));
      expect(
        saida is Reserva,
        livre,
        reason: '$onde: ${m.nome} ${m.status.name}/${m.situacao.name} → $saida',
      );
      // "2 livres agora, com tempo para o ciclo": o ciclo inteiro cabe.
      final ciclo = [15, 30, 45, 70, 120][r.nextInt(5)];
      if (m.status == StatusMaquina.disponivel &&
          m.situacao == SituacaoMaquina.livre &&
          !m.fechada &&
          m.livreDireto(t.add(Duration(minutes: ciclo)))) {
        final inteiro = await copia().aplicar(999, (
          t,
          'usarAgora',
          {
            'quem': quem,
            'maquinaId': m.id,
            'duracaoMin': ciclo,
            'origem': 'app',
          },
        ));
        expect(
          inteiro,
          isA<Reserva>(),
          reason: '$onde: ${m.nome} por $ciclo min → $inteiro',
        );
      }
    }
  }

  for (var lote = 0; lote < 10; lote++) {
    test('sequências sorteadas, lote ${lote + 1}', () async {
      for (var s = lote * 30; s < (lote + 1) * 30; s++) {
        final (fila, vivo) = await rodar(s, 90);
        await conferirPromessas(Random(s), vivo, 'semente $s');
        final fim = fila.last.$1.add(const Duration(hours: 5));

        // Aparelho novo: a fila inteira de uma vez, sem rotina no meio.
        final novo = Aparelho(fila.first.$1);
        // Aparelho com foto: estado até o corte, ida e volta, e o resto.
        final corte = 2 + s % (fila.length - 2);
        Aparelho? comFoto;
        // Aparelho sem internet, ou com a hora adiantada: a rotina por minuto
        // passa na frente das ações que só chegam depois.
        final adiantado = Aparelho(fila.first.$1);
        final aplicador = AplicadorFila(adiantado.motor);
        final sorte = Random(s);
        for (var i = 1; i <= fila.length; i++) {
          await novo.aplicar(i, fila[i - 1]);
          await comFoto?.aplicar(i, fila[i - 1]);
          final (t, tipo, dados) = fila[i - 1];
          if (sorte.nextInt(3) == 0) {
            await adiantado.andar(t.add(Duration(minutes: sorte.nextInt(200))));
          }
          adiantado.relogio.fixo = t;
          try {
            await aplicador.aplicar(
              i,
              t,
              tipo,
              jsonDecode(jsonEncode(comVersaoDasRegras(dados))) as Map<String, dynamic>,
            );
          } on AppErro catch (_) {}
          aplicador.guardarBase();
          if (i == corte) {
            comFoto = Aparelho(fila.first.$1);
            estadoDeMapa(comFoto.e, jsonDecode(novo.foto) as Map);
            expect(
              comFoto.foto,
              novo.foto,
              reason: 'semente $s: foto ida e volta',
            );
            comFoto.motor.estadoRestaurado();
          }
        }
        for (final x in [vivo, novo, comFoto!, adiantado]) {
          await x.andar(fim);
        }
        expect(novo.foto, vivo.foto, reason: 'semente $s: fila do zero');
        expect(comFoto.foto, vivo.foto, reason: 'semente $s: foto + resto');
        expect(adiantado.foto, vivo.foto, reason: 'semente $s: adiantado');

        // As consultas das telas não quebram em nenhum estado.
        for (final tipo in TipoMaquina.values) {
          for (var d = -1; d < 9; d++) {
            final g = await vivo.motor
                .grade(inicioDoDia(fim).add(Duration(days: d)), tipo)
                .first;
            for (final x in g) {
              expect(x.livres, inInclusiveRange(0, x.total));
            }
          }
        }
        final est = await vivo.motor.estatisticas();
        expect(est.ocupacaoHoje ?? 0, inInclusiveRange(0, 1));
        expect(est.taxaComparecimento30d ?? 0, inInclusiveRange(0, 1));
      }
    });
  }

  // Quem grava direto na fila, fora do app, manda o que quiser. O estado de
  // todos não pode estragar: cada ação ou vale, ou é recusada com AppErro.
  test('ações com campos trocados, faltando ou absurdos', () async {
    final r = Random(7);
    final lixo = <Object?>[
      null, true, 0, -1, 1e15, 45.7, '', ' ', 'x' * 500, 'lav1', 'mq1.1',
      'app',
      'lavadora',
      'resolvida',
      <Object?>[],
      <Object?>[1, null],
      <String, Object?>{'a': 1}, //
    ];
    for (var s = 0; s < 40; s++) {
      final (fila, a) = await rodar(s, 40);
      var t = fila.last.$1;
      for (var i = 0; i < 60; i++) {
        t = t.add(const Duration(seconds: 20));
        final (_, tipo, dados) = fila[1 + r.nextInt(fila.length - 1)];
        final campos = dados.keys.toList();
        final ruim = {...dados};
        for (final c in campos) {
          if (r.nextInt(3) == 0) ruim[c] = lixo[r.nextInt(lixo.length)];
          if (r.nextInt(12) == 0) ruim.remove(c);
        }
        // Só AppErro é aceitável (`aplicar` deixa passar o resto).
        await a.aplicar(1000 + i, (t, tipo, ruim));
        expect(problemas(a.e), isEmpty, reason: 'semente $s: $tipo $ruim');
      }
      final copia = Aparelho(t);
      estadoDeMapa(copia.e, jsonDecode(a.foto) as Map);
      expect(copia.foto, a.foto, reason: 'semente $s');
    }
  });
}
