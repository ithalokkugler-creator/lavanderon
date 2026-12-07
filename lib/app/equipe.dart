import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/models/models.dart';

/// Login da equipe (síndico, subsíndico, zelador, conselho) e da
/// plataforma, com e-mail e senha (item 0.6). Só existe na versão nuvem;
/// na demonstração é `null` e a tela de entrada mostra o botão de demo.
abstract class ContaEquipe {
  /// Entra e reabre o condomínio como membro da equipe. Lança [AppErro] se
  /// a senha estiver errada ou se a pessoa não fizer parte da equipe.
  Future<void> entrar(String email, String senha);

  /// Manda o e-mail de "Esqueci a senha" (Firebase, grátis no Spark).
  Future<void> esqueciSenha(String email);

  /// Sai da conta da equipe e volta a ser um aparelho do condomínio.
  Future<void> sair();

  /// Esquece o condomínio deste aparelho e volta à tela do código.
  Future<void> trocarCondominio();

  /// Código do condomínio aberto ("vision").
  String get condoId;
}

final contaEquipeProvider = Provider<ContaEquipe?>((ref) => null);

/// Membro já logado quando o app abriu (login guardado no navegador).
final membroInicialProvider = Provider<MembroEquipe?>((ref) => null);
