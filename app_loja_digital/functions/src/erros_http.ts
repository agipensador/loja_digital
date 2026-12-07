import { HttpsError } from 'firebase-functions/v2/https';
import { ErroLoja } from './loja/regras';

/**
 * ErroLoja → HttpsError com a frase em português e o motivo em `details`.
 * Qualquer outro erro vira `internal` com a frase de "tente de novo" (sem
 * vazar a mensagem técnica para o app).
 */
export function paraHttpsError(e: unknown): HttpsError {
  const erro = e instanceof ErroLoja ? e : new ErroLoja('falha_temporaria');
  return new HttpsError(erro.codigo, erro.message, { motivo: erro.motivo });
}
