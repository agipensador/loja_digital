// Cloud Functions da plataforma InfoRizz Lojas.
// Deploy só pelo dono (ver docs/ARQUITETURA_SAAS.md, "Servidor").
import { initializeApp } from 'firebase-admin/app';
import { getFirestore } from 'firebase-admin/firestore';
import { onCall } from 'firebase-functions/v2/https';
import { paraHttpsError } from './erros_http';
import { criarLoja as criarLojaCaso } from './loja/criar_loja';
import { FirestoreLojas } from './loja/firestore_lojas';
import { ErroLoja } from './loja/regras';

initializeApp();

const REGIAO = 'southamerica-east1';

/** `criarLoja({nome, slug})` → `{storeId, slug, nome, trialEndsAt}`. */
export const criarLoja = onCall({ region: REGIAO }, async (req) => {
  try {
    return await criarLojaCaso(new FirestoreLojas(getFirestore()), req.auth, req.data);
  } catch (e) {
    if (!(e instanceof ErroLoja)) console.error('criarLoja: erro inesperado', e);
    // ErroLoja já é a resposta certa; o resto vira "tente de novo".
    throw paraHttpsError(e);
  }
});
