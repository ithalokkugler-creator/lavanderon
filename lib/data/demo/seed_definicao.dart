import 'package:collection/collection.dart';

import '../../core/formatos.dart';
import '../../domain/models/models.dart';
import 'estado_demo.dart';
import 'seed_conteudo.dart';
import 'seed_vision.dart';

/// Carrega um condomínio a partir da definição (ação `inicializar`).
/// [e] deve estar vazio. A data de "agora" é a do relógio do estado.
void popularDeDefinicao(EstadoDemo e, DefinicaoCondominio d) {
  if (d.exemplo == 'vision') {
    popularSeedVision(e);
  } else {
    final nomesPorApto = groupBy(d.moradores.where((m) => m.ativo), (Morador m) => m.aptoId);
    e.apartamentos.addAll([
      for (final a in d.apartamentos.sortedBy<num>((a) => a.ordem))
        a.copyWith(moradoresNomes: [
          for (final m in nomesPorApto[a.id] ?? const <Morador>[]) m.nome,
        ]),
    ]);
    // Ids gerados aqui (e não os da planilha), para nunca colidirem com os
    // moradores cadastrados depois.
    e.moradores.addAll([
      for (final m in d.moradores)
        Morador(id: e.novoId('m'), aptoId: m.aptoId, nome: m.nome, ativo: m.ativo),
    ]);
    for (final m in d.maquinas) {
      e.maquinas[m.id] = m;
    }
    e.config = d.config;
    // Comunicados de modelo nascem com a data da criação do condomínio.
    e.noticias.addAll([
      for (final n in d.noticias)
        Noticia(
          id: n.id,
          titulo: n.titulo,
          resumo: n.resumo,
          corpo: n.corpo,
          prioridade: n.prioridade,
          publicadaEm: e.agora,
          fixada: n.fixada,
          autor: n.autor,
        ),
    ]);
    e.tutoriais = List.of(d.tutoriais);
    final agora = e.agora;
    e.ultimoTick = dataComo(
        agora, agora.year, agora.month, agora.day, agora.hour, agora.minute);
  }
  e.nome = d.nome;
  e.nomeCurto = d.nomeCurto;
  e.fusoMinutos = d.fusoMinutos;
  e.travas = d.travas;
  e.recursos = {...Recursos.padrao, ...d.recursos};
  e.exemplo = d.exemplo;
  e.inicializado = true;
}

/// O Condomínio Vision de verdade: 6 andares com finais 01 a 18, 6
/// lavadoras e 6 secadoras, as regras de hoje e nenhum morador cadastrado
/// (o síndico cadastra ou aprova os pedidos de acesso).
DefinicaoCondominio definicaoVision(DateTime agora) => DefinicaoCondominio(
      nome: 'Condomínio Vision',
      nomeCurto: 'Vision',
      fusoMinutos: -180,
      apartamentos: gerarApartamentos(
          andarDe: 1, andarAte: 6, finalDe: 1, finalAte: 18),
      maquinas: gerarMaquinas(lavadoras: 6, secadoras: 6),
      config: const ConfigRegras(),
      noticias: [
        noticiaBoasVindas(
            condominio: 'Condomínio Vision',
            config: const ConfigRegras(),
            em: agora),
      ],
      tutoriais: tutoriaisVision,
    );

/// Mesma estrutura, mas com os dados fictícios da demonstração.
const definicaoExemploVision = DefinicaoCondominio(
  nome: 'Condomínio Vision',
  nomeCurto: 'Vision',
  apartamentos: [],
  maquinas: [],
  exemplo: 'vision',
);

/// Definição de um condomínio novo criado pela plataforma: estrutura,
/// máquinas e regras do assistente, mais o comunicado de boas-vindas e os
/// tutoriais padrão.
DefinicaoCondominio definicaoNova({
  required String nome,
  required String nomeCurto,
  required List<Apartamento> apartamentos,
  required List<Maquina> maquinas,
  ConfigRegras config = const ConfigRegras(),
  TravasRegras travas = TravasRegras.padrao,
  List<Morador> moradores = const [],
  int fusoMinutos = -180,
  required DateTime agora,
}) =>
    DefinicaoCondominio(
      nome: nome,
      nomeCurto: nomeCurto,
      fusoMinutos: fusoMinutos,
      apartamentos: apartamentos,
      moradores: moradores,
      maquinas: maquinas,
      config: config,
      travas: travas,
      noticias: [noticiaBoasVindas(condominio: nome, config: config, em: agora)],
      tutoriais: tutoriaisVision,
    );
