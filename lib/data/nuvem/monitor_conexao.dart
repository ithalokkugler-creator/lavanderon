import 'dart:async';

import '../../core/versao.dart';
import '../../domain/models/conexao.dart';

/// Junta os sinais da nuvem num [EstadoConexao] só, para a faixa do alto das
/// telas. Separado do Firestore para poder ser testado.
class MonitorConexao {
  MonitorConexao({
    required this.agora,
    this.tolerancia = const Duration(seconds: 5),
  });

  /// Hora do condomínio.
  final DateTime Function() agora;

  /// Só avisa depois deste tempo sem o servidor: a escuta pisca por um
  /// instante quando o login é renovado ou o celular troca de rede.
  final Duration tolerancia;

  EstadoConexao _estado = EstadoConexao.online;
  EstadoConexao get atual => _estado;
  final _mudou = StreamController<EstadoConexao>.broadcast();
  Timer? _timer;
  DateTime? _perdidaEm;

  /// A fila tem uma ação que este app não sabe reaplicar.
  bool get temAcaoDesconhecida => _temAcaoDesconhecida;
  bool _temAcaoDesconhecida = false;
  bool _versaoAntiga = false;

  /// O estado atual na hora e depois cada mudança.
  Stream<EstadoConexao> observar() => Stream.multi((c) {
        c.add(_estado);
        final sub = _mudou.stream.listen(c.add, onDone: c.close);
        c.onCancel = sub.cancel;
      }, isBroadcast: true);

  void _trocar(EstadoConexao novo) {
    if (novo == _estado) return;
    _estado = novo;
    if (!_mudou.isClosed) _mudou.add(novo);
  }

  /// Chegou uma resposta: do servidor ou só repetida do aparelho ([doCache]),
  /// que é como o Firestore avisa que perdeu o servidor.
  void recebeu({required bool doCache}) {
    if (!doCache) {
      _timer?.cancel();
      _timer = null;
      _perdidaEm = null;
      _trocar(_estado.reconectado());
      return;
    }
    if (_perdidaEm != null) return;
    _perdidaEm = agora();
    _timer = Timer(tolerancia, _confirmarQueda);
  }

  void _confirmarQueda() {
    final desde = _perdidaEm;
    if (desde != null) _trocar(_estado.copyWith(semConexaoDesde: desde));
  }

  /// A escuta da fila foi encerrada com erro. [semAcesso]: o servidor
  /// recusou este aparelho.
  void falhou({required bool semAcesso}) {
    _perdidaEm ??= agora();
    _timer?.cancel();
    _trocar(_estado.copyWith(
        semConexaoDesde: _perdidaEm, semAcesso: semAcesso || _estado.semAcesso));
  }

  void acaoDesconhecida() {
    _temAcaoDesconhecida = true;
    _conferirVersao();
  }

  /// [minima]: pedida pela plataforma; [app]: a deste aparelho.
  void versaoMinima(String minima, String app) {
    _versaoAntiga = compararVersoes(app, minima) < 0;
    _conferirVersao();
  }

  void _conferirVersao() => _trocar(
      _estado.copyWith(desatualizado: _temAcaoDesconhecida || _versaoAntiga));

  void fechar() {
    _timer?.cancel();
    _mudou.close();
  }
}
