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
  });

  final String id;
  final String motivo;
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
