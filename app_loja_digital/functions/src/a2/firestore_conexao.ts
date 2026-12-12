// Banco real (Admin SDK) da conexão com o A2 (L11). Sem regra: só lê e grava.
import type { Firestore } from 'firebase-admin/firestore';
import type { ConexaoA2, LojaParaConexao, RepositorioConexao } from './conexao';

/** Gravações por lote (o Firestore aceita até 500). */
const POR_LOTE = 400;

function paraGravar(c: ConexaoA2) {
  return { estado: c.estado, em: c.em, por: c.por };
}

export class FirestoreConexao implements RepositorioConexao {
  constructor(private readonly db: Firestore) {}

  async loja(storeId: string): Promise<LojaParaConexao | undefined> {
    const snap = await this.db.collection('stores').doc(storeId).get();
    if (!snap.exists) return undefined;
    const d = snap.data() ?? {};
    return {
      active: d.active !== false,
      masters: Array.isArray(d.masters) ? d.masters.filter((m) => typeof m === 'string') : [],
      conexao: typeof d.a2Connection === 'object' && d.a2Connection ? d.a2Connection : undefined,
    };
  }

  async ehSuperadmin(uid: string): Promise<boolean> {
    const snap = await this.db.doc(`platform/superadmins/items/${uid}`).get();
    return snap.exists;
  }

  async storeKeyGuardado(storeId: string): Promise<string | undefined> {
    const snap = await this.db.doc(`platform_secrets/a2/stores/${storeId}`).get();
    if (!snap.exists) return undefined;
    // Mesmo padrão da leitura do envio (`firestore_envio.ts`).
    const k = snap.get('storeKey');
    return typeof k === 'string' && k.trim() ? k.trim() : storeId;
  }

  async gravarConexao(storeId: string, conexao: ConexaoA2): Promise<void> {
    await this.db.collection('stores').doc(storeId).update({ a2Connection: paraGravar(conexao) });
  }

  async guardarChave(
    storeId: string,
    segredo: { chave: string; storeKey: string; em: Date; por: string },
    conexao: ConexaoA2,
  ): Promise<void> {
    const lote = this.db.batch();
    lote.set(this.db.doc(`platform_secrets/a2/stores/${storeId}`), {
      chave: segredo.chave,
      storeKey: segredo.storeKey,
      em: segredo.em,
      por: segredo.por,
    });
    lote.update(this.db.collection('stores').doc(storeId), { a2Connection: paraGravar(conexao) });
    await lote.commit();
  }

  async desconectar(storeId: string, conexao: ConexaoA2): Promise<number> {
    // Primeiro a situação: a partir daqui a regra já não deixa a loja criar
    // oferta nova, então a lista abaixo não cresce por trás.
    await this.gravarConexao(storeId, conexao);
    const ofertas = await this.db.collection('a2_offers').where('storeId', '==', storeId).get();
    for (let i = 0; i < ofertas.docs.length; i += POR_LOTE) {
      const lote = this.db.batch();
      for (const doc of ofertas.docs.slice(i, i + POR_LOTE)) lote.delete(doc.ref);
      await lote.commit();
    }
    return ofertas.size;
  }
}
