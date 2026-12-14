import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/navegador.dart';
import '../ui/dominio.dart';
import '../ui/telas/convite_tela.dart';
import '../ui/telas/entrada_tela.dart';
import '../ui/telas/morador/conduta_tela.dart';
import '../ui/telas/morador/conteudo_telas.dart';
import '../ui/telas/morador/inicio_tela.dart';
import '../ui/telas/morador/mais_telas.dart';
import '../ui/telas/morador/maquina_tela.dart';
import '../ui/telas/morador/reserva_tela.dart';
import '../ui/telas/morador/reservar_tela.dart';
import '../ui/telas/morador/shell_morador.dart';
import '../ui/telas/nao_encontrado_tela.dart';
import '../ui/telas/plataforma/auditoria_tela.dart';
import '../ui/telas/plataforma/condominios_tela.dart';
import '../ui/telas/plataforma/config_plataforma.dart';
import '../ui/telas/plataforma/ferramentas_tela.dart';
import '../ui/telas/plataforma/ficha_condominio.dart';
import '../ui/telas/plataforma/modelos_tela.dart';
import '../ui/telas/plataforma/novo_condominio.dart';
import '../ui/telas/plataforma/painel_plataforma.dart';
import '../ui/telas/plataforma/plataforma_shell.dart';
import '../ui/telas/sindico/sindico_equipe.dart';
import '../ui/telas/sindico/sindico_gestao.dart';
import '../ui/telas/sindico/sindico_moradores.dart';
import '../ui/telas/sindico/sindico_agenda.dart';
import '../ui/telas/sindico/sindico_maquinas.dart';
import '../ui/telas/sindico/sindico_operacao.dart';
import '../ui/telas/sindico/sindico_qr.dart';
import '../ui/telas/sindico/sindico_roupas.dart';
import '../ui/telas/sindico/sindico_sugestoes.dart';
import '../ui/telas/sindico/sindico_shell.dart';
import '../ui/telas/tablet/tablet_tela.dart';

/// Permissão que cada tela da área do síndico exige (painel, máquinas,
/// ocorrências, roupas e sugestões: toda a equipe vê; as ações dentro delas são
/// conferidas pelas regras do Firestore).
String? permissaoDaRota(String rota) => switch (rota) {
      '/sindico/agenda' => Permissoes.agendaVer,
      '/sindico/apartamentos' => Permissoes.apartamentosSuspender,
      '/sindico/moradores' => Permissoes.moradoresGerenciar,
      '/sindico/comunicados' => Permissoes.comunicadosPublicar,
      '/sindico/estatisticas' => Permissoes.estatisticasVer,
      '/sindico/config' => Permissoes.regrasEditar,
      '/sindico/equipe' => Permissoes.equipeGerenciar,
      '/sindico/qr' => Permissoes.maquinasOperar,
      _ => null,
    };

/// Tela que a pessoa queria abrir antes de entrar (ex.: o QR de uma
/// máquina). Só aceita telas do morador.
String? destinoDaEntrada(Uri uri) {
  final para = uri.queryParameters['para'];
  return para != null && para.startsWith('/m/') ? para : null;
}

/// Tela pedida no endereço com que a página foi aberta
/// (`.../c/vision/#/m/maquina/lav3`). O convite tem caminho próprio.
String? rotaDoLink(Uri base) {
  final r = base.fragment;
  return r.length > 1 && r.startsWith('/') && !r.startsWith('/convite')
      ? r
      : null;
}

/// Primeira tela do app. Na nuvem é a do endereço: a tela "carregando" o
/// apaga do navegador antes de as rotas existirem.
final rotaInicialProvider = Provider<String>((ref) => '/entrar');

/// Para onde mandar quem abriu [uri] (`null` = pode ficar).
///
/// [temPlataforma]: a Área da Plataforma está disponível neste aparelho.
/// [lembrada]: o aparelho lembra a pessoa (nuvem), então quem já entrou não
/// vê a tela de entrada de novo.
String? redirecionar(Uri uri, Sessao s,
    {bool temPlataforma = false, bool lembrada = false}) {
  final p = uri.path;
  // O tablet da parede só sai do painel pelo menu, com o PIN.
  if (s.perfil == Perfil.tablet) return p == '/tablet' ? null : '/tablet';
  final equipe = s.perfil == Perfil.sindico && s.adminNome != null;
  final morador = s.perfil == Perfil.morador && s.morador != null;
  // Dono/suporte da CicloCerto com a Área da Plataforma disponível.
  final plataforma =
      equipe && (s.membro?.plataforma ?? false) && temPlataforma;
  final inicio = plataforma ? '/plataforma/painel' : '/sindico/painel';
  if (p == '/' || p.isEmpty) {
    return equipe ? inicio : (morador ? '/m/inicio' : '/entrar');
  }
  if (p == '/entrar') {
    // Equipe logada com e-mail (nuvem) vai direto ao painel.
    if (equipe && s.membro != null) return inicio;
    if (morador && lembrada) return destinoDaEntrada(uri) ?? '/m/inicio';
  }
  if (p.startsWith('/plataforma') && !plataforma) return '/entrar';
  if (p.startsWith('/m/') && !morador) {
    return Uri(path: '/entrar', queryParameters: {'para': uri.toString()})
        .toString();
  }
  if (p.startsWith('/sindico') && !equipe) return '/entrar';
  final exigida = permissaoDaRota(p);
  if (exigida != null && !s.pode(exigida)) return '/sindico/painel';
  if (p.startsWith('/tablet')) return '/entrar';
  return null;
}

/// O voltar do navegador (e do Android) com uma folha ou janela aberta fecha
/// só a folha. Sem isto a tela de trás mudava e a folha ficava na frente.
///
/// Na primeira tela não há para onde voltar: o voltar sairia do app sem nem
/// avisar. Por isso, ao abrir algo ali, o histórico ganha um passo a mais.
class VoltarFechaFolha extends NavigatorObserver with WidgetsBindingObserver {
  late final GoRouter _rotas;
  bool _passoExtra = false;

  // ignore: use_setters_to_change_properties
  void ligar(GoRouter rotas) => _rotas = rotas;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is! PopupRoute || !noComecoDoHistorico()) return;
    _passoExtra = true;
    final atual = _rotas.routeInformationProvider.value;
    SystemNavigator.routeInformationUpdated(uri: atual.uri, state: atual.state);
  }

  @override
  Future<bool> didPushRouteInformation(RouteInformation routeInformation) async {
    final nav = _rotas.configuration.navigatorKey.currentState;
    if (nav == null) return false;
    var aberta = false;
    nav.popUntil((r) {
      aberta = r is PopupRoute;
      return true;
    });
    if (!aberta) {
      // Gastou o passo a mais sem nada aberto: segue para fora, como quem
      // aperta voltar na primeira tela espera.
      if (_passoExtra && noComecoDoHistorico() && routeInformation.uri == _rotas.routeInformationProvider.value.uri) {
        _passoExtra = false;
        voltarUmPasso();
      }
      return false;
    }
    // Endereço digitado não traz estado: aí a pessoa quer mesmo ir para lá.
    if (routeInformation.state == null) {
      nav.popUntil((r) => r is! PopupRoute);
      return false;
    }
    await nav.maybePop();
    // O navegador já voltou um passo: o endereço acompanha a tela que ficou.
    final atual = _rotas.routeInformationProvider.value;
    await SystemNavigator.routeInformationUpdated(uri: atual.uri, state: atual.state);
    return true;
  }
}

/// Rotas do CicloCerto. Usa a estratégia de URL com "#" (padrão do Flutter Web),
/// que funciona no GitHub Pages sem configuração de servidor.
final routerProvider = Provider<GoRouter>((ref) {
  // Telas abertas por cima (`push`) também mudam o endereço: o voltar do
  // navegador e o do Android andam pelo mesmo caminho da tela.
  GoRouter.optionURLReflectsImperativeAPIs = true;
  final mudou = ValueNotifier(0);
  ref.listen(sessaoProvider, (_, _) => mudou.value++);
  ref.onDispose(mudou.dispose);

  Page<void> semTransicao(Widget w, GoRouterState s) => NoTransitionPage(key: s.pageKey, child: w);

  final voltar = VoltarFechaFolha();
  final rotas = GoRouter(
    observers: [voltar],
    initialLocation: ref.read(rotaInicialProvider),
    refreshListenable: mudou,
    redirect: (context, state) => redirecionar(
      state.uri,
      ref.read(sessaoProvider),
      temPlataforma: ref.read(plataformaRepositoryProvider) != null,
      lembrada: ref.read(memoriaSessaoProvider) != null,
    ),
    errorBuilder: (_, _) => const PaginaNaoEncontrada(),
    routes: [
      GoRoute(path: '/entrar', builder: (_, s) => EntradaTela(destino: destinoDaEntrada(s.uri))),
      GoRoute(path: '/tablet', builder: (_, _) => const TabletTela()),
      GoRoute(path: '/convite/:token', builder: (_, s) => ConviteTela(token: s.pathParameters['token']!)),
      ShellRoute(
        builder: (context, state, child) => ShellPlataforma(local: state.uri.path, child: child),
        routes: [
          GoRoute(path: '/plataforma/painel', pageBuilder: (_, s) => semTransicao(const PainelPlataformaTela(), s)),
          GoRoute(path: '/plataforma/condominios', pageBuilder: (_, s) => semTransicao(const CondominiosTela(), s)),
          GoRoute(path: '/plataforma/novo', pageBuilder: (_, s) => semTransicao(const NovoCondominioTela(), s)),
          GoRoute(path: '/plataforma/condominio/:id', pageBuilder: (_, s) => semTransicao(FichaCondominioTela(condoId: s.pathParameters['id']!), s)),
          GoRoute(path: '/plataforma/ferramentas', pageBuilder: (_, s) => semTransicao(const FerramentasTela(), s)),
          GoRoute(path: '/plataforma/modelos', pageBuilder: (_, s) => semTransicao(const ModelosTela(), s)),
          GoRoute(path: '/plataforma/auditoria', pageBuilder: (_, s) => semTransicao(const AuditoriaTela(), s)),
          GoRoute(path: '/plataforma/config', pageBuilder: (_, s) => semTransicao(const ConfigPlataformaTela(), s)),
        ],
      ),
      ShellRoute(
        builder: (context, state, child) => ShellMorador(local: state.uri.path, child: child),
        routes: [
          GoRoute(path: '/m/inicio', pageBuilder: (_, s) => semTransicao(const InicioTela(), s)),
          GoRoute(
            path: '/m/reservar',
            pageBuilder: (_, s) => semTransicao(
              ReservarTela(key: ValueKey(s.uri.query), tipoInicial: s.uri.queryParameters['tipo'] == 'secadora' ? TipoMaquina.secadora : (s.uri.queryParameters['tipo'] == 'lavadora' ? TipoMaquina.lavadora : null)),
              s,
            ),
          ),
          GoRoute(path: '/m/noticias', pageBuilder: (_, s) => semTransicao(const NoticiasTela(), s)),
          GoRoute(path: '/m/tutoriais', pageBuilder: (_, s) => semTransicao(const TutoriaisTela(), s)),
          GoRoute(path: '/m/mais', pageBuilder: (_, s) => semTransicao(const MaisTela(), s)),
          GoRoute(path: '/m/maquina/:id', builder: (_, s) => MaquinaTela(maquinaId: s.pathParameters['id']!)),
          GoRoute(path: '/m/reserva/:id', builder: (_, s) => ReservaTela(reservaId: s.pathParameters['id']!)),
          GoRoute(path: '/m/noticia/:id', builder: (_, s) => NoticiaTela(id: s.pathParameters['id']!)),
          GoRoute(path: '/m/tutorial/:id', builder: (_, s) => TutorialTela(id: s.pathParameters['id']!)),
          GoRoute(path: '/m/reservas', builder: (_, _) => const MinhasReservasTela()),
          GoRoute(path: '/m/historico', builder: (_, _) => const HistoricoTela()),
          GoRoute(path: '/m/avisos', builder: (_, _) => const AvisosTela()),
          GoRoute(path: '/m/roupas', builder: (_, _) => const RoupasTela()),
          GoRoute(path: '/m/ocorrencias', builder: (_, _) => const OcorrenciasMoradorTela()),
          GoRoute(path: '/m/conduta', builder: (_, _) => const CondutaTela()),
          GoRoute(path: '/m/sugestoes', builder: (_, _) => const SugestoesTela()),
        ],
      ),
      ShellRoute(
        builder: (context, state, child) => ShellSindico(local: state.uri.path, child: child),
        routes: [
          GoRoute(path: '/sindico/painel', pageBuilder: (_, s) => semTransicao(const PainelSindicoTela(), s)),
          GoRoute(path: '/sindico/agenda', pageBuilder: (_, s) => semTransicao(const AgendaSindicoTela(), s)),
          GoRoute(path: '/sindico/maquinas', pageBuilder: (_, s) => semTransicao(const MaquinasSindicoTela(), s)),
          GoRoute(path: '/sindico/qr', pageBuilder: (_, s) => semTransicao(const QrSindicoTela(), s)),
          GoRoute(path: '/sindico/roupas', pageBuilder: (_, s) => semTransicao(const RoupasSindicoTela(), s)),
          GoRoute(path: '/sindico/sugestoes', pageBuilder: (_, s) => semTransicao(const SugestoesSindicoTela(), s)),
          GoRoute(path: '/sindico/ocorrencias', pageBuilder: (_, s) => semTransicao(const OcorrenciasSindicoTela(), s)),
          GoRoute(path: '/sindico/apartamentos', pageBuilder: (_, s) => semTransicao(const ApartamentosSindicoTela(), s)),
          GoRoute(path: '/sindico/moradores', pageBuilder: (_, s) => semTransicao(const MoradoresSindicoTela(), s)),
          GoRoute(path: '/sindico/comunicados', pageBuilder: (_, s) => semTransicao(const ComunicadosSindicoTela(), s)),
          GoRoute(path: '/sindico/estatisticas', pageBuilder: (_, s) => semTransicao(const EstatisticasSindicoTela(), s)),
          GoRoute(path: '/sindico/config', pageBuilder: (_, s) => semTransicao(const ConfigSindicoTela(), s)),
          GoRoute(path: '/sindico/equipe', pageBuilder: (_, s) => semTransicao(const EquipeSindicoTela(), s)),
        ],
      ),
    ],
  );
  // Antes de a tela ligar as rotas, para ouvir o navegador primeiro.
  voltar.ligar(rotas);
  WidgetsBinding.instance.addObserver(voltar);
  ref.onDispose(() => WidgetsBinding.instance.removeObserver(voltar));
  return rotas;
});
