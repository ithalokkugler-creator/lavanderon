import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lavanderon/data/demo/seed_definicao.dart' show definicaoNova;

import '../../../core/texto.dart' show qtd;
import '../../dominio.dart';
import '../../tema/tema.dart';
import '../../widgets/base.dart';
import '../sindico/sindico_shell.dart';

/// Assistente "Novo condomínio" (cenário 1 da seção 3.4): nome e código →
/// estrutura → máquinas → regras → síndico → criar.
class NovoCondominioTela extends ConsumerStatefulWidget {
  const NovoCondominioTela({super.key});
  @override
  ConsumerState<NovoCondominioTela> createState() => _NovoCondominioTelaState();
}

class _NovoCondominioTelaState extends ConsumerState<NovoCondominioTela> {
  int _passo = 0;

  // 1. Nome
  final _nome = TextEditingController();
  final _curto = TextEditingController();
  final _codigo = TextEditingController();
  bool _codigoEditado = false;
  int _fuso = -180;

  // 2. Estrutura
  bool _porLista = false;
  final _blocos = TextEditingController();
  final _andarDe = TextEditingController(text: '1');
  final _andarAte = TextEditingController(text: '6');
  final _finalDe = TextEditingController(text: '1');
  final _finalAte = TextEditingController(text: '4');
  final _naoExistem = TextEditingController();
  final _lista = TextEditingController();

  // 3. Máquinas
  final _lavadoras = TextEditingController(text: '3');
  final _secadoras = TextEditingController(text: '3');
  final _cicloLav = TextEditingController(text: '45');
  final _cicloSec = TextEditingController(text: '60');

  // 4. Regras
  String? _modeloId;

  // 5. Síndico
  final _sindicoNome = TextEditingController();
  final _sindicoEmail = TextEditingController();

  @override
  void dispose() {
    for (final c in [_nome, _curto, _codigo, _blocos, _andarDe, _andarAte, _finalDe, _finalAte, _naoExistem, _lista, _lavadoras, _secadoras, _cicloLav, _cicloSec, _sindicoNome, _sindicoEmail]) {
      c.dispose();
    }
    super.dispose();
  }

  int _int(TextEditingController c) => int.tryParse(c.text.trim()) ?? 0;

  List<Apartamento> get _apartamentos {
    if (_porLista) return apartamentosDeLista(_lista.text);
    final de = _int(_andarDe), ate = _int(_andarAte), fde = _int(_finalDe), fate = _int(_finalAte);
    if (de < 0 || ate < de || fde < 1 || fate < fde || ate > 60 || fate > 40) return const [];
    return gerarApartamentos(
      blocos: [for (final b in _blocos.text.split(RegExp(r'[,;\s]+'))) if (b.trim().isNotEmpty) b.trim().toUpperCase()],
      andarDe: de,
      andarAte: ate,
      finalDe: fde,
      finalAte: fate,
      naoExistem: {for (final x in _naoExistem.text.split(RegExp(r'[,;\n]+'))) if (x.trim().isNotEmpty) x.trim()},
    );
  }

  ModeloRegras? _modelo(List<ModeloRegras> modelos) =>
      modelos.where((m) => m.id == _modeloId).firstOrNull ?? modelos.where((m) => m.padrao).firstOrNull ?? modelos.firstOrNull;

  String? _problema(int passo) {
    switch (passo) {
      case 0:
        if (_nome.text.trim().isEmpty || _curto.text.trim().isEmpty) return 'Preencha o nome e o nome curto.';
        if (!codigoValido(_codigo.text.trim())) return 'O código usa de 3 a 30 letras minúsculas, números ou hífen.';
        final existe = (ref.read(condominiosPlataformaProvider).value ?? const []).any((c) => c.id == _codigo.text.trim());
        if (existe) return 'Já existe um condomínio com esse código.';
      case 1:
        if (_apartamentos.isEmpty) return 'Confira a estrutura: nenhum apartamento gerado.';
      case 2:
        if (_int(_lavadoras) + _int(_secadoras) == 0) return 'Coloque pelo menos uma máquina.';
        if (_int(_lavadoras) > 30 || _int(_secadoras) > 30) return 'No máximo 30 máquinas de cada tipo.';
        if (_int(_cicloLav) < 10 || _int(_cicloSec) < 10) return 'Confira o tempo do ciclo (em minutos).';
      case 4:
        final temEmail = _sindicoEmail.text.trim().isNotEmpty;
        if (temEmail != _sindicoNome.text.trim().isNotEmpty) return 'Preencha nome e e-mail do síndico (ou deixe os dois em branco).';
    }
    return null;
  }

  void _avancar() {
    final p = _problema(_passo);
    if (p != null) {
      mostrarErro(context, AppErro('PASSO', p));
      return;
    }
    if (_passo < 5) setState(() => _passo++);
  }

  Future<bool> _criar(List<ModeloRegras> modelos) async {
    for (var i = 0; i < 5; i++) {
      final p = _problema(i);
      if (p != null) {
        setState(() => _passo = i);
        throw AppErro('PASSO', p);
      }
    }
    final plataforma = ref.read(plataformaRepositoryProvider)!;
    final modelo = _modelo(modelos);
    final ciclos = (_int(_cicloLav), _int(_cicloSec));
    final definicao = definicaoNova(
      nome: _nome.text.trim(),
      nomeCurto: _curto.text.trim(),
      fusoMinutos: _fuso,
      apartamentos: _apartamentos,
      maquinas: gerarMaquinas(lavadoras: _int(_lavadoras), secadoras: _int(_secadoras), cicloLavadoraMin: ciclos.$1, cicloSecadoraMin: ciclos.$2),
      config: modelo?.config ?? const ConfigRegras(),
      travas: modelo?.travas ?? TravasRegras.padrao,
      agora: DateTime.now(),
    );
    final id = await plataforma.criarCondominio(NovoCondominio(
      codigo: _codigo.text.trim(),
      definicao: definicao,
      sindico: _sindicoEmail.text.trim().isEmpty
          ? null
          : NovoConvite(email: _sindicoEmail.text, nome: _sindicoNome.text, papel: 'sindico'),
    ));
    if (!mounted) return true;
    mostrarSucesso(context, 'Condomínio criado. Agora mande o link e o convite.');
    context.go('/plataforma/condominio/$id');
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final modelos = ref.watch(modelosProvider).value ?? const <ModeloRegras>[];
    final aptos = _apartamentos;
    final modelo = _modelo(modelos);

    Step passo(String titulo, String? resumo, Widget conteudo, int i) => Step(
          title: Text(titulo, style: const TextStyle(fontWeight: FontWeight.w800)),
          subtitle: _passo > i && resumo != null ? Text(resumo) : null,
          state: _passo > i ? StepState.complete : StepState.indexed,
          isActive: _passo >= i,
          // Espaço em cima para o rótulo flutuante dos campos não ser cortado.
          content: Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Align(alignment: Alignment.centerLeft, child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 620), child: conteudo)),
          ),
        );

    return PaginaSindico(
      titulo: 'Novo condomínio',
      subtitulo: 'Sai pronto: link, QR para o cartaz e convite do síndico.',
      filhos: [
        CartaoBase(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Stepper(
            physics: const NeverScrollableScrollPhysics(),
            currentStep: _passo,
            onStepTapped: (i) => setState(() => _passo = i),
            onStepContinue: _avancar,
            onStepCancel: _passo == 0 ? null : () => setState(() => _passo--),
            controlsBuilder: (context, d) => Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Wrap(spacing: Medidas.espacoP, runSpacing: Medidas.espacoP, crossAxisAlignment: WrapCrossAlignment.center, children: [
                if (d.stepIndex < 5)
                  FilledButton(onPressed: d.onStepContinue, child: const Text('Continuar'))
                else
                  BotaoAcao(rotulo: 'Criar condomínio', icone: Icons.check_rounded, expandir: false, onPressed: () => _criar(modelos)),
                if (d.stepIndex > 0) TextButton(onPressed: d.onStepCancel, child: const Text('Voltar')),
              ]),
            ),
            steps: [
              passo('Nome e código', '${_nome.text} · /c/${_codigo.text}', _passoNome(), 0),
              passo('Apartamentos', qtd(aptos.length, 'apartamento'), _passoEstrutura(aptos), 1),
              passo('Máquinas', '${qtd(_int(_lavadoras), 'lavadora')} e ${qtd(_int(_secadoras), 'secadora')}', _passoMaquinas(), 2),
              passo('Regras', modelo?.nome, _passoRegras(modelos, modelo), 3),
              passo('Síndico', _sindicoEmail.text.trim().isEmpty ? 'Sem convite agora' : _sindicoEmail.text.trim(), _passoSindico(), 4),
              passo('Conferir e criar', null, _passoResumo(aptos, modelo), 5),
            ],
          ),
        ),
      ],
    );
  }

  Widget _passoNome() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(
          controller: _nome,
          decoration: const InputDecoration(labelText: 'Nome do condomínio', hintText: 'Residencial Aurora'),
          onChanged: (v) => setState(() {
            if (!_codigoEditado) {
              final palavras = v.trim().split(RegExp(r'\s+'));
              final curto = palavras.length > 1 ? palavras.sublist(1).join(' ') : v.trim();
              _curto.text = curto;
              _codigo.text = sugerirCodigo(curto);
            }
          }),
        ),
        const SizedBox(height: Medidas.espacoM),
        TextField(
          controller: _curto,
          decoration: const InputDecoration(labelText: 'Nome curto', helperText: 'Aparece como "Lavanderia do Aurora".'),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: Medidas.espacoM),
        TextField(
          controller: _codigo,
          decoration: const InputDecoration(labelText: 'Código', prefixText: '/c/', helperText: 'Vai no link e é digitado pelos moradores. Não muda depois.'),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[a-z0-9-]'))],
          onChanged: (_) => setState(() => _codigoEditado = true),
        ),
        const SizedBox(height: Medidas.espacoM),
        DropdownButtonFormField<int>(
          isExpanded: true,
          initialValue: _fuso,
          decoration: const InputDecoration(labelText: 'Fuso horário'),
          items: const [
            DropdownMenuItem(value: -120, child: Text('Fernando de Noronha (UTC−2)')),
            DropdownMenuItem(value: -180, child: Text('Brasília (UTC−3)')),
            DropdownMenuItem(value: -240, child: Text('Manaus, Cuiabá (UTC−4)')),
            DropdownMenuItem(value: -300, child: Text('Acre (UTC−5)')),
          ],
          onChanged: (v) => setState(() => _fuso = v ?? -180),
        ),
      ]);

  Widget _numero(TextEditingController c, String rotulo, {double largura = 124}) => SizedBox(
        // Com a letra do aparelho grande, o rótulo não cabia na caixa.
        width: largura * (MediaQuery.textScalerOf(context).scale(16) / 16).clamp(1, 2),
        child: TextField(
          controller: c,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(labelText: rotulo),
          onChanged: (_) => setState(() {}),
        ),
      );

  Widget _passoEstrutura(List<Apartamento> aptos) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: false, label: Text('Andares × finais'), icon: Icon(Icons.grid_view_rounded)),
            ButtonSegment(value: true, label: Text('Colar lista'), icon: Icon(Icons.list_alt_rounded)),
          ],
          selected: {_porLista},
          onSelectionChanged: (s) => setState(() => _porLista = s.first),
        ),
        const SizedBox(height: Medidas.espacoM),
        if (!_porLista) ...[
          TextField(
            controller: _blocos,
            decoration: const InputDecoration(labelText: 'Blocos (opcional)', hintText: 'A, B', helperText: 'Em branco = prédio sem blocos.'),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: Medidas.espacoM),
          Wrap(spacing: 12, runSpacing: 12, children: [
            _numero(_andarDe, 'Do andar'),
            _numero(_andarAte, 'Até o andar'),
            _numero(_finalDe, 'Do final'),
            _numero(_finalAte, 'Até o final'),
          ]),
          const SizedBox(height: Medidas.espacoM),
          TextField(
            controller: _naoExistem,
            decoration: const InputDecoration(labelText: 'Não existem (opcional)', hintText: '104, A-801'),
            onChanged: (_) => setState(() {}),
          ),
        ] else
          TextField(
            controller: _lista,
            minLines: 5,
            maxLines: 10,
            decoration: const InputDecoration(labelText: 'Um apartamento por linha', hintText: 'A-101\nA-102\nCasa 7', alignLabelWithHint: true),
            onChanged: (_) => setState(() {}),
          ),
        const SizedBox(height: Medidas.espacoM),
        Text(
          aptos.isEmpty
              ? 'Nenhum apartamento ainda.'
              : '${qtd(aptos.length, 'apartamento')}: ${aptos.take(6).map((a) => a.rotulo).join(', ')}${aptos.length > 6 ? ' … ${aptos.last.rotulo}' : ''}',
          style: TextStyle(fontWeight: FontWeight.w800, color: aptos.isEmpty ? Cores.problema : Cores.marca),
        ),
      ]);

  Widget _passoMaquinas() => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 12, runSpacing: 12, children: [
          _numero(_lavadoras, 'Lavadoras'),
          _numero(_secadoras, 'Secadoras'),
          _numero(_cicloLav, 'Ciclo lavadora (min)', largura: 190),
          _numero(_cicloSec, 'Ciclo secadora (min)', largura: 190),
        ]),
        const SizedBox(height: Medidas.espacoP),
        const Text('Dá para renomear as máquinas e ajustar os ciclos depois, na área do síndico.', style: TextStyle(color: Cores.textoSuave, fontSize: 13)),
      ]);

  Widget _passoRegras(List<ModeloRegras> modelos, ModeloRegras? escolhido) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        RadioGroup<String>(
          groupValue: escolhido?.id,
          onChanged: (v) => setState(() => _modeloId = v),
          child: Column(children: [
            for (final m in modelos)
              RadioListTile<String>(
                value: m.id,
                contentPadding: EdgeInsets.zero,
                title: Text(m.nome, style: const TextStyle(fontWeight: FontWeight.w800)),
                subtitle: TextoPartes(
                  '${m.descricao}\n${qtd(m.config.lavagensSemana, 'lavagem', 'lavagens')}/semana · ${m.config.lavagensDia}/dia · tolerância ${m.config.toleranciaMin} min · até ${qtd(m.config.futurasMax, 'reserva futura', 'reservas futuras')}',
                ),
                isThreeLine: true,
              ),
          ]),
        ),
        const Text('As faixas que o síndico pode usar vêm do modelo. Dá para mudar depois na ficha.', style: TextStyle(color: Cores.textoSuave, fontSize: 13)),
      ]);

  Widget _passoSindico() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const TextoPartes('Com e-mail, o convite sai pronto para mandar pelo WhatsApp. Pode deixar para depois.', style: TextStyle(color: Cores.textoSuave)),
        const SizedBox(height: Medidas.espacoM),
        TextField(controller: _sindicoNome, decoration: const InputDecoration(labelText: 'Nome do síndico'), onChanged: (_) => setState(() {})),
        const SizedBox(height: Medidas.espacoM),
        TextField(controller: _sindicoEmail, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'E-mail do síndico'), onChanged: (_) => setState(() {})),
      ]);

  Widget _passoResumo(List<Apartamento> aptos, ModeloRegras? modelo) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        LinhaInfo(Icons.apartment_rounded, '${_nome.text.trim()} (${_curto.text.trim()}) · /c/${_codigo.text.trim()}'),
        LinhaInfo(Icons.door_front_door_rounded, qtd(aptos.length, 'apartamento')),
        LinhaInfo(Icons.local_laundry_service_rounded, '${qtd(_int(_lavadoras), 'lavadora')} e ${qtd(_int(_secadoras), 'secadora')}'),
        LinhaInfo(Icons.rule_rounded, 'Regras: ${modelo?.nome ?? 'Padrão CicloCerto'}'),
        LinhaInfo(Icons.mail_rounded, _sindicoEmail.text.trim().isEmpty ? 'Sem convite de síndico agora' : 'Convite para ${_sindicoNome.text.trim()} <${_sindicoEmail.text.trim()}>'),
      ]);
}
