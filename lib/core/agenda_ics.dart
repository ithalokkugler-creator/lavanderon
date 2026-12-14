import 'dart:convert';

/// Um evento para a agenda do celular ou do computador.
class EventoAgenda {
  const EventoAgenda({
    required this.uid,
    required this.inicio,
    required this.fim,
    required this.titulo,
    this.descricao = '',
    this.local = '',
    this.lembreteMin = 15,
  });

  /// Sempre o mesmo para a mesma reserva: baixar de novo atualiza o evento em
  /// vez de criar outro.
  final String uid;

  /// Instantes de verdade (veja [instanteReal]), não a hora de parede.
  final DateTime inicio, fim;
  final String titulo, descricao, local;

  /// Quantos minutos antes do início a agenda toca (0 = na hora).
  final int lembreteMin;
}

/// Hora do condomínio → instante de verdade. Na versão nuvem as datas guardam
/// a hora de parede do condomínio dentro de um UTC (veja `RelogioNuvem`):
/// aqui se tira o fuso dele. Na demonstração a hora já é a do aparelho.
DateTime instanteReal(DateTime d, int fusoMinutos) =>
    d.isUtc ? d.subtract(Duration(minutes: fusoMinutos)) : d.toUtc();

/// Arquivo iCalendar (RFC 5545): linhas terminadas em CRLF e dobradas em 75
/// bytes, textos com os escapes do formato e horários em UTC.
String gerarIcs(List<EventoAgenda> eventos, {required DateTime criadoEm}) {
  final l = <String>[
    'BEGIN:VCALENDAR',
    'VERSION:2.0',
    'PRODID:-//CicloCerto//Lavanderia//PT-BR',
    'CALSCALE:GREGORIAN',
    'METHOD:PUBLISH',
    for (final e in eventos) ...[
      'BEGIN:VEVENT',
      'UID:${_texto(e.uid)}',
      'DTSTAMP:${_utc(criadoEm)}',
      'DTSTART:${_utc(e.inicio)}',
      'DTEND:${_utc(e.fim)}',
      'SUMMARY:${_texto(e.titulo)}',
      if (e.descricao.isNotEmpty) 'DESCRIPTION:${_texto(e.descricao)}',
      if (e.local.isNotEmpty) 'LOCATION:${_texto(e.local)}',
      'BEGIN:VALARM',
      'ACTION:DISPLAY',
      'DESCRIPTION:${_texto(e.titulo)}',
      'TRIGGER:${e.lembreteMin == 0 ? 'PT0M' : '-PT${e.lembreteMin}M'}',
      'END:VALARM',
      'END:VEVENT',
    ],
    'END:VCALENDAR',
  ];
  return '${l.map(_dobrar).join('\r\n')}\r\n';
}

/// "20261126T220000Z"
String _utc(DateTime d) {
  final u = d.toUtc();
  String n(int v, [int casas = 2]) => v.toString().padLeft(casas, '0');
  return '${n(u.year, 4)}${n(u.month)}${n(u.day)}T${n(u.hour)}${n(u.minute)}${n(u.second)}Z';
}

String _texto(String s) => s
    .replaceAll('\\', '\\\\')
    .replaceAll(';', '\\;')
    .replaceAll(',', '\\,')
    .replaceAll(RegExp(r'\r\n|\r|\n'), '\\n');

/// Nenhuma linha passa de 75 bytes: a continuação começa com um espaço. Corta
/// entre letras, nunca no meio de um acento.
String _dobrar(String linha) {
  if (utf8.encode(linha).length <= 75) return linha;
  final b = StringBuffer();
  var bytes = 0;
  for (final r in linha.runes) {
    final ch = String.fromCharCode(r);
    final n = utf8.encode(ch).length;
    if (bytes + n > 75) {
      b.write('\r\n ');
      bytes = 1;
    }
    b.write(ch);
    bytes += n;
  }
  return b.toString();
}
