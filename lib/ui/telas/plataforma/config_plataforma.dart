import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
              const SizedBox(height: 12),
              TextField(controller: _whats, decoration: const InputDecoration(labelText: 'WhatsApp do suporte', helperText: 'Guardado. Ainda não aparece no app dos condomínios.')),
              const SizedBox(height: 12),
              TextField(controller: _email, decoration: const InputDecoration(labelText: 'E-mail do suporte', helperText: 'Guardado. Ainda não aparece no app dos condomínios.')),
              const SizedBox(height: 12),
              TextField(controller: _versao, decoration: const InputDecoration(labelText: 'Versão mínima do app', helperText: 'Guardada. O app ainda não confere a versão (próxima etapa).')),
              const SizedBox(height: 12),
              TextField(controller: _aviso, maxLines: 3, decoration: const InputDecoration(labelText: 'Aviso para todos os condomínios (opcional)', helperText: 'Guardado. A faixa nos apps ainda não foi feita (próxima etapa).', alignLabelWithHint: true)),
              const SizedBox(height: 18),
              Row(children: [
                BotaoAcao(
                  rotulo: 'Salvar',
                  icone: Icons.save_rounded,
                  expandir: false,
                  sucesso: 'Configurações salvas.',
                  onPressed: () => ref.read(plataformaRepositoryProvider)!.atualizarConfig(ConfigPlataforma(
                        enderecoSite: _site.text.trim(),
                        whatsappSuporte: _whats.text.trim(),
                        emailSuporte: _email.text.trim(),
                        versaoMinima: _versao.text.trim(),
                        avisoGeral: _aviso.text.trim(),
                      )),
                ),
              ]),
            ]),
          ),
        ),
        const SizedBox(height: 14),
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
