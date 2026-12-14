// Banco real (Admin SDK) do "Receber por Pix" (L20). Sem regra: só lê e grava.
import type { Firestore } from 'firebase-admin/firestore';
import type { TipoChave } from './pix';
import type { Mudanca, Recebimento, RepositorioRecebimento } from './recebimento';

/** Documento sem chave (ou estragado) conta como "sem chave". */
export function lerRecebimento(d: Record<string, unknown> | undefined): Recebimento | undefined {
  if (!d || typeof d.chave !== 'string' || !d.chave) return undefined;
  const s = (v: unknown) => (typeof v === 'string' ? v : '');
  return {
    tipo: s(d.tipo) as TipoChave,
    chave: d.chave,
    recebedor: s(d.recebedor),
    cidade: s(d.cidade),
    whatsapp: s(d.whatsapp),
    liberado: d.liberado === true,
    liberadoPor: typeof d.liberadoPor === 'string' ? d.liberadoPor : null,
    liberadoEm: d.liberadoEm ?? null,
    atualizadoEm: d.atualizadoEm ?? null,
  };
}

export class FirestoreRecebimento implements RepositorioRecebimento {
  constructor(private readonly db: Firestore) {}

  async loja(storeId: string): Promise<{ masters: string[] } | undefined> {
    const snap = await this.db.collection('stores').doc(storeId).get();
    if (!snap.exists) return undefined;
    const m = snap.get('masters');
    return { masters: Array.isArray(m) ? m.filter((x) => typeof x === 'string') : [] };
  }

  async ehSuperadmin(uid: string): Promise<boolean> {
    const snap = await this.db.doc(`platform/superadmins/items/${uid}`).get();
    return snap.exists;
  }

  atualizar(storeId: string, decidir: (atual: Recebimento | undefined) => Mudanca): Promise<Mudanca> {
    const loja = this.db.collection('stores').doc(storeId);
    const pix = loja.collection('recebimento').doc('pix');
    // Transação: guardar (dono) e liberar (painel) ao mesmo tempo não deixam
    // a loja liberada com uma chave que ninguém olhou.
    return this.db.runTransaction(async (tx) => {
      const snap = await tx.get(pix);
      const mudanca = decidir(lerRecebimento(snap.exists ? snap.data() : undefined));
      if (mudanca.recebimento) tx.set(pix, mudanca.recebimento);
      tx.update(loja, { recebePix: mudanca.recebePix });
      return mudanca;
    });
  }
}
