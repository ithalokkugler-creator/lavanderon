import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:lavanderon/app/aviso_roupa.dart';
import 'package:lavanderon/core/agenda_ics.dart';
import 'package:lavanderon/core/csv.dart';
import 'package:lavanderon/core/texto.dart';
import 'package:lavanderon/data/demo/demo_lavanderon_repository.dart';
import 'package:lavanderon/domain/agenda_reserva.dart';
import 'package:lavanderon/domain/exportar.dart';
import 'package:lavanderon/domain/models/models.dart';
import 'package:lavanderon/domain/uso_limites.dart';
import 'package:lavanderon/ui/telas/morador/conduta_tela.dart';
import 'package:lavanderon/ui/telas/sindico/folha_qr.dart';
import 'package:lavanderon/ui/telas/sindico/sindico_exportar.dart';
import 'package:lavanderon/ui/telas/sindico/sindico_maquinas.dart';
import 'package:lavanderon/ui/telas/sindico/sindico_qr.dart';
import 'package:lavanderon/ui/telas/sindico/suporte.dart';
import 'package:lavanderon/ui/widgets/maquina_widgets.dart';

import 'util_demo.dart';

/// As contas e os arquivos por trás das funções novas da auditoria
/// (N3 a N17) e dos médios. As telas ficam em `telas_novas_test.dart`.
void main() {
  setUpAll(() => initializeDateFormatting('pt_BR'));

  Reserva reserva({
    String id = 'r1',
    String apto = '302',
    String quem = 'Maria',
    TipoMaquina tipo = TipoMaquina.lavadora,
    String nome = 'Lavadora 4',
    DateTime? inicio,
    StatusReserva status = StatusReserva.agendada,
    Cronometro? cronometro,
    String? comboId,
    String? motivo,
  }) {
    final ini = inicio ?? DateTime(2026, 11, 26, 19);
    return Reserva(
      id: id,
      maquinaId: 'lav4',
      maquinaNome: nome,
      tipo: tipo,
      aptoId: apto,
      criadaPorNome: quem,
      inicio: ini,
      fim: ini.add(const Duration(hours: 1)),
      status: status,
      cronometro: cronometro,
      comboId: comboId,
      motivoCancelamento: motivo,
    );
  }

  group('plurais (seção 4)', () {
    test('um no singular, o resto no plural', () {
      expect(qtd(1, 'falta'), '1 falta');
      expect(qtd(2, 'falta'), '2 faltas');
      expect(qtd(0, 'falta'), '0 faltas');
    });

    test('plural que não é só um "s" a mais', () {
      expect(qtd(1, 'lavagem', 'lavagens'), '1 lavagem');
      expect(qtd(4, 'lavagem', 'lavagens'), '4 lavagens');
      expect(qtd(1, 'linha não entrou', 'linhas não entraram'), '1 linha não entrou');
      expect(qtd(3, 'reserva será cancelada', 'reservas serão canceladas'), '3 reservas serão canceladas');
    });

    test('resumo das máquinas cadastradas', () {
      Maquina m(String id, TipoMaquina t, [StatusMaquina s = StatusMaquina.disponivel]) =>
          Maquina(id: id, nome: id, nomeCurto: id, tipo: t, ordem: 1, status: s, situacao: SituacaoMaquina.livre, cicloMin: 60);
      expect(resumoMaquinas([m('a', TipoMaquina.lavadora), m('b', TipoMaquina.secadora)]), '1 lavadora e 1 secadora');
      expect(resumoMaquinas([m('a', TipoMaquina.lavadora), m('b', TipoMaquina.lavadora), m('c', TipoMaquina.lavadora, StatusMaquina.desativada)]),
          '2 lavadoras · 1 desativada');
    });
  });

  group('N4: arquivo da agenda', () {
    const vision = InfoCondominio(nome: 'Condomínio Vision; Torre A, bloco 2', nomeCurto: 'Vision');
    List<String> linhas(String ics) => ics.replaceAll('\r\n ', '').split('\r\n');

    test('CRLF, UID, DTSTAMP, horário em UTC e lembrete antes do início', () {
      // Na nuvem a data guarda a hora de parede (19:00 em São Paulo).
      final r = reserva(inicio: DateTime.utc(2026, 11, 26, 19));
      final ics = agendaDasReservas([r], condoId: 'vision', condominio: vision, config: const ConfigRegras(), criadoEm: DateTime.utc(2026, 11, 26, 18, 40));
      expect(ics.replaceAll('\r\n', ''), isNot(contains('\n')), reason: 'toda quebra de linha é CRLF');
      expect(ics, endsWith('END:VCALENDAR\r\n'));
      final l = linhas(ics);
      expect(l, containsAll([
        'BEGIN:VCALENDAR',
        'VERSION:2.0',
        'UID:r1.vision@ciclocerto',
        'DTSTAMP:20261126T214000Z',
        'DTSTART:20261126T220000Z',
        'DTEND:20261126T230000Z',
        'SUMMARY:Lavar roupa: Lavadora 4',
        'BEGIN:VALARM',
        'TRIGGER:-PT15M',
        'END:VALARM',
      ]));
    });

    test('vírgula, ponto e vírgula, barra e quebra de linha com escape', () {
      final ics = gerarIcs([
        EventoAgenda(uid: 'x', inicio: DateTime.utc(2026), fim: DateTime.utc(2026), titulo: 'a,b;c\\d\ne'),
      ], criadoEm: DateTime.utc(2026));
      expect(linhas(ics), contains(r'SUMMARY:a\,b\;c\\d\ne'));
    });

    test('nenhuma linha passa de 75 bytes e o acento não se parte', () {
      final ics = agendaDasReservas([reserva()], condoId: 'v', condominio: vision, config: const ConfigRegras(), criadoEm: DateTime(2026));
      for (final l in ics.split('\r\n')) {
        expect(utf8.encode(l).length, lessThanOrEqualTo(75));
      }
      expect(linhas(ics), contains(r'LOCATION:Lavanderia\, Condomínio Vision\; Torre A\, bloco 2'));
    });

    test('fuso de outro condomínio (Manaus, UTC-4)', () {
      expect(instanteReal(DateTime.utc(2026, 11, 26, 22), -240), DateTime.utc(2026, 11, 27, 2));
    });

    test('combo leva os dois eventos, na ordem, com o mesmo arquivo', () {
      final lava = reserva(id: 'a', comboId: 'c1');
      final seca = reserva(id: 'b', comboId: 'c1', tipo: TipoMaquina.secadora, nome: 'Secadora 1', inicio: DateTime(2026, 11, 26, 20));
      final cancelada = reserva(id: 'x', comboId: 'c1', status: StatusReserva.cancelada);
      final outra = reserva(id: 'z', comboId: 'c2');
      final par = reservaComPar(seca, [outra, cancelada, seca, lava]);
      expect([for (final r in par) r.id], ['a', 'b']);
      final ics = agendaDasReservas(par, condoId: 'v', condominio: vision, config: const ConfigRegras(), criadoEm: DateTime(2026));
      expect('BEGIN:VEVENT'.allMatches(ics).length, 2);
      expect(ics, contains('SUMMARY:Secar roupa: Secadora 1'));
    });

    test('lembrete de retirar toca na hora em que o ciclo termina', () {
      final r = reserva(
        status: StatusReserva.emUso,
        cronometro: Cronometro(duracaoMin: 45, iniciadoEm: DateTime.utc(2026, 11, 26, 19), terminaEm: DateTime.utc(2026, 11, 26, 19, 45)),
      );
      final l = linhas(agendaDaRetirada(r, condoId: 'v', condominio: vision, criadoEm: DateTime.utc(2026, 11, 26, 19)));
      expect(l, containsAll(['DTSTART:20261126T224500Z', 'TRIGGER:PT0M', 'UID:r1.retirar.v@ciclocerto']));
    });
  });

  group('N6: planilha', () {
    test('BOM, ponto e vírgula e CRLF', () {
      final csv = gerarCsv(['Ap', 'Nome'], [
        ['302', 'João'],
      ]);
      expect(utf8.encode(csv).take(3), [0xEF, 0xBB, 0xBF]);
      expect(csv.substring(1), 'Ap;Nome\r\n302;João\r\n');
    });

    test('texto que viraria fórmula vira só texto', () {
      for (final mau in ['=1+1', '+55', '-2', '@SUM(A1)', ' =HYPERLINK("x")', '\t=1']) {
        expect(celulaCsv(mau).replaceAll('"', ''), startsWith("'"), reason: mau);
      }
      expect(celulaCsv('Ap 302'), 'Ap 302');
      expect(celulaCsv(-3), '-3', reason: 'número de verdade continua número');
    });

    test('aspas, ponto e vírgula e quebra de linha ficam dentro da célula', () {
      expect(celulaCsv('disse "oi"; saiu'), '"disse ""oi""; saiu"');
      expect(celulaCsv('a\nb'), '"a\nb"');
      expect(celulaCsv(null), '');
      expect(celulaCsv(1.5), '1,5');
    });

    test('uma linha por reserva, em ordem, com a situação escrita', () {
      final csv = csvReservas([
        reserva(id: 'b', inicio: DateTime(2026, 11, 27, 8), status: StatusReserva.cancelada, motivo: '=cmd'),
        reserva(id: 'a', status: StatusReserva.naoCompareceu),
      ]);
      final l = csv.substring(1).trim().split('\r\n');
      expect(l, hasLength(3));
      expect(l[0], startsWith('Data;Início;Fim;Apartamento'));
      expect(l[1], startsWith('26/11/2026;19:00;20:00;302;Maria;Lavadora 4;Lavadora;Não compareceu'));
      expect(l[2], allOf(contains('Cancelada'), endsWith(";'=cmd")));
    });

    test('período: pega todos os dias, sem repetir nem sair dele', () async {
      final repo = novoRepo();
      addTearDown(repo.dispose);
      final lista = await reservasDoPeriodo(repo, emDias(0, 0), emDias(2, 0));
      expect(lista, isNotEmpty);
      expect({for (final r in lista) r.id}.length, lista.length);
      expect(lista.every((r) => !r.inicio.isBefore(emDias(0, 0)) && r.inicio.isBefore(emDias(3, 0))), isTrue);
      expect(lista.any((r) => r.inicio.isAfter(emDias(1, 0))), isTrue);
      expect(nomeArquivoReservas('vision', emDias(0, 0), emDias(2, 0)), 'reservas-vision-2026-11-26-a-2026-11-28.csv');
    });
  });

  group('N5: roupa pronta', () {
    const maria = Morador(id: 'm302a', aptoId: '302', nome: 'Maria');
    final fim = DateTime(2026, 11, 26, 19, 45);
    Reserva emUso({String apto = '302', String quem = 'Maria'}) => reserva(
        apto: apto, quem: quem, status: StatusReserva.emUso, cronometro: Cronometro(duracaoMin: 45, iniciadoEm: DateTime(2026, 11, 26, 19), terminaEm: fim));

    List<Reserva> avisar(Reserva r, {DateTime? agora, Set<String>? vistas, Set<String> ja = const {}}) =>
        roupasProntasParaAvisar([r], maria, agora ?? fim, vistasEmUso: vistas ?? {chaveAvisoRoupa(r)}, jaAvisadas: ja);

    test('avisa quando o ciclo da própria pessoa termina', () {
      expect(avisar(emUso(), agora: fim.subtract(const Duration(seconds: 1))), isEmpty);
      expect(avisar(emUso()), hasLength(1));
    });

    test('não repete, não avisa roupa de outra pessoa nem de ontem', () {
      expect(avisar(emUso(), ja: {chaveAvisoRoupa(emUso())}), isEmpty);
      expect(avisar(emUso(apto: '410')), isEmpty);
      expect(avisar(emUso(quem: 'João')), isEmpty, reason: 'outra pessoa do mesmo apartamento');
      expect(avisar(emUso(), vistas: {}), isEmpty, reason: 'já estava pronta quando o app abriu');
      expect(avisar(emUso().copyWith(status: StatusReserva.concluida)), isEmpty);
    });

    test('mais tempo no cronômetro vale um aviso novo', () {
      final r = emUso();
      final mais = r.copyWith(cronometro: r.cronometro!.copyWith(terminaEm: fim.add(const Duration(minutes: 10))));
      expect(avisar(mais, ja: {chaveAvisoRoupa(r)}), isEmpty, reason: 'ainda batendo');
      expect(avisar(mais, ja: {chaveAvisoRoupa(r)}, agora: fim.add(const Duration(minutes: 10))), hasLength(1));
    });
  });

  group('N12: folha de QR', () {
    test('um cartão por máquina, seis por folha, sem HTML solto', () {
      final html = folhaQrHtml(
        condominio: 'Vision <script>',
        linkGeral: 'https://exemplo.test/c/vision/abc',
        maquinas: [for (var i = 1; i <= 7; i++) (nome: 'Lavadora $i', link: 'https://exemplo.test/c/vision/abc#/m/maquina/l$i')],
      );
      expect('class="cartao"'.allMatches(html).length, 7);
      expect('class="grade"'.allMatches(html).length, 2);
      expect('<svg'.allMatches(html).length, 8);
      expect(html, isNot(contains('Vision <script>')));
      expect(html, contains('exemplo.test/c/vision/abc'));
    });

    test('o link abre a máquina certa do condomínio certo', () {
      expect(linkDaMaquina('https://exemplo.test/?c=vision&k=abc', 'lav4'), 'https://exemplo.test/?c=vision&k=abc#/m/maquina/lav4');
    });
  });

  group('N13: mesmo cálculo do motor', () {
    test('o número mostrado sobe e barra junto com o limite', () async {
      final repo = novoRepo();
      addTearDown(repo.dispose);
      final eu = await repo.moradorDe('612');
      final cfg = await repo.config().first;
      Future<int> dia() async => UsoLimites.doDia(await repo.reservasDoApto(eu.aptoId).first, eu.aptoId, TipoMaquina.lavadora, emDias(3, 12)).length;
      final antes = await dia();
      for (var i = antes; i < cfg.lavagensDia; i++) {
        final livre = (await repo.grade(emDias(3, 12), TipoMaquina.lavadora).first).where((s) => s.maquinas.any((m) => m.livre)).elementAt(i * 3);
        await repo.reservar(tipo: TipoMaquina.lavadora, maquinaId: livre.maquinas.firstWhere((m) => m.livre).maquinaId, inicio: livre.inicio, quem: eu);
        expect(await dia(), i + 1);
      }
      final livre = (await repo.grade(emDias(3, 12), TipoMaquina.lavadora).first).lastWhere((s) => s.maquinas.any((m) => m.livre));
      await expectLater(repo.reservar(tipo: TipoMaquina.lavadora, maquinaId: livre.maquinas.firstWhere((m) => m.livre).maquinaId, inicio: livre.inicio, quem: eu), erro('LIMITE'));
    });

    test('cancelada e falta não contam; semana vai de segunda a domingo', () {
      final qui = DateTime(2026, 11, 26, 10);
      final lista = [
        reserva(id: '1', inicio: qui),
        reserva(id: '2', inicio: qui, status: StatusReserva.cancelada),
        reserva(id: '3', inicio: qui, status: StatusReserva.naoCompareceu),
        reserva(id: '4', inicio: DateTime(2026, 11, 23, 7), status: StatusReserva.concluida),
        reserva(id: '5', inicio: DateTime(2026, 11, 29, 22)),
        reserva(id: '6', inicio: DateTime(2026, 11, 30, 7)),
        reserva(id: '7', inicio: DateTime(2026, 11, 22, 22), status: StatusReserva.concluida),
      ];
      expect([for (final r in UsoLimites.doDia(lista, '302', TipoMaquina.lavadora, qui)) r.id], ['1']);
      expect([for (final r in UsoLimites.daSemana(lista, '302', TipoMaquina.lavadora, qui)) r.id], ['1', '4', '5']);
    });
  });

  group('N14: o que é meu se destaca', () {
    Maquina m(SituacaoMaquina s, {String? apto, String? proximo, bool deOutro = false}) => Maquina(
        id: 'lav1', nome: 'Lavadora 1', nomeCurto: 'L1', tipo: TipoMaquina.lavadora, ordem: 1, status: StatusMaquina.disponivel, situacao: s,
        cicloMin: 60, aptoAtual: apto, proximaReservaApto: proximo, proximaReservaInicio: hoje(19), roupaDeOutroMorador: deOutro);

    test('reserva, uso e roupa pronta', () {
      final r = visualMaquina(m(SituacaoMaquina.reservada, proximo: '302'), inicioTeste, meuApto: '302');
      expect((r.rotulo, r.minha), ('Sua reserva', true));
      expect(r.detalhe, contains('Você'));
      expect(visualMaquina(m(SituacaoMaquina.emUso, apto: '302'), inicioTeste, meuApto: '302').rotulo, 'Em uso por você');
      expect(visualMaquina(m(SituacaoMaquina.aguardandoRetirada, apto: '302'), inicioTeste, meuApto: '302').rotulo, 'Sua roupa pronta');
    });

    test('de outra pessoa continua igual', () {
      final r = visualMaquina(m(SituacaoMaquina.reservada, proximo: '410'), inicioTeste, meuApto: '302');
      expect((r.rotulo, r.minha), ('Reservada', false));
      expect(r.detalhe, contains('Ap 410'));
      expect(visualMaquina(m(SituacaoMaquina.emUso, apto: '302', deOutro: true), inicioTeste, meuApto: '302').minha, isFalse);
    });
  });

  test('N10: a frase do aviso não entrega quem relatou', () {
    for (final t in TipoOcorrencia.values) {
      final o = Ocorrencia(id: 'o', tipo: t, categoria: 'Roupa retirada (relato do dono)', relatorNome: 'Carlos', relatorApto: '410', descricao: 'Sou do 410', criadaEm: inicioTeste);
      expect(oQueHouve(o), allOf(isNot(contains('relato')), isNot(contains('410')), isNot(contains('Carlos'))));
    }
  });

  test('N17: telefone do suporte vira link do WhatsApp', () {
    expect(linkWhatsApp('(11) 90000-0000'), 'https://wa.me/5511900000000');
    expect(linkWhatsApp('+55 41 3333-4444'), 'https://wa.me/554133334444');
    expect(linkWhatsApp('ramal 12'), isNull);
  });

  group('M4 e M8', () {
    test('um ciclo padrão só: "Normal" ou, sem ele, o do meio', () {
      expect(programaPadraoDe(const [Programa('Rápido', 30), Programa('normal ', 45), Programa('Pesado', 60)])!.minutos, 45);
      expect(programaPadraoDe(const [Programa('A', 20), Programa('B', 40), Programa('C', 60)])!.nome, 'B');
      expect(programaPadraoDe(const []), isNull);
    });

    test('sem nenhuma reserva não há taxa nem ocupação inventada', () async {
      final repo = DemoLavanderonRepository(
        autoTick: false,
        definicao: const DefinicaoCondominio(nome: 'Vazio', nomeCurto: 'Vazio', apartamentos: [Apartamento(id: '101', andar: 1)], maquinas: []),
      );
      addTearDown(repo.dispose);
      final e = await repo.estatisticas();
      expect(e.ocupacaoHoje, isNull, reason: 'sem máquina não há o que ocupar');
      expect(e.taxaComparecimento30d, isNull);
    });

    test('com uso, a ocupação é dos horários e fica entre 0 e 1', () async {
      final repo = novoRepo();
      addTearDown(repo.dispose);
      final e = await repo.estatisticas();
      expect(e.ocupacaoHoje, inInclusiveRange(0, 1));
      expect(e.taxaComparecimento30d, inInclusiveRange(0, 1));
    });
  });
}
