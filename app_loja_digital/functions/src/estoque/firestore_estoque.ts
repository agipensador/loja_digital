// Banco real da história do estoque (Admin SDK). Sem regra de negócio.
import { FieldValue, type Firestore } from 'firebase-admin/firestore';
import { Somar, type BancoDoEstoque, type Escrita } from './registrar';

/** Troca cada [Somar] por `FieldValue.increment`, em qualquer profundidade. */
function paraFirestore(v: unknown): unknown {
  if (v instanceof Somar) return FieldValue.increment(v.n);
  if (v && typeof v === 'object' && !(v instanceof Date) && !Array.isArray(v)) {
    return Object.fromEntries(Object.entries(v).map(([k, x]) => [k, paraFirestore(x)]));
  }
  return v;
}

export class FirestoreEstoque implements BancoDoEstoque {
  constructor(private readonly db: Firestore) {}

  async gravarUmaVez(marca: string, escritas: Escrita[], em: Date): Promise<boolean> {
    return this.db.runTransaction(async (t) => {
      const ref = this.db.doc(marca);
      if ((await t.get(ref)).exists) return false;
      for (const e of escritas) {
        const dados = paraFirestore(e.dados) as Record<string, unknown>;
        if (e.juntar) t.set(this.db.doc(e.caminho), dados, { merge: true });
        else t.set(this.db.doc(e.caminho), dados);
      }
      t.set(ref, { em });
      return true;
    });
  }
}
