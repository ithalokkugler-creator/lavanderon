import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lavanderon/data/demo/demo_lavanderon_repository.dart';
import 'package:lavanderon/data/demo/demo_plataforma_repository.dart';
import 'package:lavanderon/data/demo/plataforma_comum.dart';
import 'package:lavanderon/data/demo/relogio_demo.dart';
import 'package:lavanderon/data/demo/seed_definicao.dart';
import 'package:lavanderon/domain/models/models.dart';

import 'util_demo.dart';

DemoPlataformaRepository novaPlataforma() => DemoPlataformaRepository(
      fabrica: (d) => DemoLavanderonRepository(
        relogio: RelogioDemo(
          agoraReal: () => DateTime(2026, 1, 1),
          inicioSimulado: inicioTeste,
        ),
        autoTick: false,
        definicao: d,
      ),
      agora: () => inicioTeste,
    );

CondoAberto aberto(DemoPlataformaRepository p, String id) {
  final m = p.motor(id) as DemoLavanderonRepository;
  return (id: id, motor: m, estado: m.estado);
}

Future<ResumoCondominio> resumo(DemoPlataformaRepository p, String id) async =>
    (await p.condominios().first).firstWhere((c) => c.id == id);

void main() {
  group('plataforma em memória (1.1)', () {
    test('três condomínios de exemplo, um suspenso', () async {
      final p = novaPlataforma();
      final lista = await p.condominios().first;
      expect(lista.map((c) => c.id), containsAll(['vision', 'aurora', 'jardins']));
      expect((await resumo(p, 'jardins')).suspenso, isTrue);
      expect((await resumo(p, 'aurora')).apartamentos, 64);
      expect((await resumo(p, 'aurora')).personalizadas, contains('toleranciaMin'));
      expect((await resumo(p, 'vision')).demonstracao, isTrue);
    });

    test('criar condomínio: código único e convite do síndico', () async {
      final p = novaPlataforma();
      final d = definicaoNova(
        nome: 'Residencial Sol',
        nomeCurto: 'Sol',
        apartamentos: gerarApartamentos(andarDe: 1, andarAte: 3, finalDe: 1, finalAte: 2),
        maquinas: gerarMaquinas(lavadoras: 1, secadoras: 1),
        agora: inicioTeste,
      );
      final id = await p.criarCondominio(NovoCondominio(
        codigo: 'sol',
        definicao: d,
        sindico: const NovoConvite(email: 'Ana@Exemplo.com ', nome: 'Ana', papel: 'sindico'),
      ));
      expect(id, 'sol');
      final r = await resumo(p, 'sol');
      expect(r.apartamentos, 6);
      expect(r.convitesPendentes, 1);
      expect((await p.motor('sol').condominio().first).nome, 'Residencial Sol');
      await expectLater(p.criarCondominio(NovoCondominio(codigo: 'sol', definicao: d)), erro('JA_EXISTE'));
      await expectLater(p.criarCondominio(NovoCondominio(codigo: 'X', definicao: d)), erro('NAO_PERMITIDO'));
      expect((await p.auditoria(condoId: 'sol').first).map((a) => a.acao),
          containsAll(['condominio.criar', 'equipe.convidar']));
    });

    test('convite: e-mail precisa bater e vale uma vez', () async {
      final p = novaPlataforma();
      final link = await p.convidar('aurora',
          const NovoConvite(email: 'joao@exemplo.com', nome: 'João', papel: 'subsindico'));
      final token = link.split('/').last;
      await expectLater(p.aceitarConvite('aurora', token, email: 'outro@exemplo.com'),
          erro('CONVITE_INVALIDO'));
      final m = await p.aceitarConvite('aurora', token, email: 'JOAO@exemplo.com');
      expect(m.permissoes, Permissoes.subsindico);
      await expectLater(p.aceitarConvite('aurora', token, email: 'joao@exemplo.com'),
          erro('CONVITE_INVALIDO'));
    });

    test('síndico não dá o que não tem nem mexe em si mesmo', () async {
      final p = novaPlataforma();
      const zelador = MembroEquipe(uid: 'u-z', nome: 'Zé', papel: 'zelador', permissoes: Permissoes.zelador);
      const sindico = MembroEquipe(uid: 'u-lucia', nome: 'Lúcia', papel: 'sindico', permissoes: Permissoes.sindico);
      await expectLater(
          p.convidar('aurora', const NovoConvite(email: 'a@b.com', nome: 'A', papel: 'zelador'), por: zelador),
          erro('SEM_PERMISSAO'));
      await expectLater(
          p.convidar('aurora',
              const NovoConvite(email: 'a@b.com', nome: 'A', papel: 'sindico', escolhidas: {Permissoes.estruturaEditar}),
              por: sindico),
          erro('SEM_PERMISSAO'));
      await p.convidar('aurora', const NovoConvite(email: 'a@b.com', nome: 'A', papel: 'zelador'), por: sindico);
      await expectLater(p.atualizarMembro('aurora', 'u-lucia', ativo: false, por: sindico), erro('SEM_PERMISSAO'));
      expect(problemaNaConcessao(sindico, Permissoes.zelador), isNull);
    });

    test('suspender e reativar pela plataforma', () async {
      final p = novaPlataforma();
      final previsto = await p.impactoSuspensao('vision');
      final n = await p.mudarSituacao('vision', SituacaoCondominio.suspenso, mensagem: 'Pagamento pendente');
      expect(n, previsto);
      expect((await resumo(p, 'vision')).mensagemSuspensao, 'Pagamento pendente');
      await p.mudarSituacao('vision', SituacaoCondominio.ativo);
      expect((await resumo(p, 'vision')).suspenso, isFalse);
    });
  });

  group('tarefas em massa (1.6)', () {
    test('regra só onde usa o padrão: prévia, executar e desfazer', () async {
      final p = novaPlataforma();
      const pedido = PedidoTarefa(
          tipo: TipoTarefa.regra, campo: 'toleranciaMin', valor: 25, escopo: EscopoTarefa.padrao);
      final previa = await p.prever(pedido);
      SituacaoItem de(String id) => previa.itens.firstWhere((i) => i.condoId == id).situacao;
      expect(de('vision'), SituacaoItem.muda);
      expect(de('aurora'), SituacaoItem.mantem); // a síndica escolheu 20
      expect(de('jardins'), SituacaoItem.fora); // suspenso
      expect(previa.mudam, 1);

      final id = await p.executar(pedido);
      final t = await p.acompanhar(id).first;
      expect(t.aplicados, 1);
      expect((await p.motor('vision').config().first).toleranciaMin, 25);
      expect((await p.motor('aurora').config().first).toleranciaMin, 20);

      await p.desfazer(id);
      expect((await p.motor('vision').config().first).toleranciaMin, 15);
      expect((await p.acompanhar(id).first).andamento, AndamentoTarefa.desfeita);
    });

    test('desfazer não pisa em quem mudou depois', () async {
      final p = novaPlataforma();
      final id = await p.executar(const PedidoTarefa(
          tipo: TipoTarefa.regra, campo: 'lavagensDia', valor: 3, escopo: EscopoTarefa.todos));
      final cfg = await p.motor('aurora').config().first;
      await p.motor('aurora').atualizarConfig(cfg.copyWith(lavagensDia: 4));
      await p.desfazer(id);
      expect((await p.motor('aurora').config().first).lavagensDia, 4);
      expect((await p.motor('vision').config().first).lavagensDia, 2);
    });

    test('sem o valor de antes, desfazer mantém a regra (não quebra)', () async {
      final p = novaPlataforma();
      const pedido = PedidoTarefa(
          tipo: TipoTarefa.regra, campo: 'lavagensDia', valor: 3, escopo: EscopoTarefa.todos);
      final id = await p.executar(pedido);
      final t = await p.acompanhar(id).first;
      // Como se a gravação do "antes" tivesse se perdido.
      final itens = await desfazerItens(t, const {}, (c) => aberto(p, c));
      expect(itens.where((i) => i.aplicado), isNotEmpty);
      expect(itens.every((i) => i.situacao != SituacaoItem.erro), isTrue);
      expect((await p.motor('vision').config().first).lavagensDia, 3);
    });

    test('um condomínio com erro não para os outros', () async {
      final p = novaPlataforma();
      const pedido = PedidoTarefa(
          tipo: TipoTarefa.regra, campo: 'lavagensDia', valor: 3, escopo: EscopoTarefa.todos);
      final previa = (await p.prever(pedido)).itens;
      final r = await executarTarefa(pedido, previa, (c) {
        if (c == 'aurora') throw StateError('fila fora do ar');
        return aberto(p, c);
      });
      SituacaoItem de(String id) => r.itens.firstWhere((i) => i.condoId == id).situacao;
      expect(de('aurora'), SituacaoItem.erro);
      expect(r.itens.firstWhere((i) => i.condoId == 'vision').aplicado, isTrue);
    });

    test('faixa em massa e comunicado nos escolhidos', () async {
      final p = novaPlataforma();
      await p.executar(const PedidoTarefa(
          tipo: TipoTarefa.trava,
          campo: 'lavagensSemana',
          faixa: FaixaRegra(1, 20),
          escopo: EscopoTarefa.todos));
      expect((await p.motor('aurora').condominio().first).travas.de('lavagensSemana')?.max, 20);

      final antes = (await p.motor('aurora').noticias().first).length;
      await p.executar(const PedidoTarefa(
          tipo: TipoTarefa.comunicado,
          titulo: 'Novidade',
          corpo: 'Texto',
          escopo: EscopoTarefa.selecionados,
          condominios: {'aurora'}));
      expect((await p.motor('aurora').noticias().first).length, antes + 1);
      await expectLater(
          p.prever(const PedidoTarefa(tipo: TipoTarefa.regra, campo: 'toleranciaMin', valor: 999)),
          erro('NAO_PERMITIDO'));
    });
  });

  test('sugerir e validar código', () {
    expect(sugerirCodigo('Residencial Águas Claras'), 'residencial-aguas-claras');
    expect(codigoValido('aurora'), isTrue);
    expect(codigoValido('a'), isFalse);
    expect(codigoValido('Aurora'), isFalse);
  });

  // Sem internet, uma gravação direta espera a rede sem dar erro nenhum: a
  // janela ficava girando. `_gravando` confere o servidor antes.
  test('na nuvem, quem grava direto confere a internet antes', () {
    final fonte = File('lib/data/nuvem/firestore_plataforma_repository.dart')
        .readAsStringSync()
        .replaceAll('\r\n', '\n');
    final semConferir = [
      for (final bloco in fonte.split('\n  @override\n').skip(1))
        if (bloco.contains('_tentar(() async {') &&
            RegExp(r'\.(update|set|delete)\(|\.commit\(\)').hasMatch(bloco))
          RegExp(r'(\w+)\(').firstMatch(bloco)!.group(1)!,
    ];
    // Estes já falam com o servidor antes de gravar: leem um documento que o
    // aparelho ainda não tem, ou passam primeiro pela fila do condomínio.
    expect(semConferir, unorderedEquals(['criarCondominio', 'atualizarDados', 'aceitarConvite']));
    expect('_gravando(() async {'.allMatches(fonte).length, greaterThan(10));
  });
}
