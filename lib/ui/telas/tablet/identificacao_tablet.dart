import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../dominio.dart';
import '../../tema/tema.dart';
import '../../widgets/base.dart';

/// Identificação rápida no tablet: (bloco →) andar → apartamento → primeiro
/// nome (seção 7.5). Os passos saem da estrutura do condomínio.
Future<Morador?> mostrarIdentificacaoTablet(BuildContext context) => showDialog<Morador>(
      context: context,
      barrierDismissible: true,
      builder: (_) => const Dialog(insetPadding: EdgeInsets.all(24), child: _Identificacao()),
    );

/// Apartamento suspenso: só quem se identificou vê, e sem dizer o motivo.
Future<void> avisarFaleComSindico(BuildContext context) => showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Fale com o síndico'),
        content: const SizedBox(width: 420, child: Text('No momento não dá para usar ou reservar máquinas por este apartamento. O síndico explica e resolve com você.')),
        actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Entendi'))],
      ),
    );

class _Identificacao extends ConsumerStatefulWidget {
  const _Identificacao();
  @override
  ConsumerState<_Identificacao> createState() => _IdentificacaoState();
}

class _IdentificacaoState extends ConsumerState<_Identificacao> {
  /// Escolhas feitas até aqui. `''` = condomínio sem blocos.
  String? _bloco;
  int? _andar;
  String? _apto;
  final _nome = TextEditingController();
  final _busca = TextEditingController();
  String? _erro;
  bool _ocupado = false;

  @override
  void dispose() {
    _nome.dispose();
    _busca.dispose();
    super.dispose();
  }

  Future<void> _entrar() async {
    if (_apto == null || _nome.text.trim().isEmpty) return;
    setState(() {
      _ocupado = true;
      _erro = null;
    });
    try {
      final m = await ref.read(lavanderonRepositoryProvider).entrar(_apto!, _nome.text);
      if (mounted) Navigator.pop(context, m);
    } on AppErro catch (e) {
      setState(() => _erro = e.mensagem);
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final todos = (ref.watch(apartamentosProvider).value ?? const <Apartamento>[]).toList()
      ..sort((a, b) => a.ordem != b.ordem ? a.ordem.compareTo(b.ordem) : a.id.compareTo(b.id));
    final t = Theme.of(context).textTheme;

    // Passos montados pela estrutura: bloco (se houver mais de um) → andar
    // (se houver andares) → apartamento → nome. Casas: lista com busca.
    final blocos = todos.map((a) => a.bloco ?? '').toSet().toList()..sort();
    final temBlocos = blocos.length > 1;
    final bloco = temBlocos ? _bloco : (blocos.isEmpty ? '' : blocos.first);
    final doBloco = todos.where((a) => (a.bloco ?? '') == bloco).toList();
    final andares = doBloco.map((a) => a.andar).where((n) => n > 0).toSet().toList()..sort();
    final porAndar = andares.isNotEmpty && doBloco.every((a) => a.andar > 0);
    final noAndar = porAndar ? doBloco.where((a) => a.andar == _andar).toList() : doBloco;

    final passos = [if (temBlocos) 'bloco', if (porAndar) 'andar', 'apto', 'nome'];
    final atual = _apto != null
        ? 'nome'
        : (temBlocos && _bloco == null)
            ? 'bloco'
            : (porAndar && _andar == null)
                ? 'andar'
                : 'apto';
    final passo = passos.indexOf(atual) + 1;
    final rotuloApto = todos.firstWhereOrNull((a) => a.id == _apto)?.rotulo ?? _apto;

    void voltar() => setState(() {
          _erro = null;
          switch (atual) {
            case 'nome':
              _apto = null;
            case 'apto':
              if (porAndar) {
                _andar = null;
              } else {
                _bloco = null;
              }
            case 'andar':
              _bloco = null;
          }
        });

    final filtro = _busca.text.trim().toLowerCase();
    final listaApto = noAndar.where((a) => filtro.isEmpty || a.rotulo.toLowerCase().contains(filtro)).toList();

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 720),
      child: Padding(
        padding: EdgeInsets.all(Medidas.baixa(context) ? Medidas.espaco : Medidas.espacoG),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            if (passo > 1) IconButton(tooltip: 'Voltar', onPressed: voltar, icon: const Icon(Icons.arrow_back_rounded)),
            Expanded(
              child: Text(switch (atual) {
                'bloco' => 'Qual o seu bloco?',
                'andar' => 'Qual o seu andar?',
                'apto' => porAndar ? 'Qual o seu apartamento?' : 'Qual a sua unidade?',
                _ => 'Apartamento $rotuloApto: seu primeiro nome',
              }, style: t.headlineSmall),
            ),
            IconButton(tooltip: 'Fechar', onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded)),
          ]),
          const SizedBox(height: 6),
          TextoPartes('Passo $passo de ${passos.length} · nada fica salvo neste tablet', style: const TextStyle(color: Cores.textoSuave, fontWeight: FontWeight.w700)),
          const SizedBox(height: Medidas.espaco),
          // Só as opções rolam: o título e o "voltar" ficam sempre à vista,
          // mesmo com o teclado aberto.
          Flexible(child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (atual == 'bloco')
            _Teclas(largura: 170, altura: 84, children: [
              for (final b in blocos) _Tecla(texto: b, sub: 'bloco', onTap: () => setState(() => _bloco = b)),
            ]),
          if (atual == 'andar')
            _Teclas(largura: 230, altura: 92, children: [
              for (final a in andares) _Tecla(texto: '$aº', sub: 'andar', onTap: () => setState(() => _andar = a)),
            ]),
          if (atual == 'apto') ...[
            if (!porAndar && noAndar.length > 20) ...[
              TextField(
                controller: _busca,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Buscar'),
              ),
              const SizedBox(height: Medidas.espacoM),
            ],
            _Teclas(largura: 136, altura: 72, children: [
              for (final ap in listaApto)
                _Tecla(
                  texto: ap.rotulo,
                  // Suspenso aparece igual aos outros: o tablet fica na
                  // parede, à vista dos vizinhos.
                  sub: ap.existe ? null : 'não existe',
                  habilitado: ap.existe,
                  onTap: () => setState(() => _apto = ap.id),
                ),
            ]),
          ],
          if (atual == 'nome') ...[
            TextField(
              controller: _nome,
              autofocus: true,
              style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
              textCapitalization: TextCapitalization.words,
              onSubmitted: (_) => _entrar(),
              decoration: InputDecoration(hintText: 'Ex.: Maria', errorText: _erro),
            ),
            const SizedBox(height: Medidas.espaco),
            FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(60)),
                onPressed: _ocupado ? null : _entrar,
                icon: _ocupado ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white)) : const Icon(Icons.login_rounded),
                label: const Text('Continuar', style: TextStyle(fontSize: 18)),
            ),
            if (ref.watch(condominioProvider).value?.demonstracao ?? false) ...[
              const SizedBox(height: 10),
              const Text('Demonstração: 302 Maria · 410 Carlos · 105 Ana', textAlign: TextAlign.center, style: TextStyle(color: Cores.textoFraco, fontWeight: FontWeight.w700)),
            ],
          ],
          ]))),
        ]),
      ),
    );
  }
}

/// Grade de teclas grandes, com a altura contada pela letra do aparelho.
class _Teclas extends StatelessWidget {
  const _Teclas({required this.largura, required this.altura, required this.children});

  /// Maior largura de cada tecla.
  final double largura, altura;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => GridView(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: largura,
          mainAxisExtent: altura * (MediaQuery.textScalerOf(context).scale(10) / 10).clamp(1, 2),
          mainAxisSpacing: Medidas.espacoM,
          crossAxisSpacing: Medidas.espacoM,
        ),
        children: children,
      );
}

class _Tecla extends StatelessWidget {
  const _Tecla({required this.texto, required this.onTap, this.sub, this.habilitado = true});
  final String texto;
  final String? sub;
  final VoidCallback onTap;
  final bool habilitado;
  @override
  Widget build(BuildContext context) => Opacity(
        opacity: habilitado ? 1 : 0.35,
        child: CartaoBase(
          onTap: habilitado ? onTap : null,
          raio: Medidas.raioMedio,
          padding: EdgeInsets.zero,
          child: Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(texto, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
              if (sub != null) Text(sub!, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Cores.textoSuave)),
            ]),
          ),
        ),
      );
}
