// Portas reais do envio ao A2 (Admin SDK e fetch). Sem regra de negócio.
import { FieldValue, type Firestore } from 'firebase-admin/firestore';
import { CABECALHO_DA_CHAVE, type Oferta } from './contrato';
import type { ChaveDaLoja, PortasDoEnvio, RespostaHttp, SituacaoDoEnvio } from './enviar_oferta';

/** gRPC NOT_FOUND: `update` num documento que foi apagado no meio. */
const NAO_EXISTE = 5;
/** Tempo máximo de uma chamada ao A2. */
const LIMITE_DA_CHAMADA_MS = 10_000;

export class PortasFirebase implements PortasDoEnvio {
  constructor(private readonly db: Firestore) {}

  async lerOferta(id: string): Promise<Oferta | undefined> {
    const snap = await this.db.collection('a2_offers').doc(id).get();
    return snap.exists ? snap.data() : undefined;
  }

  async lojaAtiva(storeId: string): Promise<boolean> {
    const snap = await this.db.collection('stores').doc(storeId).get();
    return snap.exists && snap.get('active') === true;
  }

  async lerChave(storeId: string): Promise<ChaveDaLoja | undefined> {
    // Regra `false` para todo aparelho: só o Admin SDK lê (firestore.rules).
    const snap = await this.db.doc(`platform_secrets/a2/stores/${storeId}`).get();
    const chave = snap.get('chave');
    if (!snap.exists || typeof chave !== 'string' || !chave.trim()) return undefined;
    const storeKey = snap.get('storeKey');
    return {
      chave: chave.trim(),
      storeKey: typeof storeKey === 'string' && storeKey.trim() ? storeKey.trim() : storeId,
    };
  }

  async outraOfertaDoProduto(
    storeId: string,
    productId: string,
    excetoId: string,
  ): Promise<string | undefined> {
    const snap = await this.db
      .collection('a2_offers')
      .where('storeId', '==', storeId)
      .where('productId', '==', productId)
      .limit(2)
      .get();
    return snap.docs.find((d) => d.id !== excetoId)?.id;
  }

  async gravarSituacao(id: string, situacao: SituacaoDoEnvio): Promise<void> {
    try {
      await this.db
        .collection('a2_offers')
        .doc(id)
        .update({ a2Sync: { ...situacao, em: FieldValue.serverTimestamp() } });
    } catch (e) {
      if ((e as { code?: unknown }).code === NAO_EXISTE) return;
      throw e;
    }
  }

  async enviar(url: string, chave: string, corpo: Oferta): Promise<RespostaHttp> {
    const resposta = await fetch(url, {
      method: 'POST',
      headers: { 'content-type': 'application/json', [CABECALHO_DA_CHAVE]: chave },
      body: JSON.stringify(corpo),
      signal: AbortSignal.timeout(LIMITE_DA_CHAMADA_MS),
    });
    const texto = await resposta.text();
    let json: unknown;
    try {
      json = texto ? JSON.parse(texto) : undefined;
    } catch {
      json = undefined;
    }
    return { status: resposta.status, corpo: json };
  }

  esperar(ms: number): Promise<void> {
    return new Promise((r) => setTimeout(r, ms));
  }
}
