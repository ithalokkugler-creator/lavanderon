import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/armazenamento.dart';
import '../core/navegador.dart';
import '../domain/lavanderon_repository.dart';
import '../domain/models/models.dart';
import 'providers.dart';

/// Aviso "sua roupa está pronta" com o app aberto em outra aba ou janela:
/// notificação do navegador, som curto e título da aba. O plano grátis não
/// tem servidor para avisar com o app fechado; para isso há o lembrete na
/// agenda do aparelho.

/// A pessoa quer o aviso neste aparelho? Desligado até ela ligar em Mais.
class AvisoRoupaNotifier extends Notifier<bool> {
  static const _chave = 'ciclocerto.aviso-roupa';

  @override
  bool build() => lerLocal(_chave) == 'sim';

  void definir(bool ligado) {
    gravarLocal(_chave, ligado ? 'sim' : 'nao');
    state = ligado;
  }
}

final avisoRoupaProvider =
    NotifierProvider<AvisoRoupaNotifier, bool>(AvisoRoupaNotifier.new);

/// A reserva e a hora em que o ciclo termina: se a pessoa der mais tempo ao
/// cronômetro, vale um aviso novo na hora nova.
String chaveAvisoRoupa(Reserva r) =>
    '${r.id}@${r.cronometro!.terminaEm.millisecondsSinceEpoch}';

/// Reservas de [eu] que acabaram de ficar prontas e ainda não foram avisadas.
///
/// [vistasEmUso]: as que já estavam com o cronômetro correndo neste aparelho.
/// Sem isso, abrir o app horas depois tocaria por uma roupa pronta há tempos.
List<Reserva> roupasProntasParaAvisar(
  Iterable<Reserva> reservas,
  Morador eu,
  DateTime agora, {
  required Set<String> vistasEmUso,
  required Set<String> jaAvisadas,
}) =>
    [
      for (final r in reservas)
        if (r.status == StatusReserva.emUso &&
            r.aptoId == eu.aptoId &&
            r.criadaPorNome == eu.nome &&
            r.cronometro != null &&
            r.cronometro!.terminou(agora) &&
            vistasEmUso.contains(chaveAvisoRoupa(r)) &&
            !jaAvisadas.contains(chaveAvisoRoupa(r)))
          r,
    ];

/// Reservas já avisadas, guardadas no aparelho: recarregar a página não
/// repete o aviso.
abstract final class _Avisadas {
  static const _chave = 'ciclocerto.roupas-avisadas';

  static Set<String> ler(String condoId) => {
        for (final x in (lerLocal(_chave) ?? '').split('\n'))
          if (x.startsWith('$condoId/')) x.substring(condoId.length + 1),
      };

  static void guardar(String condoId, String chave) {
    final todas = (lerLocal(_chave) ?? '').split('\n').where((x) => x.isNotEmpty);
    // As 40 últimas bastam: uma reserva não volta a ficar pronta.
    final lista = [...todas, '$condoId/$chave'];
    gravarLocal(_chave, lista.skip(lista.length > 40 ? lista.length - 40 : 0).join('\n'));
  }
}

/// Acompanha as reservas do morador logado. Ouve o repositório direto, e não
/// os providers das telas, porque com a aba escondida o navegador para de
/// desenhar e as telas não se atualizam.
class VigiaRoupa {
  VigiaRoupa(this._repo, this._condoId, this._eu) {
    _reservas = _repo.reservasDoApto(_eu.aptoId).listen((r) {
      _lista = r;
      _conferir();
    }, onError: (_) {});
    _relogio = _repo.agora().listen((_) => _conferir(), onError: (_) {});
  }

  final LavanderonRepository _repo;
  final String _condoId;
  final Morador _eu;
  late final StreamSubscription<void> _reservas, _relogio;
  List<Reserva> _lista = const [];
  final _vistas = <String>{};

  void _conferir() {
    final agora = _repo.agoraAtual;
    final prontas = roupasProntasParaAvisar(_lista, _eu, agora,
        vistasEmUso: _vistas, jaAvisadas: _Avisadas.ler(_condoId));
    for (final r in _lista) {
      if (r.status == StatusReserva.emUso &&
          r.cronometro != null &&
          !r.cronometro!.terminou(agora)) {
        _vistas.add(chaveAvisoRoupa(r));
      }
    }
    for (final r in prontas) {
      _Avisadas.guardar(_condoId, chaveAvisoRoupa(r));
      tocarSom();
      // Com a página na frente, a própria tela mostra "Sua roupa está pronta".
      if (!paginaEmSegundoPlano()) continue;
      chamarPeloTitulo('Roupa pronta!');
      unawaited(notificar('Sua roupa está pronta', 'Retire da ${r.maquinaNome} para liberar a máquina.', id: r.id));
    }
  }

  void parar() {
    unawaited(_reservas.cancel());
    unawaited(_relogio.cancel());
  }
}

/// Ligado só para o morador que pediu o aviso: nunca no tablet da parede nem
/// na área do síndico.
final vigiaRoupaProvider = Provider<VigiaRoupa?>((ref) {
  if (!ref.watch(avisoRoupaProvider)) return null;
  final eu = ref.watch(sessaoProvider
      .select((s) => s.perfil == Perfil.morador ? s.morador : null));
  if (eu == null) return null;
  final v = VigiaRoupa(ref.watch(lavanderonRepositoryProvider),
      ref.watch(condoAbertoProvider), eu);
  ref.onDispose(v.parar);
  return v;
});
