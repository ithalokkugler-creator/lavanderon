/// O que o navegador deixa fazer com notificações.
enum PermissaoNotificacao {
  /// O navegador não tem notificações (ex.: iPhone com o app aberto no Safari
  /// sem estar na tela de início).
  semSuporte,

  /// Ainda não perguntou.
  perguntar,
  permitida,

  /// A pessoa (ou o navegador) bloqueou: só muda nas configurações do site.
  negada,
}
