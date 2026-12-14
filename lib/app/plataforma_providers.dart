import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/models/models.dart';
import 'providers.dart';

/// Streams da Área da Plataforma. Sem plataforma (aparelho de morador na
/// nuvem), devolvem listas vazias.

final condominiosPlataformaProvider = StreamProvider<List<ResumoCondominio>>(
    (ref) => ref.watch(plataformaRepositoryProvider)?.condominios() ??
        Stream.value(const []));

final membrosProvider = StreamProvider.family<List<MembroCondominio>, String>(
    (ref, c) => ref.watch(plataformaRepositoryProvider)?.membros(c) ??
        Stream.value(const []));

final convitesProvider = StreamProvider.family<List<Convite>, String>(
    (ref, c) => ref.watch(plataformaRepositoryProvider)?.convites(c) ??
        Stream.value(const []));

/// Chave do link do condomínio (`null` = ainda não chegou ou sem acesso).
final chaveAcessoProvider = StreamProvider.family<String?, String>((ref, c) =>
    ref.watch(plataformaRepositoryProvider)?.chaveAcesso(c) ?? Stream.value(null));

final tarefasProvider = StreamProvider<List<TarefaEmMassa>>((ref) =>
    ref.watch(plataformaRepositoryProvider)?.tarefas() ?? Stream.value(const []));

final modelosProvider = StreamProvider<List<ModeloRegras>>((ref) =>
    ref.watch(plataformaRepositoryProvider)?.modelos() ?? Stream.value(const []));

final auditoriaProvider =
    StreamProvider.family<List<RegistroAuditoria>, String?>((ref, c) =>
        ref.watch(plataformaRepositoryProvider)?.auditoria(condoId: c) ??
        Stream.value(const []));

final configPlataformaProvider = StreamProvider<ConfigPlataforma>((ref) =>
    ref.watch(plataformaRepositoryProvider)?.config() ??
    Stream.value(const ConfigPlataforma()));

/// Info (nome, travas, suspensão…) de qualquer condomínio da plataforma.
final infoCondoProvider =
    StreamProvider.family<InfoCondominio, String>((ref, c) async* {
  final p = ref.watch(plataformaRepositoryProvider)!;
  await p.prepararMotor(c);
  yield* p.motor(c).condominio();
});

final configCondoProvider =
    StreamProvider.family<ConfigRegras, String>((ref, c) async* {
  final p = ref.watch(plataformaRepositoryProvider)!;
  await p.prepararMotor(c);
  yield* p.motor(c).config();
});
