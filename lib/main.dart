import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'app/app.dart';
import 'app/app_nuvem.dart';
import 'app/ligacao.dart';
import 'local/app_local.dart';

const ambiente = String.fromEnvironment('AMBIENTE', defaultValue: 'demo');

Future<void> main() async {
  LigacaoCicloCerto();
  await initializeDateFormatting('pt_BR');
  runApp(switch (ambiente) {
    'demo' => const ProviderScope(child: LavanderonApp()),
    'nuvem' => const AppNuvem(),
    'local' || 'piloto' || 'producao' => const AppLocal(),
    _ => const MaterialApp(
      home: Scaffold(
        body: Center(
          child: Text('Ambiente inválido. Verifique a configuração.'),
        ),
      ),
    ),
  });
}
