import 'package:flutter_test/flutter_test.dart';
import 'package:lavanderon/data/demo/foto_estado.dart';
import 'package:lavanderon/domain/models/models.dart';

import 'util_demo.dart';

void main() {
  group('travas das regras (1.5)', () {
    test('o síndico fica dentro da faixa; a plataforma passa por cima',
        () async {
      final repo = novoRepo();
      final cfg = await repo.config().first;
      // Padrão: tolerância de 10 a 30 min.
      await repo.atualizarConfig(cfg.copyWith(toleranciaMin: 25));
      await expectLater(
          repo.atualizarConfig(cfg.copyWith(toleranciaMin: 45)),
          erro('FORA_DA_FAIXA'));
      await repo.atualizarConfigPlataforma(cfg.copyWith(toleranciaMin: 45));
      expect((await repo.config().first).toleranciaMin, 45);
      // Limite técnico vale até para a plataforma.
      await expectLater(
          repo.atualizarConfigPlataforma(cfg.copyWith(toleranciaMin: 90)),
          erro('NAO_PERMITIDO'));
    });

    test('regra travada não muda; valor antigo fora da faixa não atrapalha',
        () async {
      final repo = novoRepo();
      final cfg = await repo.config().first;
      await expectLater(repo.atualizarConfig(cfg.copyWith(slotMin: 30)),
          erro('REGRA_TRAVADA'));
      // A plataforma pôs 45 min (fora da faixa); o síndico ainda muda outra regra.
      await repo.atualizarConfigPlataforma(cfg.copyWith(toleranciaMin: 45));
      final atual = await repo.config().first;
      await repo.atualizarConfig(atual.copyWith(lavagensDia: 3));
      expect((await repo.config().first).lavagensDia, 3);
    });

    test('regras mudadas pelo síndico ficam marcadas como personalizadas',
        () async {
      final repo = novoRepo();
      final cfg = await repo.config().first;
      await repo.atualizarConfig(cfg.copyWith(toleranciaMin: 20));
      expect((await repo.condominio().first).personalizadas, {'toleranciaMin'});
      await repo.atualizarConfigPlataforma(
          (await repo.config().first).copyWith(toleranciaMin: 15));
      expect((await repo.condominio().first).personalizadas, isEmpty);
    });

    test('a plataforma troca as faixas dentro dos limites técnicos', () async {
      final repo = novoRepo();
      final info = await repo.condominio().first;
      await repo.atualizarTravas(
          info.travas.com('lavagensSemana', const FaixaRegra(1, 30)));
      final cfg = await repo.config().first;
      await repo.atualizarConfig(cfg.copyWith(lavagensSemana: 25));
      await expectLater(
          repo.atualizarTravas(
              info.travas.com('toleranciaMin', const FaixaRegra(1, 200))),
          erro('NAO_PERMITIDO'));
      await expectLater(
          repo.atualizarTravas(
              info.travas.com('naoExiste', const FaixaRegra(1, 2))),
          erro('NAO_PERMITIDO'));
    });
  });

  group('suspensão pela plataforma', () {
    test('fecha a lavanderia, o síndico não reabre, a plataforma reativa',
        () async {
      final repo = novoRepo();
      final previsto = await repo.impactoFechamento(null);
      final cancelou = await repo.suspender('Fale com a administração.');
      expect(cancelou, previsto);
      expect((await repo.condominio().first).suspensao,
          'Fale com a administração.');
      await expectLater(repo.reabrirLavanderia(), erro('SUSPENSO'));
      await expectLater(repo.fecharLavanderia('Obras'), erro('SUSPENSO'));
      await repo.reativar();
      expect((await repo.condominio().first).suspensao, isNull);
      expect(await repo.fechamentoAtivo().first, isNull);
    });

    test('foto guarda suspensão, travas e regras personalizadas', () async {
      final repo = novoRepo();
      final cfg = await repo.config().first;
      await repo.atualizarConfig(cfg.copyWith(toleranciaMin: 20));
      await repo.suspender('Pagamento pendente');
      final mapa = estadoParaMapa(repo.estado);
      final outro = novoRepo();
      estadoDeMapa(outro.estado, mapa);
      outro.estadoRestaurado();
      final info = await outro.condominio().first;
      expect(info.suspensao, 'Pagamento pendente');
      expect(info.personalizadas, {'toleranciaMin'});
      expect(info.travas.de('toleranciaMin')?.max, 30);
    });
  });

  test('catálogo de regras lê e escreve cada campo da configuração', () {
    const cfg = ConfigRegras();
    for (final campo in camposRegras) {
      final v = campo.ler(cfg);
      final outro = v == campo.max ? campo.min : v + 1;
      expect(campo.ler(campo.escrever(cfg, outro)), outro, reason: campo.chave);
    }
    expect(camposRegras.map((c) => c.chave).toSet(),
        containsAll(TravasRegras.padrao.faixas.keys));
  });
}
