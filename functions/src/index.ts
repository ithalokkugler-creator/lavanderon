import { getAuth } from "firebase-admin/auth";
import { onCall } from "firebase-functions/v2/https";
import { local } from "./comum";

export const iniciarSessaoLocal = onCall({ region: "southamerica-east1" }, async () => {
  const app = local();
  const token = await getAuth(app).createCustomToken("teste-local-vision", {
    role: "teste_local", condoId: "vision",
  });
  return { token, agoraMs: Date.now() };
});

export { loginMorador, sessaoAtual } from './sessao';
export { criarReserva } from './reserva';

export { criarReservaCombo, trocarReserva, cancelarReserva, usarAgora, confirmarUso, ajustarCronometro, finalizarUso } from './fase3';
export { processarCiclosLocal, processarCiclosAgendado } from './ciclos';
export { solicitarAcesso, painelOperacional, administrarOperacao, relatarOperacao } from './operacao';
export { conteudoLocal } from './conteudo';
export {
  gerarCodigoTablet, parearTablet, gerenciarTablet, configurarTablet, sinalTablet,
  opcoesIdentificacaoTablet, identificarTablet, renovarSessaoTablet, encerrarSessaoTablet,
} from './tablet';

export { registrarTokenPush, removerTokenPush, enviarAvisoPush } from './notificacoes';
