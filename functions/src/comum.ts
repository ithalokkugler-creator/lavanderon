import { initializeApp, getApps } from 'firebase-admin/app';
import { getFirestore } from 'firebase-admin/firestore';
import { HttpsError } from 'firebase-functions/v2/https';
import { scryptSync, timingSafeEqual } from 'node:crypto';

export function local() {
  if (process.env.FUNCTIONS_EMULATOR !== 'true' || process.env.GCLOUD_PROJECT !== 'demo-lavanderon' ||
      !['127.0.0.1:9099', 'localhost:9099'].includes(process.env.FIREBASE_AUTH_EMULATOR_HOST ?? '') ||
      !['127.0.0.1:8080', 'localhost:8080'].includes(process.env.FIRESTORE_EMULATOR_HOST ?? '')) {
    throw new HttpsError('permission-denied', 'Disponível somente nos emuladores locais.');
  }
  return getApps()[0] ?? initializeApp({ projectId: 'demo-lavanderon' });
}
export function ambiente(): 'local' | 'piloto' | 'producao' {
  if (process.env.FUNCTIONS_EMULATOR === 'true') { local(); return 'local'; }
  const ambiente = process.env.LAVANDERON_AMBIENTE;
  const projeto = process.env.LAVANDERON_PROJETO;
  let projetoFirebase: string | undefined;
  if (process.env.FIREBASE_CONFIG) {
    try {
      const config = JSON.parse(process.env.FIREBASE_CONFIG);
      if (!config || typeof config.projectId !== 'string' || !config.projectId) throw new Error('projectId ausente');
      projetoFirebase = config.projectId;
    } catch {
      throw new HttpsError('failed-precondition', 'Configuração Firebase inválida.');
    }
  }
  const reais = [process.env.GCLOUD_PROJECT, process.env.GOOGLE_CLOUD_PROJECT, projetoFirebase].filter(Boolean);
  if ((ambiente !== 'piloto' && ambiente !== 'producao') || !projeto || projeto === 'demo-lavanderon' || !reais.length || reais.some(p => p !== projeto) ||
      process.env.FIREBASE_AUTH_EMULATOR_HOST || process.env.FIRESTORE_EMULATOR_HOST) {
    throw new HttpsError('failed-precondition', 'Configuração de ambiente inválida.');
  }
  return ambiente;
}
export function app() {
  if (ambiente() === 'local') return local();
  const existente = getApps()[0];
  if (existente && existente.options.projectId && existente.options.projectId !== process.env.LAVANDERON_PROJETO)
    throw new HttpsError('failed-precondition', 'Projeto Firebase inválido.');
  return existente ?? initializeApp({projectId: process.env.LAVANDERON_PROJETO});
}
export function condo() { return getFirestore(app()).collection('condominios').doc('vision'); }
export function aptoPermitido(dados: FirebaseFirestore.DocumentData | undefined) {
  return !!dados && dados.existente !== false && (ambiente() !== 'piloto' || dados.piloto === true);
}
// Formato: scrypt$<sal de 16 bytes em hex>$<derivação de 64 bytes em hex>.
export function codigoValido(dados: FirebaseFirestore.DocumentData | undefined, codigo: unknown) {
  if (ambiente() === 'local') return true;
  const hash = dados?.pilotoCodigoHash;
  if (typeof codigo !== 'string' || !/^\d{6}$/.test(codigo) || typeof hash !== 'string' || !/^scrypt\$[0-9a-f]{32}\$[0-9a-f]{128}$/.test(hash)) return false;
  const [, sal, derivacao] = hash.split('$');
  return timingSafeEqual(scryptSync(codigo, Buffer.from(sal, 'hex'), 64), Buffer.from(derivacao, 'hex'));
}
export function erro(codigo: string, mensagem: string, status: 'invalid-argument' | 'failed-precondition' | 'permission-denied' | 'unauthenticated' | 'resource-exhausted' = 'failed-precondition'): never {
  throw new HttpsError(status, mensagem, { codigo });
}
export const normalizar = (s: string) => s.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().trim().replace(/\s+/g, ' ');
const fmt = new Intl.DateTimeFormat('en-CA', {timeZone:'America/Sao_Paulo', year:'numeric', month:'2-digit', day:'2-digit', hour:'2-digit', hourCycle:'h23'});
export function partes(ms: number) {
  const p = Object.fromEntries(fmt.formatToParts(new Date(ms)).map(x => [x.type, x.value]));
  return { data: `${p.year}-${p.month}-${p.day}`, hora: Number(p.hour) };
}
export function horario(data: string, hora: number): number {
  const [ano, mes, dia] = data.split('-').map(Number);
  const utc = Date.UTC(ano, mes - 1, dia, hora);
  if (new Date(utc).toISOString().slice(0,10) !== data) return NaN;
  // Resolve o deslocamento do fuso para a data pretendida, inclusive mudanças de horário oficial.
  let ms = utc + 3 * 3600000;
  for (let i = 0; i < 3; i++) {
    const p = partes(ms);
    const [a,m,d] = p.data.split('-').map(Number);
    ms += utc - Date.UTC(a,m-1,d,p.hora);
  }
  const p = partes(ms);
  return p.data === data && p.hora === hora ? ms : NaN;
}
