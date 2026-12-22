import { HttpsError } from 'firebase-functions/v2/https';
import { ErroConexao } from './a2/conexao';
import { ErroEquipe } from './equipe/equipe';
import { ErroLoja } from './loja/regras';
import { ErroPedido } from './pedido/criar_pedido';
import { ErroRecebimento } from './recebimento/pix';

/**
 * ErroLoja, ErroConexao, ErroRecebimento ou ErroEquipe → HttpsError com a frase em
 * português e o motivo em `details`. Qualquer outro erro vira `internal` com
 * a frase de "tente de novo" (sem vazar a mensagem técnica para o app).
 */
export function paraHttpsError(e: unknown): HttpsError {
  // Pedido (L22): `details` leva também o nome do item ou o total novo.
  if (e instanceof ErroPedido) return new HttpsError(e.codigo, e.message, { motivo: e.motivo, ...e.extra });
  const erro =
    e instanceof ErroLoja ||
    e instanceof ErroConexao ||
    e instanceof ErroRecebimento ||
    e instanceof ErroEquipe
      ? e
      : new ErroLoja('falha_temporaria');
  return new HttpsError(erro.codigo, erro.message, { motivo: erro.motivo });
}
