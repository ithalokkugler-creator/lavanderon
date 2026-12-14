import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/armazenamento.dart';
import '../domain/models/models.dart';

/// PIN de 4 dígitos para sair do modo tablet. Guarda só o resumo (sha256
/// com um texto sorteado na frente), nunca o número.
class PinTablet {
  const PinTablet({required this.sal, required this.resumo});

  factory PinTablet.criar(String pin, {String? sal}) {
    final s = sal ?? _sortearSal();
    return PinTablet(sal: s, resumo: _resumir(s, pin));
  }

  final String sal;
  final String resumo;

  bool confere(String pin) => _resumir(sal, pin) == resumo;

  /// Quatro números, nem mais nem menos.
  static bool valido(String pin) => RegExp(r'^\d{4}$').hasMatch(pin);

  static String _resumir(String sal, String pin) =>
      sha256.convert(utf8.encode('$sal:$pin')).toString();

  static String _sortearSal() {
    final r = Random.secure();
    return base64Url.encode([for (var i = 0; i < 16; i++) r.nextInt(256)]);
  }

  Map<String, dynamic> toMap() => {'sal': sal, 'resumo': resumo};

  static PinTablet? fromMap(Object? m) =>
      m is Map && m['sal'] is String && m['resumo'] is String
          ? PinTablet(sal: m['sal'] as String, resumo: m['resumo'] as String)
          : null;
}

/// O mínimo para o aparelho voltar sozinho ao lugar certo depois de
/// recarregar a página: o condomínio e o id do morador, ou que ele é o
/// tablet da lavanderia. Nunca guarda nome, senha ou o PIN em si.
class SessaoGuardada {
  const SessaoGuardada.morador(this.condoId, String this.moradorId,
      {this.epoca})
      : tablet = false,
        pin = null;
  const SessaoGuardada.tablet(this.condoId, {this.pin})
      : tablet = true,
        moradorId = null,
        epoca = null;

  final String condoId;
  final String? moradorId;

  /// Fila em que o id do morador vale: se a plataforma começar a fila do
  /// zero, o mesmo id pode passar a ser de outra pessoa.
  final String? epoca;
  final bool tablet;
  final PinTablet? pin;

  String toJson() => jsonEncode({
        'condo': condoId,
        if (tablet) 'tablet': true else 'morador': moradorId,
        'epoca': ?epoca,
        if (pin != null) 'pin': pin!.toMap(),
      });

  /// `null` se o texto não for uma sessão (outra versão, texto estragado).
  static SessaoGuardada? fromJson(String? texto) {
    if (texto == null) return null;
    try {
      final m = jsonDecode(texto) as Map<String, dynamic>;
      final condo = m['condo'] as String;
      if (m['tablet'] == true) {
        return SessaoGuardada.tablet(condo, pin: PinTablet.fromMap(m['pin']));
      }
      return SessaoGuardada.morador(condo, m['morador'] as String,
          epoca: m['epoca'] as String?);
    } catch (_) {
      return null;
    }
  }
}

/// Onde a sessão fica guardada neste aparelho.
class MemoriaSessao {
  const MemoriaSessao(this.condoId, {this.epoca});

  /// Condomínio aberto agora e a fila dele.
  final String condoId;
  final String? epoca;

  static const _chave = 'ciclocerto.sessao';

  /// O que este aparelho lembra, de qualquer condomínio.
  static SessaoGuardada? ler() => SessaoGuardada.fromJson(lerLocal(_chave));
  static void apagar() => apagarLocal(_chave);

  void guardarMorador(Morador m) =>
      gravarLocal(_chave,
          SessaoGuardada.morador(condoId, m.id, epoca: epoca).toJson());
  void guardarTablet(PinTablet? pin) =>
      gravarLocal(_chave, SessaoGuardada.tablet(condoId, pin: pin).toJson());
}

/// Como o app abre: quem já estava neste aparelho ou, se não dá mais para
/// voltar, a explicação que aparece na tela de entrada.
class InicioSessao {
  const InicioSessao({this.morador, this.tablet = false, this.pin, this.aviso});
  final Morador? morador;
  final bool tablet;
  final PinTablet? pin;
  final String? aviso;

  bool get entrou => tablet || morador != null;
}

const avisoMoradorRemovido =
    'Seu cadastro neste condomínio foi alterado ou removido. Entre de novo ou fale com o síndico.';

/// Confere a sessão guardada com o condomínio que abriu. Quem chama apaga a
/// memória quando a resposta não é de alguém que entrou.
InicioSessao restaurarSessao(
  SessaoGuardada? guardada, {
  required String condoId,
  String? epoca,
  required Morador? Function(String id) morador,
}) {
  if (guardada == null) return const InicioSessao();
  if (guardada.condoId != condoId) {
    return const InicioSessao(
        aviso: 'Este aparelho mudou de condomínio. Entre de novo.');
  }
  if (guardada.tablet) return InicioSessao(tablet: true, pin: guardada.pin);
  if (guardada.epoca != epoca) {
    return const InicioSessao(
        aviso: 'Os dados deste condomínio foram refeitos. Entre de novo.');
  }
  final m = morador(guardada.moradorId!);
  if (m == null || !m.ativo) {
    return const InicioSessao(aviso: avisoMoradorRemovido);
  }
  return InicioSessao(morador: m);
}

/// Só na versão nuvem; na demonstração é `null` e nada é lembrado (a
/// apresentação sempre começa do zero).
final memoriaSessaoProvider = Provider<MemoriaSessao?>((ref) => null);

/// Quem o aparelho já conhecia quando o app abriu.
final inicioSessaoProvider =
    Provider<InicioSessao>((ref) => const InicioSessao());
