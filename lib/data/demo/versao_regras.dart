/// Versão das regras do motor. Suba quando uma mudança no código fizer as
/// mesmas ações darem resultados diferentes: fotos e caches de outra versão
/// são descartados (seção 7.4).
///
/// Subir não basta: a fila de cada condomínio é reprocessada desde o começo,
/// e a regra nova reescreveria o que já aconteceu (um uso aceito na época
/// viraria "não compareceu"). Toda mudança de resultado fica atrás de
/// `EstadoDemo.vale` ou `EstadoDemo.valeNaAcao`, que só a ligam a partir da
/// primeira ação gravada por um app que já a conhece.
/// `test/fila_antiga_test.dart` reprocessa filas gravadas pela versão 2.
const versaoRegras = 3;

/// Regras da ação que não diz a versão: o app publicado antes da 1.1.
const regrasSemVersao = 2;

/// Campo, dentro dos dados da ação, com a versão das regras do app que a
/// gravou. Vai nos dados (e não ao lado) porque as regras do Firestore já
/// publicadas recusam campo novo no documento da ação.
const campoRegras = 'regras';

/// [dados] como o app grava na fila.
Map<String, dynamic> comVersaoDasRegras(Map<String, dynamic> dados) =>
    {...dados, campoRegras: versaoRegras};
