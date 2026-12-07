import 'package:flutter_test/flutter_test.dart';
import 'package:lavanderon/domain/models/models.dart';

import 'util_demo.dart';

void main() {
  group('limite semanal', () {
    test('conta de segunda a domingo e zera na semana seguinte', () async {
      final repo = novoRepo();
      final maria = await repo.entrar('302', 'Maria');
      // A semana de 23 a 29/11 já tem lavagens do 302 no seed.
      final seg = DateTime(2026, 11, 23);
      final usadas = (await repo.reservasDoApto('302').first)
          .where((r) =>
              r.tipo == TipoMaquina.lavadora &&
              !r.inicio.isBefore(seg) &&
              r.inicio.isBefore(seg.add(const Duration(days: 7))) &&
              (r.ativa || r.status == StatusReserva.concluida))
          .length;
      final cfg = await repo.config().first;
      await repo.atualizarConfig(cfg.copyWith(lavagensSemana: usadas + 2));
      // Quinta 26/11: sexta e sÃ¡bado ainda sÃ£o a mesma semana.
      await repo.reservar(
          quem: maria, inicio: emDias(1, 10), tipo: TipoMaquina.lavadora);
      await repo.reservar(
          quem: maria, inicio: emDias(2, 10), tipo: TipoMaquina.lavadora);
      await expectLater(
        repo.reservar(
            quem: maria, inicio: emDias(3, 10), tipo: TipoMaquina.lavadora),
        erro('LIMITE'),
      );
      // Segunda 30/11 jÃ¡ Ã© outra semana.
      final r = await repo.reservar(
          quem: maria, inicio: emDias(4, 10), tipo: TipoMaquina.lavadora);
      expect(r.status, StatusReserva.agendada);
    });
  });

  group('tempo do ciclo na reserva', () {
    test('ciclo de 2h30 ocupa 3 horÃ¡rios', () async {
      final repo = novoRepo();
      final maria = await repo.entrar('302', 'Maria');
      final r = await repo.reservar(
          quem: maria,
          inicio: emDias(2, 10),
          tipo: TipoMaquina.lavadora,
          duracaoMin: 150,
          programa: 'Pesado');
      expect(r.inicio, emDias(2, 10));
      expect(r.fim, emDias(2, 13));
      expect(r.duracaoPrevistaMin, 150);
      expect(r.programaPrevisto, 'Pesado');
    });

    test('acima do mÃ¡ximo definido pelo sÃ­ndico Ã© recusado', () async {
      final repo = novoRepo();
      final maria = await repo.entrar('302', 'Maria');
      await expectLater(
        repo.reservar(
            quem: maria,
            inicio: emDias(2, 10),
            tipo: TipoMaquina.lavadora,
            duracaoMin: 160),
        erro('NAO_PERMITIDO'),
      );
      final cfg = await repo.config().first;
      await repo.atualizarConfig(cfg.copyWith(duracaoMaxMin: 180));
      final r = await repo.reservar(
          quem: maria,
          inicio: emDias(2, 10),
          tipo: TipoMaquina.lavadora,
          duracaoMin: 160);
      expect(r.fim, emDias(2, 13));
    });

    test('lavar + secar com secadora escolhida e tempos prÃ³prios', () async {
      final repo = novoRepo();
      final maria = await repo.entrar('302', 'Maria');
      final secadoras = (await repo.maquinas().first)
          .where((m) => m.tipo == TipoMaquina.secadora)
          .toList();
      final escolhida = secadoras.last.id;
      final (lav, sec) = await repo.reservarCombo(
        quem: maria,
        inicioLavagem: emDias(3, 10),
        secadoraId: escolhida,
        duracaoLavagemMin: 70,
        programaLavagem: 'Pesado',
        duracaoSecagemMin: 80,
        programaSecagem: 'Pesada',
      );
      expect(lav.fim, emDias(3, 12));
      expect(sec.inicio, emDias(3, 12));
      expect(sec.fim, emDias(3, 14));
      expect(sec.maquinaId, escolhida);
      expect(sec.duracaoPrevistaMin, 80);
      expect(sec.comboId, lav.comboId);
    });
  });

  group('configuraÃ§Ãµes do sÃ­ndico', () {
    test('valores fora da faixa sÃ£o recusados e nada muda', () async {
      final repo = novoRepo();
      final cfg = await repo.config().first;
      await expectLater(
        repo.atualizarConfig(cfg.copyWith(duracaoMaxMin: 5)),
        erro('NAO_PERMITIDO'),
      );
      expect((await repo.config().first).duracaoMaxMin, 150);
    });

    test('tolerÃ¢ncia nova vale para o prazo de confirmaÃ§Ã£o', () async {
      final repo = novoRepo();
      final cfg = await repo.config().first;
      await repo.atualizarConfig(cfg.copyWith(toleranciaMin: 20));
      final nova = await repo.config().first;
      expect(nova.toleranciaMin, 20);
      final maria = await repo.entrar('302', 'Maria');
      final r = await repo.reservar(
          quem: maria, inicio: emDias(1, 10), tipo: TipoMaquina.lavadora);
      expect(r.limiteConfirmacao(nova.toleranciaMin), emDias(1, 10, 20));
    });
  });

  group('comunicados', () {
    test('editar, fixar e apagar', () async {
      final repo = novoRepo();
      await repo.publicarNoticia(
        titulo: 'DedetizaÃ§Ã£o',
        corpo: 'Sexta Ã s 9h.',
        prioridade: PrioridadeNoticia.informativo,
      );
      var n = (await repo.noticias().first)
          .firstWhere((x) => x.titulo == 'DedetizaÃ§Ã£o');
      expect(n.editadaEm, isNull);

      await repo.editarNoticia(
        id: n.id,
        titulo: 'DedetizaÃ§Ã£o remarcada',
        corpo: 'Agora no sÃ¡bado Ã s 9h.',
        prioridade: PrioridadeNoticia.importante,
        fixada: false,
        avisarDeNovo: true,
      );
      n = (await repo.noticias().first).firstWhere((x) => x.id == n.id);
      expect(n.titulo, 'DedetizaÃ§Ã£o remarcada');
      expect(n.corpo, 'Agora no sÃ¡bado Ã s 9h.');
      expect(n.editadaEm, isNotNull);
      expect((await repo.avisos('302').first).first.titulo,
          contains('DedetizaÃ§Ã£o remarcada'));

      await repo.fixarNoticia(n.id, true);
      n = (await repo.noticias().first).firstWhere((x) => x.id == n.id);
      expect(n.fixada, isTrue);

      final antes = (await repo.noticias().first).length;
      await repo.apagarNoticia(n.id);
      final depois = await repo.noticias().first;
      expect(depois.length, antes - 1);
      expect(depois.any((x) => x.id == n.id), isFalse);
    });
  });
}
