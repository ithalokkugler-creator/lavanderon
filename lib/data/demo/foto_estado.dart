import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';

import '../../domain/models/codec.dart';
import '../../domain/models/models.dart';
import 'estado_demo.dart';

/// Versão do formato da foto. Mudou o formato → sobe o número; fotos de
/// versão diferente são ignoradas (o app reprocessa a fila).
const versaoFoto = 1;

/// Versão das regras do motor. Suba quando uma mudança no código fizer as
/// mesmas ações darem resultados diferentes: fotos e caches de outra versão
/// são descartados (seção 7.4).
const versaoRegras = 2;

/// Estado completo do condomínio em tipos simples (JSON), na ordem em que
/// está na memória. Fica de fora só o que é de cada aparelho (quem está
/// logado e as tentativas de login).
Mapa estadoParaMapa(EstadoDemo e) => {
      'v': versaoFoto,
      'regras': versaoRegras,
      'inicializado': e.inicializado,
      if (e.exemplo != null) 'exemplo': e.exemplo,
      'nome': e.nome,
      'nomeCurto': e.nomeCurto,
      'fuso': e.fusoMinutos,
      'travas': e.travas.toMap(),
      'personalizadas': e.personalizadas.toList(),
      'recursos': e.recursos,
      'config': e.config.toMap(),
      'ultimoTick': dtMs(e.ultimoTick),
      'contador': e.contadorIds,
      'maquinas': [for (final m in e.maquinas.values) maquinaParaMapa(m)],
      'reservas': [for (final r in e.reservas.values) reservaParaMapa(r)],
      'ocorrencias': [for (final o in e.ocorrencias) ocorrenciaParaMapa(o)],
      'roupas': [for (final r in e.roupas) roupaParaMapa(r)],
      'noticias': [for (final n in e.noticias) noticiaParaMapa(n)],
      'tutoriais': [for (final t in e.tutoriais) tutorialParaMapa(t)],
      'sugestoes': [for (final s in e.sugestoes) sugestaoParaMapa(s)],
      'avisos': [for (final a in e.avisos) avisoParaMapa(a)],
      'apartamentos': [for (final a in e.apartamentos) apartamentoParaMapa(a)],
      'moradores': [for (final m in e.moradores) moradorParaMapa(m)],
      'fechamentos': [for (final f in e.fechamentos) fechamentoParaMapa(f)],
      'pedidos': [for (final p in e.pedidos) pedidoParaMapa(p)],
      'aguardando': {
        for (final en in e.aguardando.entries)
          en.key: {
            'r': en.value.reservaId,
            'a': en.value.aptoId,
            'd': dtMs(en.value.desde),
          },
      },
      'ocupadaAte': {
        for (final en in e.ocupadaAte.entries) en.key: dtMs(en.value),
      },
      'flags': e.flags.toList(),
      'votos': {
        for (final en in e.votos.entries) en.key: en.value.toList(),
      },
    };

/// Carrega [m] em [e] (que é limpo antes). Lança [FormatException] se a
/// foto for de outra versão.
void estadoDeMapa(EstadoDemo e, Map m) {
  if (m['v'] != versaoFoto || m['regras'] != versaoRegras) {
    throw const FormatException('Foto de outra versão');
  }
  List<T> lista<T>(String k, T Function(Mapa) f) => [
        for (final x in (m[k] as List? ?? const []))
          f(Map<String, dynamic>.from(x as Map)),
      ];
  e.limpar();
  e.inicializado = m['inicializado'] as bool? ?? true;
  e.exemplo = m['exemplo'] as String?;
  e.nome = m['nome'] as String? ?? '';
  e.nomeCurto = m['nomeCurto'] as String? ?? '';
  e.fusoMinutos = (m['fuso'] as num?)?.toInt() ?? -180;
  e.travas = TravasRegras.fromMap(m['travas']);
  e.personalizadas.addAll([
    for (final x in (m['personalizadas'] as List? ?? const [])) x as String,
  ]);
  e.recursos = {
    for (final en in (m['recursos'] as Map? ?? const {}).entries)
      en.key as String: en.value as bool,
  };
  e.config = configDeMapa(m['config']);
  e.ultimoTick = dtLerObrig(m['ultimoTick']);
  e.contadorIds = (m['contador'] as num?)?.toInt() ?? 0;
  for (final x in lista('maquinas', maquinaDeMapa)) {
    e.maquinas[x.id] = x;
  }
  for (final x in lista('reservas', reservaDeMapa)) {
    e.reservas[x.id] = x;
  }
  e.ocorrencias.addAll(lista('ocorrencias', ocorrenciaDeMapa));
  e.roupas.addAll(lista('roupas', roupaDeMapa));
  e.noticias.addAll(lista('noticias', noticiaDeMapa));
  e.tutoriais = lista('tutoriais', tutorialDeMapa);
  e.sugestoes.addAll(lista('sugestoes', sugestaoDeMapa));
  e.avisos.addAll(lista('avisos', avisoDeMapa));
  e.apartamentos.addAll(lista('apartamentos', apartamentoDeMapa));
  e.moradores.addAll(lista('moradores', moradorDeMapa));
  e.fechamentos.addAll(lista('fechamentos', fechamentoDeMapa));
  e.pedidos.addAll(lista('pedidos', pedidoDeMapa));
  for (final en in (m['aguardando'] as Map? ?? const {}).entries) {
    final v = en.value as Map;
    e.aguardando[en.key as String] = Aguardando(
      reservaId: v['r'] as String,
      aptoId: v['a'] as String,
      desde: dtLerObrig(v['d']),
    );
  }
  for (final en in (m['ocupadaAte'] as Map? ?? const {}).entries) {
    e.ocupadaAte[en.key as String] = dtLerObrig(en.value);
  }
  e.flags.addAll([for (final f in (m['flags'] as List? ?? const [])) f as String]);
  for (final en in (m['votos'] as Map? ?? const {}).entries) {
    e.votos[en.key as String] = {
      for (final x in en.value as List) x as String,
    };
  }
}

/// Foto pronta para gravar: JSON compactado (gzip) e o resumo (hash) que os
/// aparelhos usam para conferir se chegaram ao mesmo estado.
class FotoCompactada {
  FotoCompactada(this.bytes, this.hash);
  final Uint8List bytes;
  final String hash;

  static FotoCompactada de(Mapa estado) {
    final json = utf8.encode(jsonEncode(estado));
    return FotoCompactada(
      Uint8List.fromList(const GZipEncoder().encodeBytes(json)),
      sha256.convert(json).toString().substring(0, 24),
    );
  }

  static Map<String, dynamic> abrir(List<int> bytes) =>
      jsonDecode(utf8.decode(const GZipDecoder().decodeBytes(bytes)))
          as Map<String, dynamic>;

  /// Divide em partes de até [tamanho] bytes (limite de 1 MiB por
  /// documento do Firestore).
  List<Uint8List> partes([int tamanho = 900 * 1024]) => [
        for (var i = 0; i < bytes.length; i += tamanho)
          Uint8List.sublistView(
              bytes, i, i + tamanho > bytes.length ? bytes.length : i + tamanho),
      ];
}
