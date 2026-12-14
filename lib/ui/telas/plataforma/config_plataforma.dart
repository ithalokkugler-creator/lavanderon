import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/versao.dart';
import '../../dominio.dart';
import '../../tema/tema.dart';
import '../../widgets/base.dart';
import '../sindico/sindico_shell.dart';

/// Configurações gerais da plataforma.
class ConfigPlataformaTela extends ConsumerStatefulWidget {
  const ConfigPlataformaTela({super.key});
  @override
  ConsumerState<ConfigPlataformaTela> createState() => _ConfigPlataformaTelaState();
}

class _ConfigPlataformaTelaState extends ConsumerState<ConfigPlataformaTela> {
  final _site = TextEditingController();
  final _whats = TextEditingController();
  final _email = TextEditingController();
  final _versao = TextEditingController();
  final _aviso = TextEditingController();
  bool _carregado = false;

  @override
  void dispose() {
    for (final c in [_site, _whats, _email, _versao, _aviso]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cfg = ref.watch(configPlataformaProvider).value;
    if (cfg != null && !_carregado) {
      _carregado = true;
      _site.text = cfg.enderecoSite;
      _whats.text = cfg.whatsappSuporte;
      _email.text = cfg.emailSuporte;
      _versao.text = cfg.versaoMinima;
      _aviso.text = cfg.avisoGeral;
    }
    return PaginaSindico(
      titulo: 'Configurações',
      subtitulo: 'Valem para a plataforma inteira.',
      filhos: [
        ConteudoLimitado(
          largura: 640,
          child: CartaoBase(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              TextField(controller: _site, decoration: const InputDecoration(labelText: 'Endereço do app', helperText: 'Base dos links e QR dos condomínios.')),
              const SizedBox(height: 20),
              TextField(controller: _whats, decoration: const InputDecoration(labelText: 'WhatsApp do suporte', helperText: 'Com DDD. Aparece em "Falar com o suporte" na área do síndico.')),
              const SizedBox(height: 20),
              TextField(controller: _email, decoration: const InputDecoration(labelText: 'E-mail do suporte', helperText: 'Aparece em "Falar com o suporte" na área do síndico.')),
              const SizedBox(height: 20),
              TextField(controller: _versao, decoration: InputDecoration(labelText: 'Versão mínima do app', helperText: 'Quem estiver numa versão menor vê "Há uma versão nova". Publique o app antes de subir este número (hoje: $versaoApp).', helperMaxLines: 6)),
              const SizedBox(height: 20),
              TextField(controller: _aviso, maxLines: 3, decoration: const InputDecoration(labelText: 'Aviso geral (opcional)', helperText: 'Aparece numa faixa no alto do app de todos os condomínios, até você apagar.', helperMaxLines: 4, alignLabelWithHint: true)),
              const SizedBox(height: Medidas.espaco),
              Row(children: [
                BotaoAcao(
                  rotulo: 'Salvar',
                  icone: Icons.save_rounded,
                  expandir: false,
                  sucesso: 'Configurações salvas.',
                  onPressed: () async {
                    await ref.read(plataformaRepositoryProvider)!.atualizarConfig(ConfigPlataforma(
                          enderecoSite: _site.text.trim(),
                          whatsappSuporte: _whats.text.trim(),
                          emailSuporte: _email.text.trim(),
                          versaoMinima: _versao.text.trim(),
                          avisoGeral: _aviso.text.trim(),
                        ));
                    return true;
                  },
                ),
              ]),
            ]),
          ),
        ),
        const SizedBox(height: Medidas.espacoM),
        ConteudoLimitado(
          largura: 640,
          child: CartaoBase(
            cor: Cores.fundoDe(Cores.agua),
            child: const Text(
              'Quem é dono e quem é suporte da plataforma fica em plataforma/geral/admins (Firebase). Por enquanto, cadastre pelo console ou pela ferramenta tool/plataforma.dart.',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ),
      ],
    );
  }
}
