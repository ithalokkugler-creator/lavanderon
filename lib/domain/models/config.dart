import '../../core/texto.dart';
import 'maquina.dart';
import 'reserva.dart';
import 'unset.dart';

class Fechamento {
  const Fechamento({
    required this.id,
    required this.motivo,
    required this.inicio,
    this.fim,
    this.ativo = true,
    this.plataforma = false,
  });

  final String id;
  final String motivo;

  /// Suspensão pela plataforma (ex.: condomínio sem pagamento). O síndico
  /// não reabre; só a CicloCerto reativa.
  final bool plataforma;
  final DateTime inicio;

  /// `null` = fechada até o síndico reabrir.
  final DateTime? fim;
  final bool ativo;

  /// O fechamento cobre algum instante do intervalo [de, ate)?
  bool cobre(DateTime de, DateTime ate) =>
      ativo && inicio.isBefore(ate) && (fim == null || fim!.isAfter(de));

  Fechamento copyWith({Object? fim = kUnset, bool? ativo}) => Fechamento(
        id: id,
        motivo: motivo,
        inicio: inicio,
        fim: escolher<DateTime>(fim, this.fim),
        ativo: ativo ?? this.ativo,
        plataforma: plataforma,
      );
}

class ConfigRegras {
  const ConfigRegras({
    this.slotMin = 60,
    this.antecedenciaDias = 7,
    this.lavagensDia = 2,
    this.secagensDia = 2,
    this.lavagensSemana = 7,
    this.secagensSemana = 7,
    this.futurasMax = 6,
    this.duracaoMaxMin = 150,
    this.checkinAntesMin = 10,
    this.toleranciaMin = 15,
    this.prazoRetiradaMin = 10,
    this.avisoAntesMin = 5,
    this.programas = programasPadrao,
    this.bloqueioNoturnoDe = '20:00',
    this.bloqueioNoturnoAte = '08:00',
  });

  final int slotMin;
  final int antecedenciaDias;
  final int lavagensDia;
  final int secagensDia;

  /// Por semana (segunda a domingo), por apartamento.
  final int lavagensSemana;
  final int secagensSemana;
  final int futurasMax;

  /// Tempo máximo de UMA reserva (o ciclo mais longo permitido).
  final int duracaoMaxMin;
  final int checkinAntesMin;

  /// Depois do início, quanto tempo o morador tem para confirmar o uso.
  /// Sem confirmação, a reserva é perdida e o horário liberado.
  final int toleranciaMin;
  final int prazoRetiradaMin;
  final int avisoAntesMin;
  final Map<TipoMaquina, List<Programa>> programas;
  final String bloqueioNoturnoDe;
  final String bloqueioNoturnoAte;

  int limiteSemana(TipoMaquina t) =>
      t == TipoMaquina.lavadora ? lavagensSemana : secagensSemana;

  /// Quanto antes do início dá para confirmar. Nunca passa de um horário: a
  /// máquina ficaria em uso dentro de um horário que outra pessoa ainda pode
  /// reservar. Mais cedo que isso é começar antes (a reserva muda de horário).
  int get confirmarAntesMin =>
      checkinAntesMin < slotMin ? checkinAntesMin : slotMin;

  /// Quantos horários (slots) uma reserva de [minutos] ocupa.
  int horariosPara(int minutos) =>
      minutos <= 0 ? 1 : (minutos / slotMin).ceil();

  ConfigRegras copyWith({
    int? slotMin,
    int? antecedenciaDias,
    int? lavagensDia,
    int? secagensDia,
    int? lavagensSemana,
    int? secagensSemana,
    int? futurasMax,
    int? duracaoMaxMin,
    int? checkinAntesMin,
    int? toleranciaMin,
    int? prazoRetiradaMin,
    int? avisoAntesMin,
    Map<TipoMaquina, List<Programa>>? programas,
    String? bloqueioNoturnoDe,
    String? bloqueioNoturnoAte,
  }) =>
      ConfigRegras(
        slotMin: slotMin ?? this.slotMin,
        antecedenciaDias: antecedenciaDias ?? this.antecedenciaDias,
        lavagensDia: lavagensDia ?? this.lavagensDia,
        secagensDia: secagensDia ?? this.secagensDia,
        lavagensSemana: lavagensSemana ?? this.lavagensSemana,
        secagensSemana: secagensSemana ?? this.secagensSemana,
        futurasMax: futurasMax ?? this.futurasMax,
        duracaoMaxMin: duracaoMaxMin ?? this.duracaoMaxMin,
        checkinAntesMin: checkinAntesMin ?? this.checkinAntesMin,
        toleranciaMin: toleranciaMin ?? this.toleranciaMin,
        prazoRetiradaMin: prazoRetiradaMin ?? this.prazoRetiradaMin,
        avisoAntesMin: avisoAntesMin ?? this.avisoAntesMin,
        programas: programas ?? this.programas,
        bloqueioNoturnoDe: bloqueioNoturnoDe ?? this.bloqueioNoturnoDe,
        bloqueioNoturnoAte: bloqueioNoturnoAte ?? this.bloqueioNoturnoAte,
      );

  /// Para gravar na nuvem (só tipos simples).
  Map<String, dynamic> toMap() => {
        'slotMin': slotMin,
        'antecedenciaDias': antecedenciaDias,
        'lavagensDia': lavagensDia,
        'secagensDia': secagensDia,
        'lavagensSemana': lavagensSemana,
        'secagensSemana': secagensSemana,
        'futurasMax': futurasMax,
        'duracaoMaxMin': duracaoMaxMin,
        'checkinAntesMin': checkinAntesMin,
        'toleranciaMin': toleranciaMin,
        'prazoRetiradaMin': prazoRetiradaMin,
        'avisoAntesMin': avisoAntesMin,
        'programas': {
          for (final en in programas.entries)
            en.key.name: [
              for (final p in en.value) {'nome': p.nome, 'minutos': p.minutos}
            ],
        },
        'bloqueioNoturnoDe': bloqueioNoturnoDe,
        'bloqueioNoturnoAte': bloqueioNoturnoAte,
      };

  static ConfigRegras fromMap(Map<String, dynamic> m) {
    const p = ConfigRegras();
    int i(String k, int padrao) => (m[k] as num?)?.toInt() ?? padrao;
    final progs = m['programas'];
    return ConfigRegras(
      slotMin: i('slotMin', p.slotMin),
      antecedenciaDias: i('antecedenciaDias', p.antecedenciaDias),
      lavagensDia: i('lavagensDia', p.lavagensDia),
      secagensDia: i('secagensDia', p.secagensDia),
      lavagensSemana: i('lavagensSemana', p.lavagensSemana),
      secagensSemana: i('secagensSemana', p.secagensSemana),
      futurasMax: i('futurasMax', p.futurasMax),
      duracaoMaxMin: i('duracaoMaxMin', p.duracaoMaxMin),
      checkinAntesMin: i('checkinAntesMin', p.checkinAntesMin),
      toleranciaMin: i('toleranciaMin', p.toleranciaMin),
      prazoRetiradaMin: i('prazoRetiradaMin', p.prazoRetiradaMin),
      avisoAntesMin: i('avisoAntesMin', p.avisoAntesMin),
      programas: progs is Map
          ? {
              for (final t in TipoMaquina.values)
                t: [
                  for (final x in (progs[t.name] as List? ?? const []))
                    Programa((x as Map)['nome'] as String,
                        (x['minutos'] as num).toInt()),
                ],
            }
          : p.programas,
      bloqueioNoturnoDe: m['bloqueioNoturnoDe'] as String? ?? p.bloqueioNoturnoDe,
      bloqueioNoturnoAte:
          m['bloqueioNoturnoAte'] as String? ?? p.bloqueioNoturnoAte,
    );
  }

  static const Map<TipoMaquina, List<Programa>> programasPadrao = {
    TipoMaquina.lavadora: [
      Programa('Rápido', 30),
      Programa('Normal', 45),
      Programa('Pesado', 70),
    ],
    TipoMaquina.secadora: [
      Programa('Delicada', 40),
      Programa('Normal', 60),
      Programa('Pesada', 80),
    ],
  };

  int limiteDia(TipoMaquina t) =>
      t == TipoMaquina.lavadora ? lavagensDia : secagensDia;

  /// Ciclo que já vem escolhido para este tipo de máquina, em qualquer tela.
  Programa? programaPadrao(TipoMaquina t) =>
      programaPadraoDe(programas[t] ?? const []);
}

/// O ciclo "Normal"; sem ele, o do meio da lista (`null` = lista vazia).
Programa? programaPadraoDe(List<Programa> programas) {
  for (final p in programas) {
    if (p.nome.trim().toLowerCase() == 'normal') return p;
  }
  return programas.isEmpty ? null : programas[programas.length ~/ 2];
}

class SlotMaquina {
  const SlotMaquina({
    required this.maquinaId,
    required this.nome,
    required this.livre,
    this.aptoReserva,
    this.motivoIndisponivel,
  });

  final String maquinaId;
  final String nome;
  final bool livre;

  /// Apartamento que reservou (RN-17: o número aparece, o nome nunca).
  final String? aptoReserva;
  final String? motivoIndisponivel;
}

class SlotGrade {
  const SlotGrade({
    required this.inicio,
    required this.fim,
    required this.tipo,
    required this.livres,
    required this.total,
    this.passado = false,
    this.fechado = false,
    this.maquinas = const [],
  });

  final DateTime inicio;
  final DateTime fim;
  final TipoMaquina tipo;
  final int livres;

  /// Máquinas do tipo cadastradas (inclui as indisponíveis; veja `maquinas`).
  final int total;

  /// O horário já terminou.
  final bool passado;

  /// Lavanderia fechada neste horário.
  final bool fechado;
  final List<SlotMaquina> maquinas;
}

/// Uma regra numérica da lavanderia, com o limite técnico do código (o
/// que nem a plataforma passa). As travas de cada condomínio (faixa que o
/// síndico pode usar) ficam em `TravasRegras`, pela mesma [chave].
class CampoRegra {
  const CampoRegra(
    this.chave,
    this.rotulo,
    this.min,
    this.max, {
    this.passo = 1,
    this.unidade = Unidade.vezes,
  });

  /// Nome do campo em `ConfigRegras.toMap()` ("toleranciaMin").
  final String chave;
  final String rotulo;
  final int min;
  final int max;
  final int passo;
  final Unidade unidade;

  int ler(ConfigRegras c) => (c.toMap()[chave] as num).toInt();

  ConfigRegras escrever(ConfigRegras c, int valor) =>
      ConfigRegras.fromMap({...c.toMap(), chave: valor});

  /// "15 min", "7 dias", "2 vezes".
  String formatar(int v) => switch (unidade) {
        Unidade.minutos => '$v min',
        Unidade.dias => qtd(v, 'dia'),
        Unidade.vezes => qtd(v, 'vez', 'vezes'),
        Unidade.numero => '$v',
      };

  static CampoRegra? porChave(String chave) {
    for (final c in camposRegras) {
      if (c.chave == chave) return c;
    }
    return null;
  }
}

enum Unidade { minutos, dias, vezes, numero }

/// Todas as regras numéricas, na ordem da tela de configurações.
const camposRegras = [
  CampoRegra('lavagensSemana', 'Lavagens por semana', 1, 100),
  CampoRegra('secagensSemana', 'Secagens por semana', 1, 100),
  CampoRegra('lavagensDia', 'Lavagens por dia', 1, 20),
  CampoRegra('secagensDia', 'Secagens por dia', 1, 20),
  CampoRegra('futurasMax', 'Reservas futuras ao mesmo tempo', 1, 50,
      unidade: Unidade.numero),
  CampoRegra('duracaoMaxMin', 'Tempo máximo por reserva', 30, 360,
      passo: 15, unidade: Unidade.minutos),
  CampoRegra('slotMin', 'Duração de cada horário', 15, 120,
      passo: 15, unidade: Unidade.minutos),
  CampoRegra('antecedenciaDias', 'Antecedência máxima', 1, 30,
      unidade: Unidade.dias),
  CampoRegra('toleranciaMin', 'Tolerância para confirmar', 5, 60,
      passo: 5, unidade: Unidade.minutos),
  CampoRegra('checkinAntesMin', 'Pode confirmar a partir de', 0, 60,
      passo: 5, unidade: Unidade.minutos),
  CampoRegra('avisoAntesMin', 'Aviso antes de ficar pronta', 0, 30,
      unidade: Unidade.minutos),
  CampoRegra('prazoRetiradaMin', 'Prazo para retirar a roupa', 0, 120,
      passo: 5, unidade: Unidade.minutos),
];
