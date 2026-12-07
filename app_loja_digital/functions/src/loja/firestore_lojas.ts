// Repositório real (Admin SDK). Sem regra de negócio: só lê e grava.
import type { Firestore } from 'firebase-admin/firestore';
import type { RepositorioLojas, ResultadoGravacao } from './criar_loja';
import type { DocumentoLoja } from './regras';

/** gRPC ALREADY_EXISTS: `create` num documento que outro acabou de criar. */
const JA_EXISTE = 6;

export class FirestoreLojas implements RepositorioLojas {
  constructor(private readonly db: Firestore) {}

  async contaBloqueada(uid: string): Promise<boolean> {
    const snap = await this.db.collection('users').doc(uid).get();
    return snap.exists && snap.get('blocked') === true;
  }

  async gravarSeLivre(uid: string, slug: string, doc: DocumentoLoja): Promise<ResultadoGravacao> {
    const ref = this.db.collection('stores').doc(slug);
    const minhas = this.db.collection('stores').where('createdBy', '==', uid).limit(1);
    try {
      return await this.db.runTransaction(async (tx) => {
        // Transação do Admin SDK é serializável: duas chamadas no mesmo slug
        // (ou da mesma conta) ao mesmo tempo — uma grava, a outra relê e vê.
        const [atual, daConta] = await Promise.all([tx.get(ref), tx.get(minhas)]);
        if (atual.exists) return 'slug_ocupado';
        if (!daConta.empty) return 'ja_tem_loja';
        tx.create(ref, doc);
        return 'criada';
      });
    } catch (e) {
      if ((e as { code?: unknown }).code === JA_EXISTE) return 'slug_ocupado';
      throw e;
    }
  }
}
